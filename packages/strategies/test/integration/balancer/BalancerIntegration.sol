// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;


import "test/integration/BaseIntegrationTest.sol";

import {BalancerStrategy} from "src/integrations/balancer/BalancerStrategy.sol";

/// @notice Base contract for Balancer integration tests
abstract contract BalancerIntegration is BaseIntegrationTest {
    struct BaseConfig {
        string chain;
        bytes4 protocolId;
        uint256 blockNumber;
        address locker;
        address rewardToken;
        IStrategy.HarvestPolicy harvestPolicy;
        address minter;
        address boostProvider;
        address oldStrategy;
        address gaugeController;
    }

    struct AuraConfig {
        bool isAuraBoost;
        address aura;
        address auraBoostHolder;
        address booster;
    }

    struct Config {
        BaseConfig base;
        AuraConfig aura;
    }

    Config public config;

    constructor(Config memory _config) {
        config = _config;
    }

    function setUp()
        public
        virtual
        doSetup(
            config.base.chain,
            config.base.blockNumber,
            config.base.rewardToken,
            config.base.locker,
            config.base.protocolId,
            config.base.harvestPolicy
        )
    {
        /// 1. Get the gauges.
        gauges = getGauges();

        /// 2. Deploy the Balancer Strategy contract.
        strategy = address(
            new BalancerStrategy({
                _registry: address(protocolController),
                _locker: config.base.locker,
                _gateway: address(gateway),
                _minter: config.base.minter
            })
        );
    }
}
