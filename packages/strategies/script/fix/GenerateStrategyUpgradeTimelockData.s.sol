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
/// @dev    Includes all operations in one batch:
///         1. ProtocolController.setStrategy(CURVE, newCurveStrategy)
///         2. ProtocolController.setStrategy(BALANCER, newBalancerStrategy)
///         3. CurveGateway: disableModule(old) + enableModule(new)
///         4. BalancerGateway: disableModule(old) + enableModule(new)
///
/// Usage:
///   export NEW_CURVE_STRATEGY=0x...
///   export NEW_BALANCER_STRATEGY=0x...
///   forge script script/fix/GenerateStrategyUpgradeTimelockData.s.sol --rpc-url mainnet
contract GenerateStrategyUpgradeTimelockData is Script {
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

    function run() public view {
        address newCurveStrategy = vm.envAddress("NEW_CURVE_STRATEGY");
        address newBalancerStrategy = vm.envAddress("NEW_BALANCER_STRATEGY");

        require(newCurveStrategy != address(0), "NEW_CURVE_STRATEGY not set");
        require(newBalancerStrategy != address(0), "NEW_BALANCER_STRATEGY not set");

        _generateTimelockData(newCurveStrategy, newBalancerStrategy);
    }

    /// @notice Alternative entry point with hardcoded addresses
    function runWithAddresses(address newCurveStrategy, address newBalancerStrategy) public view {
        _generateTimelockData(newCurveStrategy, newBalancerStrategy);
    }

    function _generateTimelockData(address newCurveStrategy, address newBalancerStrategy) internal view {
        // Find prevModule for each old strategy
        address curvePrevModule = _findPrevModule(CURVE_GATEWAY, OLD_CURVE_STRATEGY);
        address balancerPrevModule = _findPrevModule(BALANCER_GATEWAY, OLD_BALANCER_STRATEGY);

        // Build batch arrays - 4 calls total
        uint256 numCalls = 4;
        address[] memory targets = new address[](numCalls);
        uint256[] memory values = new uint256[](numCalls);
        bytes[] memory payloads = new bytes[](numCalls);

        // Initialize values to 0
        for (uint256 i = 0; i < numCalls; i++) {
            values[i] = 0;
        }

        // 1. ProtocolController.setStrategy(CURVE)
        targets[0] = PROTOCOL_CONTROLLER;
        payloads[0] = abi.encodeWithSelector(
            ProtocolController.setStrategy.selector,
            CURVE_PROTOCOL_ID,
            newCurveStrategy
        );

        // 2. ProtocolController.setStrategy(BALANCER)
        targets[1] = PROTOCOL_CONTROLLER;
        payloads[1] = abi.encodeWithSelector(
            ProtocolController.setStrategy.selector,
            BALANCER_PROTOCOL_ID,
            newBalancerStrategy
        );

        // 3. Curve Gateway: execTransaction (disable old + enable new via MultiSend)
        targets[2] = CURVE_GATEWAY;
        payloads[2] = _buildGatewayExecTransaction(
            CURVE_GATEWAY,
            OLD_CURVE_STRATEGY,
            newCurveStrategy,
            curvePrevModule
        );

        // 4. Balancer Gateway: execTransaction (disable old + enable new via MultiSend)
        targets[3] = BALANCER_GATEWAY;
        payloads[3] = _buildGatewayExecTransaction(
            BALANCER_GATEWAY,
            OLD_BALANCER_STRATEGY,
            newBalancerStrategy,
            balancerPrevModule
        );

        // Generate salt and get delay
        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256("STRATEGY_UPGRADE_INNER_CALL_FIX_V1");
        uint256 minDelay = ProtocolTimelock(payable(PROTOCOL_TIMELOCK)).getMinDelay();

        // Encode scheduleBatch calldata
        bytes memory scheduleBatchData = abi.encodeWithSelector(
            TimelockController.scheduleBatch.selector,
            targets,
            values,
            payloads,
            predecessor,
            salt,
            minDelay
        );

        // Encode executeBatch calldata
        bytes memory executeBatchData = abi.encodeWithSelector(
            TimelockController.executeBatch.selector,
            targets,
            values,
            payloads,
            predecessor,
            salt
        );

        // Output results
        _logOutput(
            newCurveStrategy,
            newBalancerStrategy,
            curvePrevModule,
            balancerPrevModule,
            minDelay,
            targets,
            payloads,
            scheduleBatchData,
            executeBatchData,
            predecessor,
            salt
        );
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
        address prevModule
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

        // Build pre-approved signature for Timelock as owner
        // Format: r = owner address (padded to 32 bytes), s = 0, v = 1
        bytes memory signatures = abi.encodePacked(
            bytes32(uint256(uint160(PROTOCOL_TIMELOCK))), // r = owner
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
        address newCurveStrategy,
        address newBalancerStrategy,
        address curvePrevModule,
        address balancerPrevModule,
        uint256 minDelay,
        address[] memory targets,
        bytes[] memory payloads,
        bytes memory scheduleBatchData,
        bytes memory executeBatchData,
        bytes32 predecessor,
        bytes32 salt
    ) internal pure {
        console.log("");
        console.log("================================================================");
        console.log("STRATEGY UPGRADE - COMPLETE TIMELOCK BATCH");
        console.log("================================================================");
        console.log("");
        console.log("Protocol Timelock:    ", PROTOCOL_TIMELOCK);
        console.log("Protocol Controller:  ", PROTOCOL_CONTROLLER);
        console.log("Min Delay:            %s seconds (%s days)", minDelay, minDelay / 86400);
        console.log("");
        console.log("New CurveStrategy:    ", newCurveStrategy);
        console.log("New BalancerStrategy: ", newBalancerStrategy);
        console.log("");
        console.log("Curve prevModule:     ", curvePrevModule);
        console.log("Balancer prevModule:  ", balancerPrevModule);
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
        console.log("STEP 2: EXECUTE BATCH (after %s days)", minDelay / 86400);
        console.log("================================================================");
        console.log("");
        console.log("To:    ", PROTOCOL_TIMELOCK);
        console.log("Value: 0");
        console.log("");
        console.log("Data:");
        console.logBytes(executeBatchData);

        console.log("");
        console.log("================================================================");
        console.log("BATCH CONTENTS (4 transactions)");
        console.log("================================================================");

        string[4] memory names = [
            "setStrategy(CURVE)",
            "setStrategy(BALANCER)",
            "CurveGateway.execTransaction(disable+enable)",
            "BalancerGateway.execTransaction(disable+enable)"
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
        bytes32 operationId = keccak256(abi.encode(targets, new uint256[](4), payloads, predecessor, salt));
        console.log("ID:");
        console.logBytes32(operationId);
        console.log("");
        console.log("Check: isOperationPending / isOperationReady / isOperationDone");
        console.log("");
    }
}
