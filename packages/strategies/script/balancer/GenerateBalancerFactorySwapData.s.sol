// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

import {BalancerProtocol, BalancerLocker, BalancerStrategy} from "@address-book/src/BalancerEthereum.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";

import {BalancerFactory} from "src/integrations/balancer/BalancerFactory.sol";
import {RewardVault, IStrategy} from "src/RewardVault.sol";
import {CreateX} from "@shared/src/create/CreateX.sol";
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

/// @title GenerateBalancerFactorySwapData
/// @notice Generates timelock calldata for swapping Balancer factory and registering fixed vault.
/// @dev Generates timelock batch calldata for:
///      - Disable old factory module on Gateway
///      - Enable new factory module on Gateway
///      - Register new vault for affected gauge
///      - Swap factory addresses
///      - Update registrars
contract GenerateBalancerFactorySwapData is Script {
    /// @notice Protocol IDs
    bytes4 internal constant PROTOCOL_ID_BALANCER = bytes4(keccak256("BALANCER"));

    /// @notice Base salt prefix for all CREATE3 deployments
    string internal constant BASE_SALT = "STAKEDAO.STRATEGIES";

    /// @notice Affected vault details
    address public constant AFFECTED_GAUGE = 0xDc2Df969EE5E66236B950F5c4c5f8aBe62035df2;
    address public constant AFFECTED_LP_TOKEN = 0x2d011aDf89f0576C9B722c28269FcB5D50C2d179;
    address public constant AFFECTED_REWARD_RECEIVER = 0x32c3B9d14479562A97236Ab600154C8014AA53dA;

    /// @notice Infrastructure addresses
    address public constant PROTOCOL_CONTROLLER = CurveStrategy.PROTOCOL_CONTROLLER;
    address public constant PROTOCOL_TIMELOCK = CurveStrategy.PROTOCOL_TIMELOCK;
    address public constant BALANCER_ACCOUNTANT = BalancerStrategy.ACCOUNTANT;
    address public constant BALANCER_LOCKER = BalancerLocker.LOCKER;
    address public constant BALANCER_GATEWAY = BalancerStrategy.GATEWAY;
    address public constant REGISTRAR = CurveStrategy.REGISTRAR;
    address public constant AURA_SIDECAR_FACTORY = BalancerStrategy.AURA_SIDECAR_FACTORY;

    /// @notice Old factory
    address public constant OLD_FACTORY = BalancerStrategy.FACTORY;

    /// @notice Shared reward receiver implementation (same for all protocols)
    address public constant REWARD_RECEIVER_IMPLEMENTATION = CurveStrategy.REWARD_RECEIVER_IMPLEMENTATION;

    /// @notice Protocol addresses
    address public constant GAUGE_CONTROLLER = BalancerProtocol.GAUGE_CONTROLLER;
    address public constant AURA = AuraProtocol.AURA;
    address public constant AURA_BOOSTER = AuraProtocol.BOOSTER;

    /// @notice Already deployed addresses (from previous run)
    address public constant DEPLOYED_IMPLEMENTATION = 0xE83CEaf7e5dBC05b0cC4e5791e93809778E3A8CD;
    address public constant DEPLOYED_VAULT_CLONE = 0xA7D21F6e72449C8a97D0Ac321Fa01bEc65b48FAc;
    address public constant DEPLOYED_FACTORY = 0x1A77424eB212a9C9580653C019Cda7441850D81D;

    /// @notice Flag to indicate if running in test mode
    bool public isTest;

    /// @notice Set test mode
    function setTestMode(bool _isTest) external {
        isTest = _isTest;
    }

    function run() public returns (address factory) {
        console.log("==============================================");
        console.log("BALANCER COMPLETE FIX - TIMELOCK CALLDATA");
        console.log("==============================================");
        console.log("");
        console.log("Already deployed:");
        console.log("  Implementation:", DEPLOYED_IMPLEMENTATION);
        console.log("  Vault Clone:", DEPLOYED_VAULT_CLONE);
        console.log("  Factory:", DEPLOYED_FACTORY);
        console.log("");

        // Verify all deployed contracts
        _verifyDeployedContracts();

        factory = DEPLOYED_FACTORY;

        // Verify factory
        _verifyFactory(factory);

        // Generate timelock calldata
        _generateTimelockCalldata(factory);
    }

    function _verifyDeployedContracts() internal view {
        console.log("--- Verifying Previously Deployed Contracts ---");

        // Verify implementation
        RewardVault impl = RewardVault(DEPLOYED_IMPLEMENTATION);
        require(impl.PROTOCOL_ID() == PROTOCOL_ID_BALANCER, "Implementation has wrong PROTOCOL_ID");
        require(address(impl.ACCOUNTANT()) == BALANCER_ACCOUNTANT, "Implementation has wrong ACCOUNTANT");
        console.log("  Implementation: OK");

        // Verify clone
        RewardVault clone = RewardVault(DEPLOYED_VAULT_CLONE);
        require(clone.PROTOCOL_ID() == PROTOCOL_ID_BALANCER, "Clone has wrong PROTOCOL_ID");
        require(clone.gauge() == AFFECTED_GAUGE, "Clone has wrong gauge");
        require(clone.asset() == AFFECTED_LP_TOKEN, "Clone has wrong asset");
        console.log("  Vault Clone: OK");
        console.log("");
    }

    function _deployFactory() internal returns (address) {
        console.log("--- Deploying New Factory ---");

        BalancerFactory.ConstructorParams memory params = BalancerFactory.ConstructorParams({
            gaugeController: GAUGE_CONTROLLER,
            aura: AURA,
            auraBooster: AURA_BOOSTER,
            protocolController: PROTOCOL_CONTROLLER,
            accountant: BALANCER_ACCOUNTANT,
            vaultImplementation: DEPLOYED_IMPLEMENTATION, // Use Balancer-specific implementation
            rewardReceiverImplementation: REWARD_RECEIVER_IMPLEMENTATION,
            rewardReceiverMigrationModule: address(0),
            rewardRouter: address(0),
            locker: BALANCER_LOCKER,
            gateway: BALANCER_GATEWAY,
            auraSidecarFactory: AURA_SIDECAR_FACTORY,
            registrar: REGISTRAR
        });

        bytes32 salt = _getFactorySalt();
        bytes memory bytecode = abi.encodePacked(type(BalancerFactory).creationCode, abi.encode(params));

        address factory = CreateX.deployCreate3(salt, bytecode);
        console.log("  Factory deployed:", factory);

        return factory;
    }

    function _verifyFactory(address factory) internal view {
        console.log("");
        console.log("--- Verifying Factory ---");

        BalancerFactory f = BalancerFactory(factory);
        require(f.REWARD_VAULT_IMPLEMENTATION() == DEPLOYED_IMPLEMENTATION, "Factory has wrong vault implementation");
        require(f.LOCKER() == BALANCER_LOCKER, "Factory has wrong locker");
        require(f.GATEWAY() == BALANCER_GATEWAY, "Factory has wrong gateway");

        console.log("  REWARD_VAULT_IMPLEMENTATION:", f.REWARD_VAULT_IMPLEMENTATION());
        console.log("  LOCKER:", f.LOCKER());
        console.log("  Factory: OK");
    }

    function _generateTimelockCalldata(address factory) internal view {
        console.log("");
        console.log("==============================================");
        console.log("TIMELOCK CALLDATA");
        console.log("==============================================");

        ProtocolController controller = ProtocolController(PROTOCOL_CONTROLLER);

        // Check current state
        bool lockerApproved = controller.isValidAllocationTarget(AFFECTED_GAUGE, BALANCER_LOCKER);
        console.log("");
        console.log("Current state:");
        console.log("  BalancerLocker approved for gauge:", lockerApproved);
        console.log("  Old factory:", OLD_FACTORY);
        console.log("  New factory:", factory);

        // Build batch of calls:
        // 1. disableModule - disable old factory as module on Gateway (must come first - linked list)
        // 2. enableModule - enable new factory as module on Gateway
        // 3. registerVault - register new vault for affected gauge
        // 4. setFactory - set new factory for BALANCER protocol
        // 5. setRegistrar(newFactory, true) - enable new factory as registrar
        // 6. setRegistrar(oldFactory, false) - disable old factory as registrar

        uint256 numCalls = 6;

        address[] memory targets = new address[](numCalls);
        uint256[] memory values = new uint256[](numCalls);
        bytes[] memory payloads = new bytes[](numCalls);

        for (uint256 i = 0; i < numCalls; i++) {
            values[i] = 0;
        }

        // Find previous module in the linked list for disableModule
        // Safe modules are stored as: SENTINEL (0x1) -> module1 -> module2 -> ... -> SENTINEL
        address prevModule = _findPrevModule(OLD_FACTORY);
        console.log("  Previous module for old factory:", prevModule);

        // Build owner signature for Safe execTransaction
        // For contract owner: r = owner address (padded), s = 0, v = 1
        bytes memory ownerSignature = abi.encodePacked(
            bytes32(uint256(uint160(PROTOCOL_TIMELOCK))), // r = owner address
            bytes32(0), // s = 0
            bytes1(0x01) // v = 1 (pre-approved by owner)
        );

        // [0] disableModule on Gateway via execTransaction
        // Must disable old factory FIRST before enabling new one (linked list order matters)
        bytes memory disableModuleData = abi.encodeWithSelector(
            IModuleManager.disableModule.selector,
            prevModule,
            OLD_FACTORY
        );
        targets[0] = BALANCER_GATEWAY;
        payloads[0] = abi.encodeWithSelector(
            ISafe.execTransaction.selector,
            BALANCER_GATEWAY, // to: the Safe itself
            0, // value
            disableModuleData, // data: disableModule call
            uint8(0), // operation: Call
            0, // safeTxGas
            0, // baseGas
            0, // gasPrice
            address(0), // gasToken
            payable(address(0)), // refundReceiver
            ownerSignature // signatures
        );

        // [1] enableModule on Gateway via execTransaction
        // The timelock is the owner of the Gateway Safe, so it can call execTransaction
        bytes memory enableModuleData = abi.encodeWithSelector(
            IModuleManager.enableModule.selector,
            factory
        );
        targets[1] = BALANCER_GATEWAY;
        payloads[1] = abi.encodeWithSelector(
            ISafe.execTransaction.selector,
            BALANCER_GATEWAY, // to: the Safe itself
            0, // value
            enableModuleData, // data: enableModule call
            uint8(0), // operation: Call
            0, // safeTxGas
            0, // baseGas
            0, // gasPrice
            address(0), // gasToken
            payable(address(0)), // refundReceiver
            ownerSignature // signatures
        );

        // [2] registerVault
        targets[2] = PROTOCOL_CONTROLLER;
        payloads[2] = abi.encodeWithSelector(
            ProtocolController.registerVault.selector,
            AFFECTED_GAUGE,
            DEPLOYED_VAULT_CLONE,
            AFFECTED_LP_TOKEN,
            AFFECTED_REWARD_RECEIVER,
            PROTOCOL_ID_BALANCER
        );

        // [3] setFactory
        targets[3] = PROTOCOL_CONTROLLER;
        payloads[3] = abi.encodeWithSelector(
            ProtocolController.setFactory.selector,
            PROTOCOL_ID_BALANCER,
            factory
        );

        // [4] setRegistrar(newFactory, true)
        targets[4] = PROTOCOL_CONTROLLER;
        payloads[4] = abi.encodeWithSelector(
            ProtocolController.setRegistrar.selector,
            factory,
            true
        );

        // [5] setRegistrar(oldFactory, false)
        targets[5] = PROTOCOL_CONTROLLER;
        payloads[5] = abi.encodeWithSelector(
            ProtocolController.setRegistrar.selector,
            OLD_FACTORY,
            false
        );

        // Generate unique salt
        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256(abi.encodePacked("BALANCER_COMPLETE_FIX_V1"));

        // Get min delay
        uint256 minDelay = ProtocolTimelock(payable(PROTOCOL_TIMELOCK)).getMinDelay();

        // Encode calldata
        bytes memory scheduleBatchData = abi.encodeWithSelector(
            TimelockController.scheduleBatch.selector, targets, values, payloads, predecessor, salt, minDelay
        );

        bytes memory executeBatchData =
            abi.encodeWithSelector(TimelockController.executeBatch.selector, targets, values, payloads, predecessor, salt);

        console.log("");
        console.log("Timelock batch includes", numCalls, "calls:");
        console.log("  [0] execTransaction -> disableModule(oldFactory) on Gateway");
        console.log("  [1] execTransaction -> enableModule(newFactory) on Gateway");
        console.log("  [2] registerVault(gauge, newVault, asset, rewardReceiver, BALANCER)");
        console.log("  [3] setFactory(BALANCER, newFactory)");
        console.log("  [4] setRegistrar(newFactory, true)");
        console.log("  [5] setRegistrar(oldFactory, false)");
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
        console.log("--- INDIVIDUAL CALLS ---");

        string[6] memory callNames = [
            "execTransaction -> disableModule(oldFactory) on Gateway",
            "execTransaction -> enableModule(newFactory) on Gateway",
            "registerVault",
            "setFactory(BALANCER, newFactory)",
            "setRegistrar(newFactory, true)",
            "setRegistrar(oldFactory, false)"
        ];

        for (uint256 i = 0; i < numCalls; i++) {
            console.log("");
            console.log(string.concat("[", vm.toString(i), "] ", callNames[i]));
            console.log("Target:", targets[i]);
            console.log("Payload:");
            console.logBytes(payloads[i]);
        }

        console.log("");
        console.log("==============================================");
        console.log("NEXT STEPS:");
        console.log("==============================================");
        console.log("1. Proposer calls scheduleBatch on timelock");
        console.log("2. Wait", minDelay / 3600, "hours");
        console.log("3. Executor calls executeBatch on timelock");
        console.log("4. Verify:");
        console.log("   - gateway.isModuleEnabled(oldFactory) == false");
        console.log("   - gateway.isModuleEnabled(newFactory) == true");
        console.log("   - protocolController.vault(gauge) == newVault");
        console.log("   - protocolController.factory(BALANCER) == newFactory");
        console.log("   - protocolController.isRegistrar(newFactory) == true");
        console.log("   - protocolController.isRegistrar(oldFactory) == false");
        console.log("==============================================");
    }

    /// @notice Find the previous module in the Safe's module linked list
    /// @dev Safe modules are stored as: SENTINEL (0x1) -> module1 -> module2 -> ... -> SENTINEL
    function _findPrevModule(address module) internal view returns (address) {
        address SENTINEL = address(0x1);
        (address[] memory modules,) = IModuleManager(BALANCER_GATEWAY).getModulesPaginated(SENTINEL, 100);

        // If module is first in list, prev is SENTINEL
        if (modules.length > 0 && modules[0] == module) {
            return SENTINEL;
        }

        // Otherwise find the module before our target
        for (uint256 i = 1; i < modules.length; i++) {
            if (modules[i] == module) {
                return modules[i - 1];
            }
        }

        revert("Module not found in Gateway");
    }

    function _getFactorySalt() internal pure returns (bytes32) {
        // Use V4 to differentiate from previous factory deployments
        return keccak256(abi.encodePacked(BASE_SALT, ".", PROTOCOL_ID_BALANCER, ".", "BalancerFactory", ".V1.0.0.", "V4"));
    }

    function computeNewFactoryAddress() public view returns (address) {
        bytes32 salt = _getFactorySalt();
        return CreateX.computeCreate3Address(salt);
    }
}
