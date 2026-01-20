// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script} from "forge-std/src/Script.sol";
import {console} from "forge-std/src/console.sol";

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

contract DeployRewardMigrationModule is Script {
    bytes4 public constant PROTOCOL_ID = bytes4(keccak256("CURVE"));

    address public constant OLD_STRATEGY = 0x69D61428d089C2F35Bf6a472F540D0F82D1EA2cd;

    ProtocolTimelock public protocolTimelock = ProtocolTimelock(payable(CS.PROTOCOL_TIMELOCK));
    ProtocolController public protocolController = ProtocolController(CS.PROTOCOL_CONTROLLER);

    RewardRouter public rewardRouter;
    OnlyBoostAllocator public allocator;
    CurveStrategy public strategy;
    CurveFactory public factory;
    ConvexSidecarFactory public sidecarFactory;
    ConvexSidecar public sidecarImplementation;
    RewardReceiver public rewardReceiverImplementation;

    Registrar public registrar;
    RewardReceiverMigrationModule module;

    function run() public {
        vm.startBroadcast();

        /// 0. Registrar.
        registrar = new Registrar({_protocolController: address(protocolController)});

        /// 1. Deploy the reward router.
        rewardRouter =
            new RewardRouter({_protocolController: address(protocolController), _merkleDistributor: address(0)});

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
            _oldSidecarFactory: CS.CONVEX_SIDECAR_FACTORY,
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

        vm.stopBroadcast();
    }
}
