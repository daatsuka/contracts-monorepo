// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {CurveStrategy as CurveStrategyAddresses} from "@address-book/src/CurveEthereum.sol";
import {BalancerStrategy as BalancerStrategyAddresses} from "@address-book/src/BalancerEthereum.sol";

import {ProtocolController} from "src/ProtocolController.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {IModuleManager} from "@interfaces/safe/IModuleManager.sol";
import {Enum} from "@safe/contracts/Safe.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {CurveLocker} from "@address-book/src/CurveEthereum.sol";

interface ISafe {
    function execTransaction(
        address to,
        uint256 value,
        bytes calldata data,
        Enum.Operation operation,
        uint256 safeTxGas,
        uint256 baseGas,
        uint256 gasPrice,
        address gasToken,
        address payable refundReceiver,
        bytes memory signatures
    ) external payable returns (bool success);

    function getModulesPaginated(address start, uint256 pageSize)
        external
        view
        returns (address[] memory array, address next);

    function nonce() external view returns (uint256);
}

interface ISafeMultiSend {
    function multiSend(bytes memory transactions) external payable;
}

/// @title GenerateStrategyUpgradeTimelockData
/// @notice Generates timelock transaction data for upgrading CurveStrategy and BalancerStrategy.
/// @dev    Timelock batch includes (3 operations):
///         1. ProtocolController.setStrategy(CURVE, newCurveStrategy)
///         2. ProtocolController.setStrategy(BALANCER, newBalancerStrategy)
///         3. CurveGateway: disableModule(old) + enableModule(new)
///
///         NOTE: BalancerGateway is owned by Governance Multisig (not Timelock),
///         so its module update is output separately for manual multisig execution.
///
/// Usage:
///   export NEW_CURVE_STRATEGY=0x...
///   export NEW_BALANCER_STRATEGY=0x...
///   forge script script/fix/GenerateStrategyUpgradeTimelockData.s.sol --rpc-url mainnet
contract GenerateStrategyUpgradeTimelockData is Script {
    struct StrategyParams {
        address newCurveStrategy;
        address newBalancerStrategy;
        address curvePrevModule;
        address balancerPrevModule;
        uint256 stuckLpBalance;
        uint256 minDelay;
        bytes32 predecessor;
        bytes32 salt;
    }
    bytes4 internal constant CURVE_PROTOCOL_ID = bytes4(keccak256("CURVE"));
    bytes4 internal constant BALANCER_PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    // Infrastructure
    address public constant PROTOCOL_CONTROLLER = CurveStrategyAddresses.PROTOCOL_CONTROLLER;
    address public constant PROTOCOL_TIMELOCK = CurveStrategyAddresses.PROTOCOL_TIMELOCK;

    // Gateways
    address public constant CURVE_GATEWAY = CurveStrategyAddresses.GATEWAY;
    address public constant BALANCER_GATEWAY = BalancerStrategyAddresses.GATEWAY;

    // Old strategies
    address public constant OLD_CURVE_STRATEGY = CurveStrategyAddresses.STRATEGY;
    address public constant OLD_BALANCER_STRATEGY = BalancerStrategyAddresses.STRATEGY;

    // MultiSend for batched Safe transactions
    address constant MULTI_SEND = 0x40A2aCCbd92BCA938b02010E17A5b8929b49130D;

    // Safe linked list sentinel
    address constant SENTINEL = address(0x1);

    // Balancer Gateway owner (1:1 multisig)
    address constant BALANCER_GATEWAY_OWNER = 0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765;

    // New strategy addresses (deployed)
    address constant NEW_CURVE_STRATEGY = 0xb010C392F9572aEb5Ea3817e94DC6745421b2bb5;
    address constant NEW_BALANCER_STRATEGY = 0xC676cc83acDFA14D56d97649F0A31d42AF2B57A3;

    // Curve Locker for recovering stuck LP
    address constant CURVE_LOCKER = CurveLocker.LOCKER;

    // Stuck LP token from incident (pxETH/WETH)
    address constant STUCK_LP_TOKEN = 0xa4c567c662349BeC3D0fB94C4e7f85bA95E208e4;

    // Recovery recipient
    address constant RECOVERY_RECIPIENT = 0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765;

    function run() public view {
        _generateTimelockData(NEW_CURVE_STRATEGY, NEW_BALANCER_STRATEGY);
    }

    function _generateTimelockData(address newCurveStrategy, address newBalancerStrategy) internal view {
        StrategyParams memory p;
        p.newCurveStrategy = newCurveStrategy;
        p.newBalancerStrategy = newBalancerStrategy;
        p.curvePrevModule = _findPrevModule(CURVE_GATEWAY, OLD_CURVE_STRATEGY);
        p.balancerPrevModule = _findPrevModule(BALANCER_GATEWAY, OLD_BALANCER_STRATEGY);
        p.stuckLpBalance = IERC20(STUCK_LP_TOKEN).balanceOf(CURVE_LOCKER);
        p.predecessor = bytes32(0);
        p.salt = keccak256("STRATEGY_UPGRADE_INNER_CALL_FIX_V1");
        p.minDelay = ProtocolTimelock(payable(PROTOCOL_TIMELOCK)).getMinDelay();

        console.log("Stuck LP balance in Curve Locker:", p.stuckLpBalance);

        _buildAndLog(p);
    }

    function _buildAndLog(StrategyParams memory p) internal pure {
        // Build batch (4 transactions including LP recovery)
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = _buildBatch(p);

        // Balancer Gateway calldata (for Governance Multisig, NOT in timelock batch)
        bytes memory balancerGatewayCalldata = _buildGatewayExecTransaction(
            BALANCER_GATEWAY, OLD_BALANCER_STRATEGY, p.newBalancerStrategy, p.balancerPrevModule, BALANCER_GATEWAY_OWNER
        );

        // Encode timelock calldata
        bytes memory scheduleBatchData = _encodeScheduleBatch(targets, values, payloads, p.predecessor, p.salt, p.minDelay);
        bytes memory executeBatchData = _encodeExecuteBatch(targets, values, payloads, p.predecessor, p.salt);

        _logOutput(p, targets, payloads, scheduleBatchData, executeBatchData, balancerGatewayCalldata);
    }

    function _buildBatch(StrategyParams memory p)
        internal
        pure
        returns (address[] memory targets, uint256[] memory values, bytes[] memory payloads)
    {
        targets = new address[](4);
        values = new uint256[](4);
        payloads = new bytes[](4);

        // 1. ProtocolController.setStrategy(CURVE)
        targets[0] = PROTOCOL_CONTROLLER;
        payloads[0] = abi.encodeWithSelector(ProtocolController.setStrategy.selector, CURVE_PROTOCOL_ID, p.newCurveStrategy);

        // 2. ProtocolController.setStrategy(BALANCER)
        targets[1] = PROTOCOL_CONTROLLER;
        payloads[1] =
            abi.encodeWithSelector(ProtocolController.setStrategy.selector, BALANCER_PROTOCOL_ID, p.newBalancerStrategy);

        // 3. Curve Gateway: execTransaction (disable old + enable new via MultiSend)
        targets[2] = CURVE_GATEWAY;
        payloads[2] = _buildGatewayExecTransaction(
            CURVE_GATEWAY, OLD_CURVE_STRATEGY, p.newCurveStrategy, p.curvePrevModule, PROTOCOL_TIMELOCK
        );

        // 4. Curve Gateway: recover stuck LP tokens from locker to RECOVERY_RECIPIENT
        targets[3] = CURVE_GATEWAY;
        payloads[3] = _buildLpRecoveryTransaction(p.stuckLpBalance);
    }

    function _buildLpRecoveryTransaction(uint256 amount) internal pure returns (bytes memory) {
        // Build transfer call: LP_TOKEN.transfer(RECOVERY_RECIPIENT, amount)
        bytes memory transferData = abi.encodeWithSelector(IERC20.transfer.selector, RECOVERY_RECIPIENT, amount);

        // Build locker.execute call: locker.execute(LP_TOKEN, 0, transferData)
        bytes memory lockerExecuteData =
            abi.encodeWithSignature("execute(address,uint256,bytes)", STUCK_LP_TOKEN, uint256(0), transferData);

        // Build pre-approved signature for Timelock as owner
        bytes memory signatures = abi.encodePacked(
            bytes32(uint256(uint160(PROTOCOL_TIMELOCK))), // r = owner
            bytes32(0), // s = 0
            uint8(1) // v = 1 (pre-approved)
        );

        // Build Gateway execTransaction to call locker.execute
        return abi.encodeWithSelector(
            ISafe.execTransaction.selector,
            CURVE_LOCKER, // to (locker)
            uint256(0), // value
            lockerExecuteData, // data
            Enum.Operation.Call, // operation (regular call, not delegatecall)
            uint256(0), // safeTxGas
            uint256(0), // baseGas
            uint256(0), // gasPrice
            address(0), // gasToken
            payable(address(0)), // refundReceiver
            signatures // signatures
        );
    }

    function _encodeScheduleBatch(
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory payloads,
        bytes32 predecessor,
        bytes32 salt,
        uint256 minDelay
    ) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(
            TimelockController.scheduleBatch.selector, targets, values, payloads, predecessor, salt, minDelay
        );
    }

    function _encodeExecuteBatch(
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory payloads,
        bytes32 predecessor,
        bytes32 salt
    ) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(TimelockController.executeBatch.selector, targets, values, payloads, predecessor, salt);
    }

    function _findPrevModule(address gateway, address targetModule) internal view returns (address) {
        (address[] memory modules,) = ISafe(gateway).getModulesPaginated(SENTINEL, 50);

        for (uint256 i = 0; i < modules.length; i++) {
            if (modules[i] == targetModule) {
                return i == 0 ? SENTINEL : modules[i - 1];
            }
        }

        console.log("WARNING: Module %s not found on gateway %s", targetModule, gateway);
        return SENTINEL;
    }

    function _buildGatewayExecTransaction(
        address gateway,
        address oldStrategy,
        address newStrategy,
        address prevModule,
        address owner
    ) internal pure returns (bytes memory) {
        // Build MultiSend data: disable old, then enable new
        bytes memory disableData = abi.encodeWithSelector(
            IModuleManager.disableModule.selector,
            prevModule,
            oldStrategy
        );

        bytes memory enableData = abi.encodeWithSelector(
            IModuleManager.enableModule.selector,
            newStrategy
        );

        // MultiSend encoding: operation (1) + to (20) + value (32) + dataLen (32) + data
        bytes memory multiSendData = abi.encodePacked(
            uint8(0), gateway, uint256(0), uint256(disableData.length), disableData,
            uint8(0), gateway, uint256(0), uint256(enableData.length), enableData
        );

        bytes memory multiSendCalldata = abi.encodeWithSelector(
            ISafeMultiSend.multiSend.selector,
            multiSendData
        );

        // Build pre-approved signature for owner (1:1 Safe)
        // Format: r = owner address (padded to 32 bytes), s = 0, v = 1
        bytes memory signatures = abi.encodePacked(
            bytes32(uint256(uint160(owner))), // r = owner
            bytes32(0), // s = 0
            uint8(1) // v = 1 (pre-approved)
        );

        // Build execTransaction call
        return abi.encodeWithSelector(
            ISafe.execTransaction.selector,
            MULTI_SEND, // to
            uint256(0), // value
            multiSendCalldata, // data
            Enum.Operation.DelegateCall, // operation (DelegateCall for MultiSend)
            uint256(0), // safeTxGas
            uint256(0), // baseGas
            uint256(0), // gasPrice
            address(0), // gasToken
            payable(address(0)), // refundReceiver
            signatures // signatures
        );
    }

    function _logOutput(
        StrategyParams memory p,
        address[] memory targets,
        bytes[] memory payloads,
        bytes memory scheduleBatchData,
        bytes memory executeBatchData,
        bytes memory balancerGatewayCalldata
    ) internal pure {
        console.log("");
        console.log("================================================================");
        console.log("STRATEGY UPGRADE - TIMELOCK BATCH (4 operations)");
        console.log("================================================================");
        console.log("");
        console.log("Protocol Timelock:    ", PROTOCOL_TIMELOCK);
        console.log("Protocol Controller:  ", PROTOCOL_CONTROLLER);
        console.log("Min Delay:            %s seconds (%s days)", p.minDelay, p.minDelay / 86400);
        console.log("");
        console.log("New CurveStrategy:    ", p.newCurveStrategy);
        console.log("New BalancerStrategy: ", p.newBalancerStrategy);
        console.log("");
        console.log("Curve prevModule:     ", p.curvePrevModule);
        console.log("Balancer prevModule:  ", p.balancerPrevModule);
        console.log("");

        console.log("================================================================");
        console.log("STEP 1: SCHEDULE BATCH (from proposer)");
        console.log("================================================================");
        console.log("");
        console.log("To:    ", PROTOCOL_TIMELOCK);
        console.log("Value: 0");
        console.log("");
        console.log("Data:");
        console.logBytes(scheduleBatchData);

        console.log("");
        console.log("================================================================");
        console.log("STEP 2: EXECUTE BATCH (after %s days)", p.minDelay / 86400);
        console.log("================================================================");
        console.log("");
        console.log("To:    ", PROTOCOL_TIMELOCK);
        console.log("Value: 0");
        console.log("");
        console.log("Data:");
        console.logBytes(executeBatchData);

        console.log("");
        console.log("================================================================");
        console.log("TIMELOCK BATCH CONTENTS (4 transactions)");
        console.log("================================================================");

        string[4] memory names = [
            "setStrategy(CURVE)",
            "setStrategy(BALANCER)",
            "CurveGateway.execTransaction(disable+enable)",
            "CurveGateway.execTransaction(recover stuck LP)"
        ];

        for (uint256 i = 0; i < 4; i++) {
            console.log("");
            console.log("--- [%s] %s ---", i + 1, names[i]);
            console.log("Target:", targets[i]);
            console.log("Payload:");
            console.logBytes(payloads[i]);
        }

        console.log("");
        console.log("================================================================");
        console.log("OPERATION ID");
        console.log("================================================================");
        console.log("");
        bytes32 operationId = keccak256(abi.encode(targets, new uint256[](4), payloads, p.predecessor, p.salt));
        console.log("ID:");
        console.logBytes32(operationId);
        console.log("");
        console.log("Check: isOperationPending / isOperationReady / isOperationDone");

        console.log("");
        console.log("================================================================");
        console.log("BALANCER GATEWAY - GOVERNANCE MULTISIG (separate tx)");
        console.log("================================================================");
        console.log("");
        console.log("NOTE: Balancer Gateway is owned by Governance Multisig, not Timelock.");
        console.log("Submit this as a separate multisig transaction.");
        console.log("");
        console.log("To:    ", BALANCER_GATEWAY);
        console.log("Value: 0");
        console.log("");
        console.log("Data (execTransaction to disable old + enable new):");
        console.logBytes(balancerGatewayCalldata);
        console.log("");
    }
}
