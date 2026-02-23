// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {
    BalancerProtocol,
    BalancerLocker,
    BalancerStrategy as BalancerStrategyAddresses
} from "@address-book/src/BalancerEthereum.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";
import {Core} from "@address-book/src/SDEthereum.sol";

import {BalancerFactory} from "src/integrations/balancer/BalancerFactory.sol";
import {ProtocolController} from "src/ProtocolController.sol";
import {Registrar} from "src/Registrar.sol";
import {RewardVault} from "src/RewardVault.sol";
import {CreateX} from "@shared/src/create/CreateX.sol";

import {IModuleManager} from "@interfaces/safe/IModuleManager.sol";
import {SafeLibrary, Safe} from "test/utils/SafeLibrary.sol";

/// @title DeployBalancerFactoryTest
/// @notice Integration test for Balancer Factory deployment flow.
/// @dev Tests the complete flow:
///      1. Simulate initial timelock (registers old factory)
///      2. Deploy new factory
///      3. Enable new factory as module on Gateway
///      4. Simulate correction timelock to swap factories
///      5. Create vault for shutdown gauge
contract DeployBalancerFactoryTest is Test {
    bytes4 internal constant PROTOCOL_ID = bytes4(keccak256("BALANCER"));
    string internal constant BASE_SALT = "STAKEDAO.STRATEGIES";

    // Existing infrastructure
    address public constant PROTOCOL_CONTROLLER = CurveStrategy.PROTOCOL_CONTROLLER;
    address public constant PROTOCOL_TIMELOCK = CurveStrategy.PROTOCOL_TIMELOCK;
    address public constant ACCOUNTANT = BalancerStrategyAddresses.ACCOUNTANT;
    address public constant GATEWAY = BalancerStrategyAddresses.GATEWAY;
    address public constant LOCKER = BalancerLocker.LOCKER;
    address public constant REGISTRAR = CurveStrategy.REGISTRAR;
    address public constant AURA_SIDECAR_FACTORY = BalancerStrategyAddresses.AURA_SIDECAR_FACTORY;
    address public constant STRATEGY = BalancerStrategyAddresses.STRATEGY;
    address public constant ALLOCATOR = BalancerStrategyAddresses.ALLOCATOR;
    address public constant FEE_RECEIVER = Core.TREASURY;

    // Shared implementations
    address public constant REWARD_VAULT_IMPLEMENTATION = CurveStrategy.REWARD_VAULT_IMPLEMENTATION;
    address public constant REWARD_RECEIVER_IMPLEMENTATION = CurveStrategy.REWARD_RECEIVER_IMPLEMENTATION;

    // Protocol addresses
    address public constant GAUGE_CONTROLLER = BalancerProtocol.GAUGE_CONTROLLER;
    address public constant AURA = AuraProtocol.AURA;
    address public constant AURA_BOOSTER = AuraProtocol.BOOSTER;

    // Old factory and test gauge
    address public constant OLD_FACTORY = BalancerStrategyAddresses.FACTORY;
    address public constant TEST_GAUGE = 0xDc2Df969EE5E66236B950F5c4c5f8aBe62035df2; // Shutdown in V1

    ProtocolController public controller;
    address public newFactory;

    function setUp() public {
        vm.createSelectFork("mainnet", 24217922);
        controller = ProtocolController(PROTOCOL_CONTROLLER);
    }

    /// @notice Test the complete deployment flow for the new factory.
    function test_fullDeploymentFlow() public {
        // 1. Simulate initial timelock execution (registers old factory)
        _simulateInitialTimelockExecution();

        // 2. Deploy new factory with V2 salt
        newFactory = _deployNewFactory();

        // 3. Enable new factory as module on Gateway (via GOVERNANCE)
        _enableFactoryModule(newFactory);

        // 4. Simulate correction timelock to swap factories
        _simulateCorrectionTimelockExecution();

        // 5. Verify new factory is active
        assertEq(controller.factory(PROTOCOL_ID), newFactory, "New factory should be registered");
        assertTrue(controller.isRegistrar(newFactory), "New factory should be a registrar");
        assertFalse(controller.isRegistrar(OLD_FACTORY), "Old factory should not be a registrar");
    }

    /// @notice Test that vault creation works for the shutdown gauge.
    function test_createVaultForShutdownGauge() public {
        // Setup: Run through the deployment flow
        _simulateInitialTimelockExecution();
        newFactory = _deployNewFactory();
        _enableFactoryModule(newFactory);
        _simulateCorrectionTimelockExecution();

        // Whitelist the gauge (since it's shutdown in V1, not in gauge controller)
        // Need to set permission for this test contract to call setAllowed on Registrar
        vm.prank(controller.owner());
        controller.setPermission(REGISTRAR, address(this), Registrar.setAllowed.selector, true);
        Registrar(REGISTRAR).setAllowed(PROTOCOL_ID, TEST_GAUGE, true);

        // Create vault for the test gauge
        (address vault, address rewardReceiver) = BalancerFactory(newFactory).create(TEST_GAUGE);

        // Verify vault was created and registered
        assertTrue(vault != address(0), "Vault should be created");
        assertTrue(rewardReceiver != address(0), "Reward receiver should be created");
        assertEq(controller.vault(TEST_GAUGE), vault, "Vault should be registered in controller");
        assertEq(controller.rewardReceiver(TEST_GAUGE), rewardReceiver, "Reward receiver should be registered");
        assertEq(RewardVault(vault).gauge(), TEST_GAUGE, "Vault gauge should match");
    }

    /// @notice Test that deployment produces a valid factory at a deterministic address.
    function test_deploymentProducesValidFactory() public {
        _simulateInitialTimelockExecution();

        // Deploy
        newFactory = _deployNewFactory();

        // Verify deployment succeeded
        assertTrue(newFactory != address(0), "Factory should be deployed");
        assertTrue(newFactory != OLD_FACTORY, "New factory should be different from old factory");

        // Verify it's a valid BalancerFactory by calling a view function
        assertEq(
            BalancerFactory(newFactory).GAUGE_CONTROLLER(),
            GAUGE_CONTROLLER,
            "Factory should have correct gauge controller"
        );
    }

    // ======== Internal Helper Functions ========

    /// @notice Simulates the initial timelock execution that registers the old factory.
    function _simulateInitialTimelockExecution() internal {
        vm.startPrank(PROTOCOL_TIMELOCK);

        // These calls simulate what the already-scheduled timelock would do
        controller.setFeeReceiver(PROTOCOL_ID, FEE_RECEIVER);
        if (controller.accountant(PROTOCOL_ID) == address(0)) {
            controller.setAccountant(PROTOCOL_ID, ACCOUNTANT);
        }
        controller.setStrategy(PROTOCOL_ID, STRATEGY);
        controller.setFactory(PROTOCOL_ID, OLD_FACTORY);
        controller.setAllocator(PROTOCOL_ID, ALLOCATOR);
        controller.setLocker(PROTOCOL_ID, LOCKER);
        controller.setGateway(PROTOCOL_ID, GATEWAY);
        controller.setRegistrar(OLD_FACTORY, true);
        controller.setRegistrar(AURA_SIDECAR_FACTORY, true);

        vm.stopPrank();
    }

    /// @notice Deploys the new factory with V2 salt.
    function _deployNewFactory() internal returns (address) {
        BalancerFactory.ConstructorParams memory params = BalancerFactory.ConstructorParams({
            gaugeController: GAUGE_CONTROLLER,
            aura: AURA,
            auraBooster: AURA_BOOSTER,
            protocolController: PROTOCOL_CONTROLLER,
            accountant: ACCOUNTANT,
            vaultImplementation: REWARD_VAULT_IMPLEMENTATION,
            rewardReceiverImplementation: REWARD_RECEIVER_IMPLEMENTATION,
            rewardReceiverMigrationModule: address(0),
            rewardRouter: address(0),
            locker: LOCKER,
            gateway: GATEWAY,
            auraSidecarFactory: AURA_SIDECAR_FACTORY,
            registrar: REGISTRAR
        });

        bytes32 salt = _getSaltV2();
        bytes memory bytecode = abi.encodePacked(type(BalancerFactory).creationCode, abi.encode(params));

        emit log_named_uint("HERE id", block.chainid);
        emit log_named_address("HERE deploy", CreateX.computeCreate3Address(salt));

        return CreateX.deployCreate3(salt, bytecode);
    }

    /// @notice Enables the factory as a module on the Gateway Safe.
    function _enableFactoryModule(address factory) internal {
        // Get current owner of Gateway Safe
        address owner = Safe(payable(GATEWAY)).getOwners()[0];

        // Build approval signature (owner approves via pre-signed hash pattern)
        bytes memory signatures = abi.encodePacked(uint256(uint160(owner)), uint8(0), uint256(1));

        vm.prank(owner);
        SafeLibrary.simpleExec({
            _safe: payable(GATEWAY),
            _target: GATEWAY,
            _data: abi.encodeWithSelector(IModuleManager.enableModule.selector, factory),
            _signatures: signatures
        });

        assertTrue(IModuleManager(GATEWAY).isModuleEnabled(factory), "Factory should be enabled as module");
    }

    /// @notice Simulates the correction timelock that swaps factory addresses.
    function _simulateCorrectionTimelockExecution() internal {
        vm.startPrank(PROTOCOL_TIMELOCK);

        // 1. Set new factory
        controller.setFactory(PROTOCOL_ID, newFactory);

        // 2. Disable old factory as registrar
        controller.setRegistrar(OLD_FACTORY, false);

        // 3. Enable new factory as registrar
        controller.setRegistrar(newFactory, true);

        vm.stopPrank();
    }

    /// @notice Generates the V2 salt for CREATE3 deployment.
    function _getSaltV2() internal pure returns (bytes32) {
        return
            keccak256(abi.encodePacked(BASE_SALT, ".", PROTOCOL_ID, ".", "BalancerFactory", ".V1.0.0.", "V2", "-test"));
    }
}
