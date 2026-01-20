// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";

import {IRewardRouter} from "src/interfaces/IRewardRouter.sol";

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {CurveStrategy as CS, CurveProtocol as CP, CurveLocker as CL} from "@address-book/src/CurveEthereum.sol";

import {IModuleManager} from "@interfaces/safe/IModuleManager.sol";
import {Safe, Enum} from "@safe/contracts/Safe.sol";

import {ProtocolController} from "src/ProtocolController.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";

import {Registrar} from "src/Registrar.sol";
import {RewardRouter} from "src/RewardRouter.sol";
import {RewardReceiver} from "src/RewardReceiver.sol";

import {ConvexSidecar} from "src/integrations/curve/ConvexSidecar.sol";
import {ConvexSidecarFactory} from "src/integrations/curve/ConvexSidecarFactory.sol";

import {CurveFactory} from "src/integrations/curve/CurveFactory.sol";
import {CurveStrategy} from "src/integrations/curve/CurveStrategy.sol";

import {OnlyBoostAllocator} from "src/integrations/curve/OnlyBoostAllocator.sol";

import {IAllocator} from "@interfaces/stake-dao/IAllocatorV2.sol";
import {IAccountant} from "src/interfaces/IAccountant.sol";
import {ICurveFactory} from "src/interfaces/IFactoryWithSidecar.sol";
import {IBalanceProvider} from "src/interfaces/IBalanceProvider.sol";
import {ILocker} from "@interfaces/stake-dao/ILocker.sol";

import {RewardReceiverMigrationModule} from "src/modules/RewardReceiverMigrationModule.sol";

contract RewardReceiverMigrationModuleTest is Test {
    address public constant OLD_STRATEGY = 0x69D61428d089C2F35Bf6a472F540D0F82D1EA2cd;

    bytes4 public constant PROTOCOL_ID = bytes4(keccak256("CURVE"));

    address internal constant TARGET_GAUGE = 0xf69Fb60B79E463384b40dbFDFB633AB5a863C9A2;

    ProtocolTimelock public protocolTimelock = ProtocolTimelock(payable(CS.PROTOCOL_TIMELOCK));
    ProtocolController public protocolController = ProtocolController(CS.PROTOCOL_CONTROLLER);

    address public constant OLD_SIDECAR_FACTORY = 0x7Fa7fDb80b17f502C323D14Fa654a1e56B03C592;

    address public constant OLD_FACTORY = 0x37B015FA4Ba976c57E8e3A0084288d9DcEA06003;
    address public constant OLD_V2_STRATEGY = 0x7D0775442d5961AE7090e4EC6C76180e8EEeEf54;

    Registrar public registrar;
    RewardRouter public rewardRouter;
    OnlyBoostAllocator public allocator;
    CurveStrategy public strategy;
    CurveFactory public factory;
    ConvexSidecarFactory public sidecarFactory;
    ConvexSidecar public sidecarImplementation;
    RewardReceiver public rewardReceiverImplementation;

    RewardReceiverMigrationModule module;

    // Cached prevModule values computed at the initial state (before any modifications)
    address private prevModuleForOldStrategy;
    address private prevModuleForOldFactory;

    event LockerOnlyUpdated(address indexed gauge, bool lockerOnly);

    function setUp() public {
        vm.createSelectFork("mainnet", 23_640_009);

        address merkleDistributor = makeAddr("merkleDistributor");

        /// 0. Deploy the registrar.
        registrar = new Registrar({_protocolController: address(protocolController)});

        /// 1. Deploy the reward router.
        rewardRouter =
            new RewardRouter({_protocolController: address(protocolController), _merkleDistributor: merkleDistributor});

        /// 2. Deploy the reward receiver.
        rewardReceiverImplementation = new RewardReceiver();

        /// 3. Convex Implementation.
        sidecarImplementation = new ConvexSidecar({
            _accountant: CS.ACCOUNTANT,
            _protocolController: address(protocolController),
            _cvx: CP.CONVEX_TOKEN,
            _booster: CP.CONVEX_BOOSTER
        });

        /// 4. Convex Sidecar Factory.
        sidecarFactory = new ConvexSidecarFactory({
            _implementation: address(sidecarImplementation),
            _protocolController: address(protocolController),
            _booster: CP.CONVEX_BOOSTER
        });

        /// 5. Reward Receiver Migration Module.
        module = new RewardReceiverMigrationModule({
            _protocolId: PROTOCOL_ID,
            _protocolController: address(protocolController),
            _accountant: CS.ACCOUNTANT,
            _locker: CL.LOCKER,
            _gateway: CS.GATEWAY,
            _rewardRouter: address(rewardRouter),
            _oldSidecarFactory: OLD_SIDECAR_FACTORY,
            _newSidecarFactory: address(sidecarFactory)
        });

        /// 5. Only Boost Allocator.
        allocator = new OnlyBoostAllocator({
            _locker: CL.LOCKER,
            _gateway: CS.GATEWAY,
            _protocolController: address(protocolController),
            _sidecarFactory: address(sidecarFactory),
            _boostProvider: CP.VE_BOOST,
            _sidecarBoostHolder: CP.CONVEX_PROXY,
            _protocolId: PROTOCOL_ID,
            _veCrv: CP.VECRV,
            _gaugeController: CP.GAUGE_CONTROLLER
        });

        /// 6. Curve Strategy.
        strategy = new CurveStrategy({
            _registry: address(protocolController),
            _accountant: CS.ACCOUNTANT,
            _locker: CL.LOCKER,
            _gateway: CS.GATEWAY,
            _minter: CP.MINTER
        });

        CurveFactory.ConstructorParams memory params = CurveFactory.ConstructorParams({
            gaugeController: CP.GAUGE_CONTROLLER,
            cvx: CP.CONVEX_TOKEN,
            oldStrategy: OLD_STRATEGY,
            booster: CP.CONVEX_BOOSTER,
            protocolController: address(protocolController),
            accountant: CS.ACCOUNTANT,
            vaultImplementation: CS.REWARD_VAULT_IMPLEMENTATION,
            rewardReceiverImplementation: address(rewardReceiverImplementation),
            rewardReceiverMigrationModule: address(module),
            rewardRouter: address(rewardRouter),
            locker: CL.LOCKER,
            gateway: CS.GATEWAY,
            convexSidecarFactory: address(sidecarFactory),
            registrar: address(registrar)
        });

        /// 7. Curve Factory.
        factory = new CurveFactory(params);

        // Compute prevModule values ONCE at the initial state
        // Both schedule and execute will use these same values
        prevModuleForOldStrategy = _getPrevModule(OLD_V2_STRATEGY);

        // If old factory comes after old strategy in the linked list,
        // the prevModule for old factory becomes the prevModule of old strategy
        address tempPrevForFactory = _getPrevModule(OLD_FACTORY);
        if (tempPrevForFactory == OLD_V2_STRATEGY) {
            prevModuleForOldFactory = prevModuleForOldStrategy;
        } else {
            prevModuleForOldFactory = tempPrevForFactory;
        }

        _scheduleTimelockTransaction();

        /// Skip 2 days + 1 second to ensure the timelock is executed.
        skip(2 days + 1);

        _executeTimelockTransaction();

        vm.startPrank(DAO.GOVERNANCE);
        protocolController.setPermission(address(rewardRouter), address(this), RewardRouter.execute.selector, true);
        protocolController.setPermission(
            address(allocator), address(CL.LOCKER), OnlyBoostAllocator.setLockerOnly.selector, true
        );
        vm.stopPrank();
    }

    function test_setupMigrationModule() public view {
        // Verify module configuration
        assertEq(module.REWARD_ROUTER(), address(rewardRouter), "Module reward router mismatch");
        assertEq(module.OLD_SIDECAR_FACTORY(), OLD_SIDECAR_FACTORY, "Module old sidecar factory mismatch");
        assertEq(module.NEW_SIDECAR_FACTORY(), address(sidecarFactory), "Module new sidecar factory mismatch");

        // Group 1: Verify old contract permissions removed
        assertFalse(protocolController.isRegistrar(OLD_FACTORY), "Old factory should not be registrar");
        assertFalse(protocolController.isRegistrar(OLD_SIDECAR_FACTORY), "Old sidecar factory should not be registrar");

        // Group 2: Verify new contract permissions granted
        assertTrue(protocolController.isRegistrar(address(module)), "Migration module should be registrar");
        assertTrue(protocolController.isRegistrar(address(factory)), "New factory should be registrar");
        assertTrue(protocolController.isRegistrar(address(sidecarFactory)), "New sidecar factory should be registrar");

        // Group 3: Verify protocol components updated
        assertEq(protocolController.factory(PROTOCOL_ID), address(factory), "Protocol factory not updated");
        assertEq(protocolController.allocator(PROTOCOL_ID), address(allocator), "Protocol allocator not updated");
        assertEq(protocolController.strategy(PROTOCOL_ID), address(strategy), "Protocol strategy not updated");

        // Group 4: Verify Gateway modules updated
        assertFalse(IModuleManager(CS.GATEWAY).isModuleEnabled(OLD_V2_STRATEGY), "Old strategy should not be enabled");
        assertTrue(IModuleManager(CS.GATEWAY).isModuleEnabled(address(strategy)), "New strategy should be enabled");
        assertFalse(IModuleManager(CS.GATEWAY).isModuleEnabled(OLD_FACTORY), "Old factory should not be enabled");
        assertTrue(IModuleManager(CS.GATEWAY).isModuleEnabled(address(factory)), "New factory should be enabled");
        assertTrue(IModuleManager(CS.GATEWAY).isModuleEnabled(address(module)), "Migration module should be enabled");
    }

    function test_migrate() public {
        address gauge = TARGET_GAUGE;

        address vault = protocolController.vault(gauge);
        address asset = protocolController.asset(gauge);
        address legacyRewardReceiver = protocolController.rewardReceiver(gauge);
        address legacySidecar = ConvexSidecarFactory(OLD_SIDECAR_FACTORY).sidecar(gauge);

        assertNotEq(vault, address(0), "Gauge not registered");
        assertNotEq(asset, address(0), "Gauge asset missing");
        assertNotEq(legacyRewardReceiver, address(0), "Legacy reward receiver missing");
        assertEq(sidecarFactory.sidecar(gauge), address(0), "New sidecar already deployed");

        bool hadLegacySidecar = legacySidecar != address(0);
        uint256 legacyPid;
        if (hadLegacySidecar) {
            legacyPid = ConvexSidecar(legacySidecar).pid();
            assertTrue(
                protocolController.isValidAllocationTarget(gauge, legacySidecar), "Legacy sidecar not whitelisted"
            );
            assertFalse(allocator.lockerOnly(gauge), "Allocator unexpectedly locker-only");

            vm.expectEmit(true, true, true, true, address(allocator));
            emit LockerOnlyUpdated(gauge, true);

            vm.expectEmit(true, true, true, true, address(allocator));
            emit LockerOnlyUpdated(gauge, false);
        }

        bytes memory initData = abi.encodePacked(vault, legacyRewardReceiver, address(rewardRouter));
        bytes32 salt = keccak256(initData);
        address expectedNewRewardReceiver = Clones.predictDeterministicAddressWithImmutableArgs(
            factory.REWARD_RECEIVER_IMPLEMENTATION(), initData, salt, address(module)
        );

        module.migrate(gauge);

        address newRewardReceiver = protocolController.rewardReceiver(gauge);
        assertNotEq(newRewardReceiver, legacyRewardReceiver, "Reward receiver not updated");
        assertEq(newRewardReceiver, expectedNewRewardReceiver, "Reward receiver address mismatch");

        RewardReceiver receiver = RewardReceiver(newRewardReceiver);
        assertEq(address(receiver.rewardVault()), vault, "Reward vault immutable mismatch");
        assertEq(receiver.legacyRewardReceiver(), legacyRewardReceiver, "Legacy receiver immutable mismatch");
        assertEq(receiver.rewardRouter(), address(rewardRouter), "Reward router immutable mismatch");

        vm.expectRevert(RewardReceiver.OnlyRewardRouter.selector);
        receiver.pullRewards(address(0xdead));

        // Vault metadata must be intact
        assertEq(protocolController.vault(gauge), vault, "Vault changed unexpectedly");
        assertEq(protocolController.asset(gauge), asset, "Asset changed unexpectedly");
        assertTrue(protocolController.isValidAllocationTarget(gauge, CL.LOCKER), "Locker should remain whitelisted");

        address newSidecar = sidecarFactory.sidecar(gauge);

        if (hadLegacySidecar) {
            assertEq(ConvexSidecar(legacySidecar).balanceOf(), 0, "Legacy sidecar not fully drained");
            assertNotEq(newSidecar, address(0), "New sidecar not created");
            assertFalse(
                protocolController.isValidAllocationTarget(gauge, legacySidecar), "Legacy sidecar still whitelisted"
            );
            assertTrue(protocolController.isValidAllocationTarget(gauge, newSidecar), "New sidecar not whitelisted");
            assertEq(ConvexSidecar(newSidecar).pid(), legacyPid, "Sidecar PID mismatch");
        } else {
            assertEq(newSidecar, address(0), "Unexpected sidecar deployment");
        }

        assertFalse(allocator.lockerOnly(gauge), "Allocator locker-only flag should be cleared");

        // Re-running the migrate must not alter state or resurrect legacy sidecar
        module.migrate(gauge);

        assertEq(
            protocolController.rewardReceiver(gauge), newRewardReceiver, "Reward receiver changed after idempotent call"
        );
        if (hadLegacySidecar) {
            assertEq(sidecarFactory.sidecar(gauge), newSidecar, "Sidecar changed after idempotent call");
            assertFalse(
                protocolController.isValidAllocationTarget(gauge, legacySidecar), "Legacy sidecar re-whitelisted"
            );
            assertTrue(
                protocolController.isValidAllocationTarget(gauge, newSidecar), "New sidecar no longer whitelisted"
            );
        } else {
            assertEq(sidecarFactory.sidecar(gauge), address(0), "Sidecar unexpectedly deployed on idempotent call");
        }
        assertFalse(allocator.lockerOnly(gauge), "Allocator locker-only flag flipped on idempotent call");

        bytes[] memory harvestData = new bytes[](1);
        harvestData[0] = "ExtraRewards";

        address[] memory gauges = new address[](1);
        gauges[0] = gauge;

        /// 1b.1
        IAccountant(CS.ACCOUNTANT).harvest(gauges, harvestData, msg.sender);

        bytes[] memory calls = new bytes[](1);
        calls[0] = abi.encodeWithSelector(IRewardRouter.distributeAll.selector, TARGET_GAUGE);

        rewardRouter.execute(calls);
    }

    function test_migrate_revertsWhenFactorySidecarMismatch() public {
        address wrongSidecarFactory = address(0xBEEF);
        MockCurveFactory fakeFactory = new MockCurveFactory(address(rewardReceiverImplementation), wrongSidecarFactory);

        vm.prank(address(protocolTimelock));
        protocolController.setFactory(PROTOCOL_ID, address(fakeFactory));

        vm.expectRevert(
            abi.encodeWithSelector(
                RewardReceiverMigrationModule.UnexpectedSidecarFactory.selector,
                address(sidecarFactory),
                wrongSidecarFactory
            )
        );
        module.migrate(TARGET_GAUGE);

        vm.prank(address(protocolTimelock));
        protocolController.setFactory(PROTOCOL_ID, address(factory));
    }

    //////////////////////////////////////////////////////
    // --- INTERNAL FUNCTIONS
    //////////////////////////////////////////////////////

    /// Steps:
    ///
    /// Group 1: Remove old contract permissions
    /// 1. Remove old Factory as registrar in the ProtocolController
    /// 2. Remove old Convex Sidecar Factory as registrar in the ProtocolController
    ///
    /// Group 2: Set new contract permissions
    /// 3. Set migration module as registrar in the ProtocolController
    /// 4. Set new Factory as registrar in the ProtocolController
    /// 5. Set new Convex Sidecar Factory as registrar in the ProtocolController
    ///
    /// Group 3: Set protocol components in ProtocolController
    /// 6. Set new Factory as factory for PROTOCOL_ID in the ProtocolController
    /// 7. Set new Allocator as allocator for PROTOCOL_ID in the ProtocolController
    /// 8. Set new Strategy as strategy for PROTOCOL_ID in the ProtocolController
    ///
    /// Group 4: Update Gateway modules
    /// 9. Remove old strategy as module in the Gateway
    /// 10. Add new strategy as module in the Gateway
    /// 11. Remove old factory as module in the Gateway
    /// 12. Add new factory as module in the Gateway
    /// 13. Add migration module as module in the Gateway
    function _scheduleTimelockTransaction() internal {
        address[] memory targets = new address[](16);
        uint256[] memory values = new uint256[](16);
        bytes[] memory payloads = new bytes[](16);

        // Group 1: Remove old contract permissions
        // 1. Remove old Factory as registrar in the ProtocolController
        targets[0] = address(protocolController);
        values[0] = 0;
        payloads[0] = abi.encodeWithSelector(protocolController.setRegistrar.selector, OLD_FACTORY, false);

        // 2. Remove old Convex Sidecar Factory as registrar in the ProtocolController
        targets[1] = address(protocolController);
        values[1] = 0;
        payloads[1] = abi.encodeWithSelector(protocolController.setRegistrar.selector, OLD_SIDECAR_FACTORY, false);

        // Group 2: Set new contract permissions
        // 3. Set migration module as registrar in the ProtocolController
        targets[2] = address(protocolController);
        values[2] = 0;
        payloads[2] = abi.encodeWithSelector(protocolController.setRegistrar.selector, address(module), true);

        // 4. Set new Factory as registrar in the ProtocolController
        targets[3] = address(protocolController);
        values[3] = 0;
        payloads[3] = abi.encodeWithSelector(protocolController.setRegistrar.selector, address(factory), true);

        // 5. Set new Convex Sidecar Factory as registrar in the ProtocolController
        targets[4] = address(protocolController);
        values[4] = 0;
        payloads[4] = abi.encodeWithSelector(protocolController.setRegistrar.selector, address(sidecarFactory), true);

        // Group 3: Set protocol components in ProtocolController
        // 6. Set new Factory as factory for PROTOCOL_ID in the ProtocolController
        targets[5] = address(protocolController);
        values[5] = 0;
        payloads[5] = abi.encodeWithSelector(protocolController.setFactory.selector, PROTOCOL_ID, address(factory));

        // 7. Set new Allocator as allocator for PROTOCOL_ID in the ProtocolController
        targets[6] = address(protocolController);
        values[6] = 0;
        payloads[6] = abi.encodeWithSelector(protocolController.setAllocator.selector, PROTOCOL_ID, address(allocator));

        // 8. Set new Strategy as strategy for PROTOCOL_ID in the ProtocolController
        targets[7] = address(protocolController);
        values[7] = 0;
        payloads[7] = abi.encodeWithSelector(protocolController.setStrategy.selector, PROTOCOL_ID, address(strategy));

        // Group 4: Update Gateway modules
        // Note: Gateway Safe is owned by the Timelock, so we wrap calls in Safe.execTransaction

        // 9. Remove old strategy as module in the Gateway
        targets[8] = CS.GATEWAY;
        values[8] = 0;
        payloads[8] = _buildDisableModulePayload(prevModuleForOldStrategy, OLD_V2_STRATEGY);

        // 10. Add new strategy as module in the Gateway
        targets[9] = CS.GATEWAY;
        values[9] = 0;
        payloads[9] = _buildEnableModulePayload(address(strategy));

        // 11. Remove old factory as module in the Gateway
        targets[10] = CS.GATEWAY;
        values[10] = 0;
        payloads[10] = _buildDisableModulePayload(prevModuleForOldFactory, OLD_FACTORY);

        // 12. Add new factory as module in the Gateway
        targets[11] = CS.GATEWAY;
        values[11] = 0;
        payloads[11] = _buildEnableModulePayload(address(factory));

        // 13. Add migration module as module in the Gateway
        targets[12] = CS.GATEWAY;
        values[12] = 0;
        payloads[12] = _buildEnableModulePayload(address(module));

        // Group 5: Update Curve Minter approvals (via Locker execute)
        // 14. Approve new strategy to mint rewards
        targets[13] = CS.GATEWAY;
        values[13] = 0;
        payloads[13] = _buildLockerExecutePayload(
            CP.MINTER, abi.encodeWithSignature("toggle_approve_mint(address)", address(strategy))
        );

        // 15. Revoke legacy strategy minting rights
        targets[14] = CS.GATEWAY;
        values[14] = 0;
        payloads[14] = _buildLockerExecutePayload(
            CP.MINTER, abi.encodeWithSignature("toggle_approve_mint(address)", OLD_STRATEGY)
        );

        targets[15] = address(protocolController);
        values[15] = 0;
        payloads[15] =
            abi.encodeWithSelector(protocolController.setPermissionSetter.selector, address(DAO.GOVERNANCE), true);

        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256("RewardReceiverMigration");
        uint256 MIN_DELAY = protocolTimelock.getMinDelay();

        vm.prank(DAO.GOVERNANCE);
        protocolTimelock.scheduleBatch(targets, values, payloads, predecessor, salt, MIN_DELAY);
    }

    function _executeTimelockTransaction() internal {
        address[] memory targets = new address[](16);
        uint256[] memory values = new uint256[](16);
        bytes[] memory payloads = new bytes[](16);

        // Group 1: Remove old contract permissions
        targets[0] = address(protocolController);
        values[0] = 0;
        payloads[0] = abi.encodeWithSelector(protocolController.setRegistrar.selector, OLD_FACTORY, false);

        targets[1] = address(protocolController);
        values[1] = 0;
        payloads[1] = abi.encodeWithSelector(protocolController.setRegistrar.selector, OLD_SIDECAR_FACTORY, false);

        // Group 2: Set new contract permissions
        targets[2] = address(protocolController);
        values[2] = 0;
        payloads[2] = abi.encodeWithSelector(protocolController.setRegistrar.selector, address(module), true);

        targets[3] = address(protocolController);
        values[3] = 0;
        payloads[3] = abi.encodeWithSelector(protocolController.setRegistrar.selector, address(factory), true);

        targets[4] = address(protocolController);
        values[4] = 0;
        payloads[4] = abi.encodeWithSelector(protocolController.setRegistrar.selector, address(sidecarFactory), true);

        // Group 3: Set protocol components in ProtocolController
        targets[5] = address(protocolController);
        values[5] = 0;
        payloads[5] = abi.encodeWithSelector(protocolController.setFactory.selector, PROTOCOL_ID, address(factory));

        targets[6] = address(protocolController);
        values[6] = 0;
        payloads[6] = abi.encodeWithSelector(protocolController.setAllocator.selector, PROTOCOL_ID, address(allocator));

        targets[7] = address(protocolController);
        values[7] = 0;
        payloads[7] = abi.encodeWithSelector(protocolController.setStrategy.selector, PROTOCOL_ID, address(strategy));

        // Group 4: Update Gateway modules
        targets[8] = CS.GATEWAY;
        values[8] = 0;
        payloads[8] = _buildDisableModulePayload(prevModuleForOldStrategy, OLD_V2_STRATEGY);

        targets[9] = CS.GATEWAY;
        values[9] = 0;
        payloads[9] = _buildEnableModulePayload(address(strategy));

        targets[10] = CS.GATEWAY;
        values[10] = 0;
        payloads[10] = _buildDisableModulePayload(prevModuleForOldFactory, OLD_FACTORY);

        targets[11] = CS.GATEWAY;
        values[11] = 0;
        payloads[11] = _buildEnableModulePayload(address(factory));

        targets[12] = CS.GATEWAY;
        values[12] = 0;
        payloads[12] = _buildEnableModulePayload(address(module));

        targets[13] = CS.GATEWAY;
        values[13] = 0;
        payloads[13] = _buildLockerExecutePayload(
            CP.MINTER, abi.encodeWithSignature("toggle_approve_mint(address)", address(strategy))
        );

        targets[14] = CS.GATEWAY;
        values[14] = 0;
        payloads[14] = _buildLockerExecutePayload(
            CP.MINTER, abi.encodeWithSignature("toggle_approve_mint(address)", OLD_STRATEGY)
        );

        targets[15] = address(protocolController);
        values[15] = 0;
        payloads[15] =
            abi.encodeWithSelector(protocolController.setPermissionSetter.selector, address(DAO.GOVERNANCE), true);

        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256("RewardReceiverMigration");

        vm.prank(DAO.GOVERNANCE);
        protocolTimelock.executeBatch(targets, values, payloads, predecessor, salt);
    }

    function _getPrevModule(address moduleToFind) internal view returns (address prevModule) {
        (address[] memory modules,) = IModuleManager(CS.GATEWAY).getModulesPaginated(address(0x1), 100);
        prevModule = address(0x1); // sentinel
        for (uint256 i = 0; i < modules.length; i++) {
            if (modules[i] == moduleToFind) {
                break;
            }
            prevModule = modules[i];
        }
    }

    /// @notice Helper to create Safe.execTransaction payload for disabling a module
    /// @param prevModule The previous module in the linked list
    /// @param moduleToDisable The module address to disable
    /// @return payload The encoded Safe.execTransaction call
    function _buildDisableModulePayload(address prevModule, address moduleToDisable)
        internal
        view
        returns (bytes memory payload)
    {
        payload = abi.encodeCall(
            Safe.execTransaction,
            (
                CS.GATEWAY, // to
                0, // value
                abi.encodeWithSelector(IModuleManager.disableModule.selector, prevModule, moduleToDisable), // data
                Enum.Operation.Call, // operation
                0, // safeTxGas
                0, // baseGas
                0, // gasPrice
                address(0), // gasToken
                payable(0), // refundReceiver
                abi.encodePacked(uint256(uint160(address(protocolTimelock))), uint8(0), uint256(1)) // signatures
            )
        );
    }

    /// @notice Helper to create Safe.execTransaction payload for enabling a module
    /// @param moduleToEnable The module address to enable
    /// @return payload The encoded Safe.execTransaction call
    function _buildEnableModulePayload(address moduleToEnable) internal view returns (bytes memory payload) {
        payload = abi.encodeCall(
            Safe.execTransaction,
            (
                CS.GATEWAY, // to
                0, // value
                abi.encodeWithSelector(IModuleManager.enableModule.selector, moduleToEnable), // data
                Enum.Operation.Call, // operation
                0, // safeTxGas
                0, // baseGas
                0, // gasPrice
                address(0), // gasToken
                payable(0), // refundReceiver
                abi.encodePacked(uint256(uint160(address(protocolTimelock))), uint8(0), uint256(1)) // signatures
            )
        );
    }

    /// @notice Helper to route a call through the gateway Safe into the locker, which then executes the target call.
    /// @param target The contract the locker should interact with.
    /// @param callData Calldata to forward to the target.
    /// @return payload Encoded Safe.execTransaction call ready for the timelock.
    function _buildLockerExecutePayload(address target, bytes memory callData)
        internal
        view
        returns (bytes memory payload)
    {
        payload = abi.encodeCall(
            Safe.execTransaction,
            (
                CL.LOCKER, // to (locker address)
                0, // value
                abi.encodeWithSelector(ILocker.execute.selector, target, uint256(0), callData), // data
                Enum.Operation.Call, // operation
                0, // safeTxGas
                0, // baseGas
                0, // gasPrice
                address(0), // gasToken
                payable(0), // refundReceiver
                abi.encodePacked(uint256(uint160(address(protocolTimelock))), uint8(0), uint256(1)) // signatures
            )
        );
    }
}

contract MockCurveFactory is ICurveFactory {
    address public immutable rewardReceiverImplementation;
    address public immutable sidecarFactory;

    constructor(address rewardReceiverImplementation_, address sidecarFactory_) {
        rewardReceiverImplementation = rewardReceiverImplementation_;
        sidecarFactory = sidecarFactory_;
    }

    function createVault(address) external pure override returns (address vault, address rewardReceiver) {
        revert("MockCurveFactory: no vault");
    }

    function syncRewardTokens(address) external pure override {
        revert("MockCurveFactory: no sync");
    }

    function REWARD_RECEIVER_IMPLEMENTATION() external view override returns (address) {
        return rewardReceiverImplementation;
    }

    function CONVEX_SIDECAR_FACTORY() external view override returns (address) {
        return sidecarFactory;
    }
}
