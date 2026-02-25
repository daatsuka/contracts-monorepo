// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "test/integration/balancer/BalancerL2Integration.sol";
import {IAuraBooster} from "@interfaces/aura/IAuraBooster.sol";
import {BalancerProtocol} from "@address-book/src/BalancerArbitrum.sol";
import {AuraProtocol} from "@address-book/src/AuraArbitrum.sol";
import {BalancerFactoryL2} from "src/integrations/balancer/L2/BalancerFactoryL2.sol";
import {IChildChainGaugeFactory} from "@interfaces/balancer/IChildChainGaugeFactory.sol";

contract BalancerArbitrumIntegrationTest is BalancerL2Integration {
    Config public _config = Config({
        base: BaseConfig({
            chain: "arbitrum",
            blockNumber: 435_800_000,
            rewardToken: BalancerProtocol.BAL,
            locker: address(0),
            protocolId: bytes4(keccak256("BALANCER")),
            harvestPolicy: IStrategy.HarvestPolicy.HARVEST,
            minter: BalancerProtocol.CHILD_GAUGE_FACTORY,
            boostProvider: BalancerProtocol.VE_BOOST,
            gaugeController: BalancerProtocol.CHILD_GAUGE_FACTORY,
            oldStrategy: address(0)
        }),
        aura: AuraConfig({
            aura: AuraProtocol.AURA,
            auraBoostHolder: AuraProtocol.VOTER_PROXY,
            booster: AuraProtocol.BOOSTER_LITE
        })
    });

    constructor() BalancerL2Integration(_config) {}

    function deployRewardVaults()
        internal
        override
        returns (RewardVault[] memory vaults, RewardReceiver[] memory receivers)
    {
        /// Deploy the vaults.
        vaults = new RewardVault[](gauges.length);
        receivers = new RewardReceiver[](gauges.length);
        address[] memory _gauges = getGauges();

        for (uint256 i = 0; i < _gauges.length; i++) {
            address gauge = _gauges[i];

            _setupGaugeExtraRewards(gauge);

            address vault;
            address receiver;
            uint256 pid = findAuraPoolId(gauge);

            if (pid == type(uint256).max) {
                (vault, receiver) = Factory(factory).createVault(gauge);
            } else {
                (vault, receiver,) = BalancerFactoryL2(factory).create(pid);
            }

            vaults[i] = RewardVault(vault);
            receivers[i] = RewardReceiver(receiver);
        }
    }

    function _afterSetup() internal override {
        super._afterSetup();

        IChildChainGaugeFactory[] memory childChainGaugeFactories = new IChildChainGaugeFactory[](1);
        childChainGaugeFactories[0] = IChildChainGaugeFactory(config.base.gaugeController);

        BalancerFactoryL2(factory).setChildChainGaugeFactories(childChainGaugeFactories);
    }

    function getGauges() internal override returns (address[] memory) {
        // Use a small subset of Balancer Arbitrum gauges for testing
        // These gauges are from Aura BoosterLite active pools, validated via isGaugeFromFactory
        gauges = new address[](3);
        gauges[0] = 0xcf9f895296F5e1D66a7D4dcf1d92e1B435E9f999; // pid 1, totalSupply ~2.36e24
        gauges[1] = 0xeF767E740D83d410794519c2F93Db32e44359a5C; // pid 6, totalSupply ~2.32e21
        gauges[2] = 0x82d2c7B67Eaa5028c89BE86CeA8e1DF5bd2119A1; // pid 9, totalSupply ~1.37e21

        return gauges;
    }

    function getHarvestableRewards(RewardVault vault) internal override returns (uint256) {}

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
