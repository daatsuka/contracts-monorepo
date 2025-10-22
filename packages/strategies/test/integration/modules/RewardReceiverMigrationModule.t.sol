// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {CurveStrategy as CS, CurveProtocol as CP, CurveLocker as CL} from "@address-book/src/CurveEthereum.sol";

import {IModuleManager} from "@interfaces/safe/IModuleManager.sol";
import {Safe, Enum} from "@safe/contracts/Safe.sol";

import {ProtocolController} from "src/ProtocolController.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";

import {RewardRouter} from "src/RewardRouter.sol";
import {RewardReceiver} from "src/RewardReceiver.sol";

import {ConvexSidecar} from "src/integrations/curve/ConvexSidecar.sol";
import {ConvexSidecarFactory} from "src/integrations/curve/ConvexSidecarFactory.sol";

import {CurveFactory} from "src/integrations/curve/CurveFactory.sol";
import {CurveStrategy} from "src/integrations/curve/CurveStrategy.sol";

import {OnlyBoostAllocator} from "src/integrations/curve/OnlyBoostAllocator.sol";

import {RewardReceiverMigrationModule} from "src/modules/RewardReceiverMigrationModule.sol";

contract RewardReceiverMigrationModuleTest is Test {

    address public constant OLD_STRATEGY = 0x69D61428d089C2F35Bf6a472F540D0F82D1EA2cd;

    bytes4 public constant PROTOCOL_ID = bytes4(keccak256("CURVE"));

    ProtocolTimelock public protocolTimelock = ProtocolTimelock(payable(CS.PROTOCOL_TIMELOCK));
    ProtocolController public protocolController   = ProtocolController(CS.PROTOCOL_CONTROLLER);

    RewardRouter public rewardRouter;
    OnlyBoostAllocator public allocator;
    CurveStrategy public strategy;
    CurveFactory public factory;
    ConvexSidecarFactory public sidecarFactory;
    ConvexSidecar public sidecarImplementation;
    RewardReceiver public rewardReceiverImplementation;

    RewardReceiverMigrationModule module;

    function setUp() public {
        vm.createSelectFork("mainnet", 23_633_970);

        /// 0. Mock the merkle distributor.
        address merkleDistributor = makeAddr("merkleDistributor");

        /// 1. Deploy the reward router.
        rewardRouter = new RewardRouter({_protocolController: address(protocolController), _merkleDistributor: merkleDistributor});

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
            _locker: CL.LOCKER,
            _gateway: CS.GATEWAY,
            _rewardRouter: address(rewardRouter),
            _oldSidecarFactory: CS.CONVEX_SIDECAR_FACTORY,
            _newSidecarFactory: address(sidecarFactory)
        });

        /// 5. Only Boost Allocator.
        allocator = new OnlyBoostAllocator({
            _locker: CL.LOCKER,
            _gateway: CS.GATEWAY,
            _convexSidecarFactory: address(sidecarFactory),
            _boostProvider: CP.VE_BOOST,
            _convexBoostHolder: CP.CONVEX_PROXY
        });

        /// 6. Curve Strategy.
        strategy = new CurveStrategy({
            _registry: address(protocolController),
            _locker: CL.LOCKER,
            _gateway: CS.GATEWAY,
            _minter: CP.MINTER
        });

        /// 7. Curve Factory.
        factory = new CurveFactory({
            gaugeController: CP.GAUGE_CONTROLLER,
            cvx: CP.CONVEX_TOKEN,
            oldStrategy: OLD_STRATEGY,
            booster: CP.CONVEX_BOOSTER,
            protocolController: address(protocolController),
            vaultImplementation: CS.REWARD_VAULT_IMPLEMENTATION,
            rewardReceiverImplementation: address(rewardReceiverImplementation),
            rewardReceiverMigrationModule: address(module),
            rewardRouter: address(rewardRouter),
            locker: CL.LOCKER,
            gateway: CS.GATEWAY,
            convexSidecarFactory: address(sidecarFactory)
        });

        _scheduleTimelockTransaction();

        /// Skip 2 days + 1 second to ensure the timelock is executed.
        skip(2 days + 1);

        _executeTimelockTransaction();
    }

    function test_setupMigrationModule() public view {
        assertEq(module.REWARD_ROUTER(), address(rewardRouter));
        assertEq(module.OLD_SIDECAR_FACTORY(), CS.CONVEX_SIDECAR_FACTORY);
        assertEq(module.NEW_SIDECAR_FACTORY(), address(sidecarFactory));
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
        address[] memory targets = new address[](13);
        uint256[] memory values = new uint256[](13);
        bytes[] memory payloads = new bytes[](13);

        // Group 1: Remove old contract permissions
        // 1. Remove old Factory as registrar in the ProtocolController
        targets[0] = address(protocolController);
        values[0] = 0;
        payloads[0] = abi.encodeWithSelector(protocolController.setRegistrar.selector, CS.FACTORY, false);

        // 2. Remove old Convex Sidecar Factory as registrar in the ProtocolController
        targets[1] = address(protocolController);
        values[1] = 0;
        payloads[1] = abi.encodeWithSelector(protocolController.setRegistrar.selector, CS.CONVEX_SIDECAR_FACTORY, false);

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
        payloads[8] = _buildDisableModulePayload(CS.STRATEGY);

        // 10. Add new strategy as module in the Gateway
        targets[9] = CS.GATEWAY;
        values[9] = 0;
        payloads[9] = _buildEnableModulePayload(address(strategy));

        // 11. Remove old factory as module in the Gateway
        targets[10] = CS.GATEWAY;
        values[10] = 0;
        payloads[10] = _buildDisableModulePayload(CS.FACTORY);

        // 12. Add new factory as module in the Gateway
        targets[11] = CS.GATEWAY;
        values[11] = 0;
        payloads[11] = _buildEnableModulePayload(address(factory));

        // 13. Add migration module as module in the Gateway
        targets[12] = CS.GATEWAY;
        values[12] = 0;
        payloads[12] = _buildEnableModulePayload(address(module));

        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256("RewardReceiverMigration");
        uint256 MIN_DELAY = protocolTimelock.getMinDelay();

        vm.prank(DAO.GOVERNANCE);
        protocolTimelock.scheduleBatch(targets, values, payloads, predecessor, salt, MIN_DELAY);
    }

    function _executeTimelockTransaction() internal {
        address[] memory targets = new address[](13);
        uint256[] memory values = new uint256[](13);
        bytes[] memory payloads = new bytes[](13);

        // Group 1: Remove old contract permissions
        targets[0] = address(protocolController);
        values[0] = 0;
        payloads[0] = abi.encodeWithSelector(protocolController.setRegistrar.selector, CS.FACTORY, false);

        targets[1] = address(protocolController);
        values[1] = 0;
        payloads[1] = abi.encodeWithSelector(protocolController.setRegistrar.selector, CS.CONVEX_SIDECAR_FACTORY, false);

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
        payloads[8] = _buildDisableModulePayload(CS.STRATEGY);

        targets[9] = CS.GATEWAY;
        values[9] = 0;
        payloads[9] = _buildEnableModulePayload(address(strategy));

        targets[10] = CS.GATEWAY;
        values[10] = 0;
        payloads[10] = _buildDisableModulePayload(CS.FACTORY);

        targets[11] = CS.GATEWAY;
        values[11] = 0;
        payloads[11] = _buildEnableModulePayload(address(factory));

        targets[12] = CS.GATEWAY;
        values[12] = 0;
        payloads[12] = _buildEnableModulePayload(address(module));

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
    /// @param moduleToDisable The module address to disable
    /// @return payload The encoded Safe.execTransaction call
    function _buildDisableModulePayload(address moduleToDisable) internal view returns (bytes memory payload) {
        address prevModule = _getPrevModule(moduleToDisable);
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

}
