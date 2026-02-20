// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

import {BalancerProtocol, BalancerLocker, BalancerStrategy} from "@address-book/src/BalancerEthereum.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {StrategiesCommon} from "@address-book/src/StrategiesEthereum.sol";

import {ProtocolController} from "src/ProtocolController.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";
import {IModuleManager} from "@interfaces/safe/IModuleManager.sol";

/// @notice Minimal Safe interface for execTransaction
interface ISafe {
    function execTransaction(
        address to,
        uint256 value,
        bytes calldata data,
        uint8 operation,
        uint256 safeTxGas,
        uint256 baseGas,
        uint256 gasPrice,
        address gasToken,
        address payable refundReceiver,
        bytes memory signatures
    ) external returns (bool success);
}

/// @title GenerateBalancerReceiverUpgradeData
/// @notice Generates timelock batch calldata for:
///         - Disable old factory module on Gateway
///         - Enable new factory module on Gateway
///         - Per-gauge: registerVault + set_rewards_receiver
///         - Swap factory addresses
///         - Update registrars
/// @dev Run after DeployBalancerFactoryV5 and MigrateBalancerReceivers.
contract GenerateBalancerReceiverUpgradeData is Script {
    /// @notice Protocol IDs
    bytes4 internal constant PROTOCOL_ID_BALANCER = bytes4(keccak256("BALANCER"));

    /// @notice Infrastructure addresses
    address public constant PROTOCOL_CONTROLLER = StrategiesCommon.PROTOCOL_CONTROLLER;
    address public constant PROTOCOL_TIMELOCK = StrategiesCommon.PROTOCOL_TIMELOCK;
    address public constant BALANCER_LOCKER = BalancerLocker.LOCKER;
    address public constant BALANCER_GATEWAY = BalancerStrategy.GATEWAY;

    /// @notice Old factory
    address public constant OLD_FACTORY = BalancerStrategy.FACTORY;

    /// @notice New factory (deployed via DeployBalancerFactoryV5)
    address public constant NEW_FACTORY = 0x2Aa11576635d4C66d986CC62D8023D7f40fBA99b;

    /// @notice Flag to indicate if running in test mode
    bool public isTest;

    /// @notice Set test mode
    function setTestMode(bool _isTest) external {
        isTest = _isTest;
    }

    /// @notice Gauge and receiver pairs for migration.
    struct GaugeMigration {
        address gauge;
        address newReceiver;
    }

    /// @notice Returns the list of gauge migrations.
    function getGaugeMigrations() public pure returns (GaugeMigration[] memory migrations) {
        migrations = new GaugeMigration[](14);
        migrations[0]  = GaugeMigration({ gauge: 0x42D9eE7049F5dc573fe08330a3597Af17437EbB6, newReceiver: 0xb93a66C3935E483AA908748E75cBBB56BEc468ce }); // msUSD/msY
        migrations[1]  = GaugeMigration({ gauge: 0xDc2Df969EE5E66236B950F5c4c5f8aBe62035df2, newReceiver: 0x4f6344DEe88403dcd7bbe3452e136c2df906c561 }); // B-80BAL-20WETH/sdBal
        migrations[2]  = GaugeMigration({ gauge: 0x8Fb6eF455dcB9CF747576fF36196A4c4535b81D6, newReceiver: 0x33b984246c14Bc3b15fe7fe5e6B584C7389b2ed5 }); // wstETH/GOLD
        migrations[3]  = GaugeMigration({ gauge: 0x62A66eB9aBf7a788F48D0ce7C0C065df9e09dA19, newReceiver: 0xEaD9Da9EFd03dD1c637ed43A40775B637A515a00 }); // WETH/rETH
        migrations[4]  = GaugeMigration({ gauge: 0xcf72A84EdAAE931385E84Fb4c2eDee07a32822A6, newReceiver: 0xbaAA2568c0a374103A176dd58F2a9fF345FaC709 }); // msUSD/USDC
        migrations[5]  = GaugeMigration({ gauge: 0x9fdD52eFEb601E4Bc78b89C6490505B8aC637E9f, newReceiver: 0x0ae5f51F8C4d4720FB68818Dd0FbA05699d9Cadc }); // USDT/GHO/USDC
        migrations[6]  = GaugeMigration({ gauge: 0xd5A0Eb558d62780B10Ecc202D0049B89F6145073, newReceiver: 0xe9513f1FA20b29691564E1D0fF381D0aC293c619 }); // wstETH/tETH
        migrations[7]  = GaugeMigration({ gauge: 0x2F534f93928B99A4759a5C6a75a61b34132a06ff, newReceiver: 0x1C4992192AACb78549C54D22AFeD55b28DC48e16 }); // WETH/ALCX
        migrations[8]  = GaugeMigration({ gauge: 0x4eB7C7fD67B9b2C24d9fF1601ccDa5A01bD40c7f, newReceiver: 0x308255c0B3000d0A77a1fE73c35dD731dCC7b8e7 }); // WETH/SDEX
        migrations[9]  = GaugeMigration({ gauge: 0x1CCE9d493224A19FcB5f7fBade8478630141CB54, newReceiver: 0xF442E683cA87a7BD37599c5780d0c01312da3940 }); // wstETH/WETH
        migrations[10] = GaugeMigration({ gauge: 0x70A1c01902DAb7a45dcA1098Ca76A8314dd8aDbA, newReceiver: 0x1293FdbF7610D13398bD55b05326d696639CC361 }); // WETH/osETH
        migrations[11] = GaugeMigration({ gauge: 0x275dF57d2B23d53e20322b4bb71Bf1dCb21D0A00, newReceiver: 0x2a35827b2459b17241ffc6BbcB024bF20D9c0ac5 }); // WETH/AURA
        migrations[12] = GaugeMigration({ gauge: 0x6bA97C44AecF7CC15B05947c172a6D797cE96693, newReceiver: 0xd83BD3C7d66ae20A82b59cDcd11dEE9a805AE118 }); // AAVE/WETH
        migrations[13] = GaugeMigration({ gauge: 0x093E02dEC0b5A40c03D84eCdA6058AD91436923f, newReceiver: 0xb212e69118AC097A18E68297EcD2A28Baf136d5e }); // WBTC/PAXG/USDC
    }

    function run() public view {
        require(NEW_FACTORY != address(0), "NEW_FACTORY not set");

        console.log("==============================================");
        console.log("BALANCER RECEIVER UPGRADE - TIMELOCK CALLDATA");
        console.log("==============================================");
        console.log("");
        console.log("Old Factory:", OLD_FACTORY);
        console.log("New Factory:", NEW_FACTORY);
        console.log("");

        // Generate timelock calldata
        _generateTimelockCalldata();
    }

    function _generateTimelockCalldata() internal view {
        ProtocolController controller = ProtocolController(PROTOCOL_CONTROLLER);
        GaugeMigration[] memory migrations = getGaugeMigrations();

        // Validate all new receivers are set
        for (uint256 i = 0; i < migrations.length; i++) {
            require(migrations[i].newReceiver != address(0), "newReceiver not set for a gauge");
        }

        // Total calls:
        // [0] disableModule(OLD_FACTORY) on Gateway
        // [1] enableModule(NEW_FACTORY) on Gateway
        // [2..2+N*2-1] per-gauge: registerVault + set_rewards_receiver (2 calls each)
        // [2+N*2] setFactory(BALANCER, NEW_FACTORY)
        // [2+N*2+1] setRegistrar(NEW_FACTORY, true)
        // [2+N*2+2] setRegistrar(OLD_FACTORY, false)
        uint256 numGauges = migrations.length;
        uint256 numCalls = 3 + numGauges * 2 + 2; // disable + enable + per-gauge*2 + setFactory + setRegistrar*2

        address[] memory targets = new address[](numCalls);
        uint256[] memory values = new uint256[](numCalls);
        bytes[] memory payloads = new bytes[](numCalls);

        for (uint256 i = 0; i < numCalls; i++) {
            values[i] = 0;
        }

        // Build owner signature for Safe execTransaction
        bytes memory ownerSignature = abi.encodePacked(
            bytes32(uint256(uint160(PROTOCOL_TIMELOCK))), // r = owner address
            bytes32(0), // s = 0
            bytes1(0x01) // v = 1 (pre-approved by owner)
        );

        // Find previous module in the linked list for disableModule
        address prevModule = _findPrevModule(OLD_FACTORY);
        console.log("Previous module for old factory:", prevModule);

        // [0] disableModule on Gateway via execTransaction
        bytes memory disableModuleData = abi.encodeWithSelector(
            IModuleManager.disableModule.selector,
            prevModule,
            OLD_FACTORY
        );
        targets[0] = BALANCER_GATEWAY;
        payloads[0] = abi.encodeWithSelector(
            ISafe.execTransaction.selector,
            BALANCER_GATEWAY,
            0,
            disableModuleData,
            uint8(0),
            0,
            0,
            0,
            address(0),
            payable(address(0)),
            ownerSignature
        );

        // [1] enableModule on Gateway via execTransaction
        bytes memory enableModuleData = abi.encodeWithSelector(
            IModuleManager.enableModule.selector,
            NEW_FACTORY
        );
        targets[1] = BALANCER_GATEWAY;
        payloads[1] = abi.encodeWithSelector(
            ISafe.execTransaction.selector,
            BALANCER_GATEWAY,
            0,
            enableModuleData,
            uint8(0),
            0,
            0,
            0,
            address(0),
            payable(address(0)),
            ownerSignature
        );

        // Per-gauge calls
        for (uint256 i = 0; i < numGauges; i++) {
            uint256 baseIdx = 2 + i * 2;
            _buildGaugeCalls(controller, migrations[i], baseIdx, ownerSignature, targets, payloads);
        }

        // [N-2] setFactory
        uint256 factoryIdx = 2 + numGauges * 2;
        targets[factoryIdx] = PROTOCOL_CONTROLLER;
        payloads[factoryIdx] = abi.encodeWithSelector(
            ProtocolController.setFactory.selector,
            PROTOCOL_ID_BALANCER,
            NEW_FACTORY
        );

        // [N-1] setRegistrar(NEW_FACTORY, true)
        targets[factoryIdx + 1] = PROTOCOL_CONTROLLER;
        payloads[factoryIdx + 1] = abi.encodeWithSelector(
            ProtocolController.setRegistrar.selector,
            NEW_FACTORY,
            true
        );

        // [N] setRegistrar(OLD_FACTORY, false)
        targets[factoryIdx + 2] = PROTOCOL_CONTROLLER;
        payloads[factoryIdx + 2] = abi.encodeWithSelector(
            ProtocolController.setRegistrar.selector,
            OLD_FACTORY,
            false
        );

        // Generate unique salt
        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256(abi.encodePacked("BALANCER_RECEIVER_UPGRADE_V1"));

        // Get min delay
        uint256 minDelay = ProtocolTimelock(payable(PROTOCOL_TIMELOCK)).getMinDelay();

        // Encode batch calldata
        bytes memory scheduleBatchData = abi.encodeWithSelector(
            TimelockController.scheduleBatch.selector, targets, values, payloads, predecessor, salt, minDelay
        );

        bytes memory executeBatchData =
            abi.encodeWithSelector(TimelockController.executeBatch.selector, targets, values, payloads, predecessor, salt);

        console.log("");
        console.log("==============================================");
        console.log("TIMELOCK BATCH");
        console.log("==============================================");
        console.log("");
        console.log("Total calls:", numCalls);
        console.log("  [0] execTransaction -> disableModule(OLD_FACTORY) on Gateway");
        console.log("  [1] execTransaction -> enableModule(NEW_FACTORY) on Gateway");
        for (uint256 i = 0; i < numGauges; i++) {
            uint256 baseIdx = 2 + i * 2;
            console.log(
                string.concat("  [", vm.toString(baseIdx), "] registerVault(gauge", vm.toString(i), ")")
            );
            console.log(
                string.concat(
                    "  [", vm.toString(baseIdx + 1), "] execTransaction -> Locker.execute(gauge", vm.toString(i), ", set_rewards_receiver)"
                )
            );
        }
        console.log(
            string.concat("  [", vm.toString(factoryIdx), "] setFactory(BALANCER, NEW_FACTORY)")
        );
        console.log(
            string.concat("  [", vm.toString(factoryIdx + 1), "] setRegistrar(NEW_FACTORY, true)")
        );
        console.log(
            string.concat("  [", vm.toString(factoryIdx + 2), "] setRegistrar(OLD_FACTORY, false)")
        );

        console.log("");
        console.log("Min Delay:", minDelay, "seconds");
        console.log("         =", minDelay / 3600, "hours");
        console.log("");
        console.log("--- STEP 1: SCHEDULE BATCH ---");
        console.log("");
        console.log("From: <PROPOSER_ADDRESS>");
        console.log("To:", PROTOCOL_TIMELOCK);
        console.log("Value: 0");
        console.log("Data:");
        console.logBytes(scheduleBatchData);
        console.log("");
        console.log("--- STEP 2: EXECUTE BATCH (after delay) ---");
        console.log("");
        console.log("From: <EXECUTOR_ADDRESS>");
        console.log("To:", PROTOCOL_TIMELOCK);
        console.log("Value: 0");
        console.log("Data:");
        console.logBytes(executeBatchData);

        console.log("");
        console.log("==============================================");
        console.log("NEXT STEPS:");
        console.log("==============================================");
        console.log("1. Proposer calls scheduleBatch on timelock");
        console.log("2. Wait", minDelay / 3600, "hours");
        console.log("3. Executor calls executeBatch on timelock");
        console.log("4. Verify:");
        console.log("   - gateway.isModuleEnabled(OLD_FACTORY) == false");
        console.log("   - gateway.isModuleEnabled(NEW_FACTORY) == true");
        console.log("   - protocolController.factory(BALANCER) == NEW_FACTORY");
        console.log("   - protocolController.isRegistrar(NEW_FACTORY) == true");
        console.log("   - protocolController.isRegistrar(OLD_FACTORY) == false");
        console.log("   - For each gauge: rewardReceiver == newReceiver");
        console.log("   - For each gauge: gauge.rewards_receiver() == newReceiver");
        console.log("==============================================");
    }

    /// @notice Build the two timelock calls for a single gauge migration.
    function _buildGaugeCalls(
        ProtocolController controller,
        GaugeMigration memory migration,
        uint256 baseIdx,
        bytes memory ownerSignature,
        address[] memory targets,
        bytes[] memory payloads
    ) internal view {
        address gauge = migration.gauge;
        address newReceiver = migration.newReceiver;
        address vault = controller.vault(gauge);
        address asset = controller.asset(gauge);

        // [baseIdx] registerVault
        targets[baseIdx] = PROTOCOL_CONTROLLER;
        payloads[baseIdx] = abi.encodeWithSelector(
            ProtocolController.registerVault.selector,
            gauge,
            vault,
            asset,
            newReceiver,
            PROTOCOL_ID_BALANCER
        );

        // [baseIdx+1] set_rewards_receiver on gauge via Gateway → Locker
        payloads[baseIdx + 1] = _buildSetRewardReceiverPayload(gauge, newReceiver, ownerSignature);
        targets[baseIdx + 1] = BALANCER_GATEWAY;

        console.log("");
        console.log("  Gauge:", gauge);
        console.log("  Vault:", vault);
        console.log("  Asset:", asset);
        console.log("  New Receiver:", newReceiver);
    }

    /// @notice Encode execTransaction payload for set_rewards_receiver via Gateway → Locker.
    function _buildSetRewardReceiverPayload(
        address gauge,
        address newReceiver,
        bytes memory ownerSignature
    ) internal pure returns (bytes memory) {
        bytes memory setReceiverData = abi.encodeWithSignature("set_rewards_receiver(address)", newReceiver);
        bytes memory lockerExecuteData =
            abi.encodeWithSignature("execute(address,uint256,bytes)", gauge, 0, setReceiverData);

        return abi.encodeWithSelector(
            ISafe.execTransaction.selector,
            BALANCER_LOCKER,
            0,
            lockerExecuteData,
            uint8(0),
            0,
            0,
            0,
            address(0),
            payable(address(0)),
            ownerSignature
        );
    }

    /// @notice Find the previous module in the Safe's module linked list
    function _findPrevModule(address module) internal view returns (address) {
        address SENTINEL = address(0x1);
        (address[] memory modules,) = IModuleManager(BALANCER_GATEWAY).getModulesPaginated(SENTINEL, 100);

        if (modules.length > 0 && modules[0] == module) {
            return SENTINEL;
        }

        for (uint256 i = 1; i < modules.length; i++) {
            if (modules[i] == module) {
                return modules[i - 1];
            }
        }

        revert("Module not found in Gateway");
    }
}
