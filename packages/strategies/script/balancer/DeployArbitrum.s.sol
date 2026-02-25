// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {DAO} from "@address-book/src/DaoEthereum.sol";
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

    /// @dev Vault creation is done post-deployment via timelock, since the factory
    ///      must first be registered in ProtocolController.
    function _afterSetup() internal override {
        IChildChainGaugeFactory[] memory factories = new IChildChainGaugeFactory[](1);
        factories[0] = IChildChainGaugeFactory(BalancerProtocol.CHILD_GAUGE_FACTORY);

        BalancerFactoryL2(factory).setChildChainGaugeFactories(factories);

        super._afterSetup();
    }
}
