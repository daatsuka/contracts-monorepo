// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {IAuraBooster} from "@interfaces/aura/IAuraBooster.sol";
import {CurveStrategy as CurveStrategyAddrs} from "@address-book/src/CurveArbitrum.sol";
import {BalancerProtocol} from "@address-book/src/BalancerArbitrum.sol";
import {AuraProtocol} from "@address-book/src/AuraArbitrum.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";

import {IChildChainGaugeFactory} from "@interfaces/balancer/IChildChainGaugeFactory.sol";

import "script/balancer/BaseBalancerDeploy.sol";
import {BalancerFactoryL2} from "src/integrations/balancer/L2/BalancerFactoryL2.sol";

contract DeployArbitrum is BaseBalancerDeploy {
    Config public _config = Config({
        base: BaseConfig({
            chain: "arbitrum",
            rewardToken: BalancerProtocol.BAL,
            locker: address(0), // gateway acts as locker on L2
            harvestPolicy: IStrategy.HarvestPolicy.HARVEST,
            minter: BalancerProtocol.CHILD_GAUGE_FACTORY, // ChildChainGaugeFactory acts as minter
            gaugeController: BalancerProtocol.CHILD_GAUGE_FACTORY, // same (for gauge validation)
            oldStrategy: address(0)
        }),
        aura: AuraConfig({
            aura: AuraProtocol.AURA,
            booster: AuraProtocol.BOOSTER_LITE,
            boostProvider: BalancerProtocol.VE_BOOST, // VotingEscrowDelegationProxy (wrapped by BalancerBoostProviderAdapter)
            auraBoostHolder: AuraProtocol.VOTER_PROXY // VoterProxyLite
        }),
        shared: SharedConfig({
            protocolController: CurveStrategyAddrs.PROTOCOL_CONTROLLER,
            rewardVaultImplementation: CurveStrategyAddrs.REWARD_VAULT_IMPLEMENTATION,
            rewardReceiverImplementation: CurveStrategyAddrs.REWARD_RECEIVER_IMPLEMENTATION,
            registrar: address(0) // Will deploy new Registrar for Balancer on L2
        })
    });

    constructor() BaseBalancerDeploy(_config) {
        admin = CommonUniversal.DEPLOYER_1;
        feeReceiver = DAO.L2_SAFE_TREASURY;
    }

    function run() public override {
        super.run();
    }

    function _afterSetup() internal override {
        IChildChainGaugeFactory[] memory factories = new IChildChainGaugeFactory[](1);
        factories[0] = IChildChainGaugeFactory(BalancerProtocol.CHILD_GAUGE_FACTORY);

        BalancerFactoryL2(factory).setChildChainGaugeFactories(factories);

        super._afterSetup();

        address[] memory gauges = getGauges();

        for (uint256 i = 0; i < gauges.length; i++) {
            address gauge = gauges[i];

            uint256 pid = findAuraPoolId(gauge);

            if (pid == type(uint256).max) {
                BalancerFactoryL2(factory).create(gauge);
            } else {
                BalancerFactoryL2(factory).create(pid);
            }
        }
    }

    function getGauges() internal pure returns (address[] memory gauges) {
        // TODO: Populate with actual Balancer Arbitrum gauge addresses
        gauges = new address[](0);
        return gauges;
    }

    function findAuraPoolId(address gauge) internal view returns (uint256) {
        IAuraBooster booster = IAuraBooster(AuraProtocol.BOOSTER_LITE);
        uint256 poolLength = booster.poolLength();

        for (uint256 i = 0; i < poolLength; i++) {
            (,, address gaugeAddress,,, bool shutdown) = booster.poolInfo(i);
            if (gaugeAddress == gauge && !shutdown) {
                return i;
            }
        }

        return type(uint256).max; // Return max uint if not found
    }
}
