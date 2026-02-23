// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Core} from "@address-book/src/SDEthereum.sol";
import {IL2Booster} from "@interfaces/convex/IL2Booster.sol";

import {CurveLocker, CurveProtocol, CurveStrategy as CurveStrategyEthereum} from "@address-book/src/CurveEthereum.sol";

import {IChildLiquidityGaugeFactory} from "@interfaces/curve/IChildLiquidityGaugeFactory.sol";

import "script/curve/BaseCurveDeploy.sol";

contract DeployMainnet is BaseCurveDeploy {
    // All pool IDs from the old tests
    Config public _config = Config({
        base: BaseConfig({
            chain: "mainnet",
            rewardToken: CurveProtocol.CRV,
            locker: CurveLocker.LOCKER,
            harvestPolicy: IStrategy.HarvestPolicy.CHECKPOINT,
            minter: CurveProtocol.MINTER,
            boostProvider: CurveProtocol.VE_BOOST,
            gaugeController: CurveProtocol.GAUGE_CONTROLLER,
            oldStrategy: CurveLocker.STRATEGY
        }),
        convex: ConvexConfig({
            isOnlyBoost: true,
            cvx: CurveProtocol.CONVEX_TOKEN,
            convexBoostHolder: CurveProtocol.CONVEX_PROXY,
            booster: CurveProtocol.CONVEX_BOOSTER
        })
    });

    constructor() BaseCurveDeploy(_config) {
        admin = Core.DEPLOYER;
        feeReceiver = Core.FEE_RECEIVER;
    }

    function _deployGateway() internal pure override returns (Safe) {
        return Safe(payable(CurveStrategyEthereum.GATEWAY));
    }
}
