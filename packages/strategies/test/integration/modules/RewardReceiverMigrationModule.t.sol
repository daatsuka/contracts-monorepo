// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {CurveStrategy as CS, CurveProtocol as CP, CurveLocker as CL} from "@address-book/src/CurveEthereum.sol";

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
    }


    /// Steps:
    /// 1. Set module as registrar in the ProtocolController
    /// 2. Set Factory as registrar in the ProtocolController
    /// 3. Set Convex Sidecar Factory as registrar in the ProtocolController

    /// 4. Set Factory as factory for PROTOCOL_ID in the ProtocolController
    /// 5. Set Allocator as allocator for PROTOCOL_ID in the ProtocolController
    /// 6. Set Strategy as strategy for PROTOCOL_ID in the ProtocolController

    /// 7. Remove current strategy as module in the Gateway
    /// 8. Add new strategy as module in the Gateway

    /// 9. Remove current factory as module in the Gateway
    /// 10. Add new factory as module in the Gateway
    /// 11. Add migration module as module in the Gateway
    function _scheduleTimelockTransaction() internal {}

    function test_setupMigrationModule() public view {
        assertEq(module.REWARD_ROUTER(), address(rewardRouter));
        assertEq(module.OLD_SIDECAR_FACTORY(), CS.CONVEX_SIDECAR_FACTORY);
        assertEq(module.NEW_SIDECAR_FACTORY(), address(sidecarFactory));
    }
}
