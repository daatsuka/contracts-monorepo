// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "test/integration/BaseIntegrationTest.sol";

import {BalancerStrategy} from "src/integrations/balancer/BalancerStrategy.sol";
import {BalancerFactory} from "src/integrations/balancer/BalancerFactory.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";
import {SafeLibrary} from "test/utils/SafeLibrary.sol";

/// @notice Base contract for Balancer integration tests
abstract contract BalancerIntegration is BaseIntegrationTest {
    struct Config {
        string chain;
        bytes4 protocolId;
        uint256 blockNumber;
        address locker;
        address rewardToken;
        IStrategy.HarvestPolicy harvestPolicy;
        address minter;
        address oldStrategy;
        address gaugeController;
    }

    Config public config;

    constructor(Config memory _config) {
        config = _config;
    }

    function setUp()
        public
        virtual
        doSetup(
            config.chain,
            config.blockNumber,
            config.rewardToken,
            config.locker,
            config.protocolId,
            config.harvestPolicy
        )
    {
        /// 1. Get the gauges.
        gauges = getGauges();

        /// 2. Deploy the Balancer Strategy contract.
        strategy = address(
            new BalancerStrategy({
                _registry: address(protocolController),
                _locker: config.locker,
                _gateway: address(gateway),
                _minter: config.minter
            })
        );

        /// 3. Deploy the Balancer Factory.
        BalancerFactory.ConstructorParams memory params = BalancerFactory.ConstructorParams({
            gaugeController: config.gaugeController,
            aura: address(0),
            oldStrategy: config.oldStrategy,
            auraBooster: address(0),
            protocolController: address(protocolController),
            vaultImplementation: address(rewardVaultImplementation),
            rewardReceiverImplementation: address(rewardReceiverImplementation),
            rewardReceiverMigrationModule: address(0),
            rewardRouter: address(0),
            locker: config.locker,
            gateway: address(gateway),
            auraSidecarFactory: address(0),
            registrar: address(registrar)
        });

        factory = address(new BalancerFactory(params));

        /// 4. Clear existing locker balances and allow minting.
        _clearLockerBalances();
        _allowMint();
    }

    function _clearLockerBalances() internal {
        for (uint256 i = 0; i < gauges.length; i++) {
            uint256 balance = ILiquidityGauge(gauges[i]).balanceOf(config.locker);
            if (balance == 0) continue;

            address lpToken = ILiquidityGauge(gauges[i]).lp_token();
            bytes memory signatures = abi.encodePacked(uint256(uint160(admin)), uint8(0), uint256(1));

            // Withdraw from gauge
            bytes memory data = abi.encodeWithSignature("withdraw(uint256)", balance);
            SafeLibrary.execOnLocker(payable(gateway), config.locker, gauges[i], data, signatures);

            // Transfer to burn address
            data = abi.encodeWithSignature("transfer(address,uint256)", burnAddress, balance);
            SafeLibrary.execOnLocker(payable(gateway), config.locker, lpToken, data, signatures);
        }
    }

    function _allowMint() internal {
        bytes memory signatures = abi.encodePacked(uint256(uint160(admin)), uint8(0), uint256(1));
        bytes memory data = abi.encodeWithSignature("toggle_approve_mint(address)", strategy);
        SafeLibrary.execOnLocker(payable(gateway), config.locker, config.minter, data, signatures);
    }
}
