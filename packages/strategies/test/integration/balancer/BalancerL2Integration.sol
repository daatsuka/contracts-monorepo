// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {SafeLibrary} from "test/utils/SafeLibrary.sol";
import {IMinter} from "@interfaces/curve/IMinter.sol";
import {IStrategy} from "@interfaces/stake-dao/IStrategyV2.sol";
import {BalancerFactoryL2} from "src/integrations/balancer/L2/BalancerFactoryL2.sol";
import {ILiquidityGauge, IL2LiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";
import {BalancerStrategyL2} from "src/integrations/balancer/L2/BalancerStrategyL2.sol";
import {AuraSidecarL2} from "src/integrations/balancer/L2/AuraSidecarL2.sol";
import {AuraSidecarFactoryL2} from "src/integrations/balancer/L2/AuraSidecarFactoryL2.sol";
import {OnlyBoostAllocatorL2V2} from "src/integrations/balancer/L2/OnlyBoostAllocatorL2V2.sol";
import {BalancerBoostProviderAdapter} from "src/integrations/balancer/L2/BalancerBoostProviderAdapter.sol";
import {IAuraBooster} from "@interfaces/aura/IAuraBooster.sol";
import {ERC20Mock} from "test/mocks/ERC20Mock.sol";
import {IChildChainGaugeFactory} from "@interfaces/balancer/IChildChainGaugeFactory.sol";

import "test/integration/BaseIntegrationTest.sol";

/// @title BalancerL2Integration - L2 Balancer Integration Test
/// @notice Integration test for Balancer protocol on L2 with Aura.
abstract contract BalancerL2Integration is BaseIntegrationTest {
    /// @notice Base configuration for the test.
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

    /// @notice Aura-specific configuration.
    struct AuraConfig {
        address aura;
        address auraBoostHolder;
        address booster;
    }

    /// @notice Combined configuration for the test.
    struct Config {
        BaseConfig base;
        AuraConfig aura;
    }

    /// @notice The configuration for the test.
    Config public config;

    /// @notice Mapping to store extra reward tokens for each gauge
    mapping(address => address[]) public gaugeExtraTokens;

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
            new BalancerStrategyL2({
                _registry: address(protocolController),
                _accountant: address(accountant),
                _locker: config.base.locker,
                _gateway: address(gateway)
            })
        );

        /// 3. Deploy Aura sidecar infrastructure.
        sidecarImplementation = address(
            new AuraSidecarL2({
                _accountant: address(accountant),
                _protocolController: address(protocolController),
                _aura: config.aura.aura,
                _booster: config.aura.booster
            })
        );

        sidecarFactory = address(
            new AuraSidecarFactoryL2({
                _implementation: address(sidecarImplementation),
                _protocolController: address(protocolController),
                _booster: config.aura.booster
            })
        );

        /// 4. Deploy the BoostProviderAdapter and OnlyBoostAllocatorL2 contract.
        address boostProviderAdapter = address(new BalancerBoostProviderAdapter(config.base.boostProvider));

        allocator = new OnlyBoostAllocatorL2V2({
            _locker: config.base.locker,
            _gateway: address(gateway),
            _protocolController: address(protocolController),
            _sidecarFactory: sidecarFactory,
            _boostProvider: boostProviderAdapter,
            _sidecarBoostHolder: config.aura.auraBoostHolder,
            _accountant: address(accountant)
        });

        /// 5. Deploy the Balancer Factory L2.
        factory = address(
            new BalancerFactoryL2(
                admin,
                address(protocolController),
                address(accountant),
                address(rewardVaultImplementation),
                address(rewardReceiverL2Implementation),
                config.base.locker,
                address(gateway),
                config.aura.aura,
                config.aura.booster,
                sidecarFactory,
                address(registrar)
            )
        );

        _clearLockerBalances();
    }

    /// @notice Mock extra reward tokens on gauges before vault deployment
    function _setupGaugeExtraRewards(address gauge) internal virtual {
        // Deploy mock ERC20 tokens for extra rewards
        address[] memory extraTokens = new address[](2);
        extraTokens[0] = _deployMockERC20("Wrapped Ether", "WETH", 18);
        extraTokens[1] = _deployMockERC20("Arbitrum", "ARB", 18);

        // Store tokens for later use
        gaugeExtraTokens[gauge] = extraTokens;

        // Balancer ChildChainGauge v2 uses authorizer_adaptor for permissioned actions
        address authorizerAdaptor = IL2LiquidityGauge(gauge).authorizer_adaptor();

        // Add rewards through gauge functions
        for (uint256 i = 0; i < extraTokens.length; i++) {
            address token = extraTokens[i];
            address distributor = makeAddr(string.concat("Distributor", vm.toString(i)));

            vm.prank(authorizerAdaptor);
            ILiquidityGauge(gauge).add_reward(token, distributor);

            // Deposit some initial rewards
            uint256 rewardAmount = 1000e18;
            deal(token, distributor, rewardAmount);

            vm.startPrank(distributor);
            IERC20(token).approve(gauge, type(uint256).max);
            ILiquidityGauge(gauge).deposit_reward_token(token, rewardAmount);
            vm.stopPrank();
        }
    }

    /// @notice Deploy a mock ERC20 token for testing
    function _deployMockERC20(string memory name, string memory symbol, uint8 decimals) internal returns (address) {
        ERC20Mock token = new ERC20Mock(name, symbol, decimals);
        return address(token);
    }

    function _clearLockerBalances() internal {
        for (uint256 i = 0; i < gauges.length; i++) {
            address lockerAddr = config.base.locker;
            if (lockerAddr == address(0)) lockerAddr = address(gateway);

            uint256 balance = ILiquidityGauge(gauges[i]).balanceOf(lockerAddr);
            if (balance == 0) continue;

            address lpToken = ILiquidityGauge(gauges[i]).lp_token();
            bytes memory signatures = abi.encodePacked(uint256(uint160(admin)), uint8(0), uint256(1));

            // Withdraw from gauge
            bytes memory data = abi.encodeWithSignature("withdraw(uint256)", balance);
            SafeLibrary.execOnLocker(payable(gateway), lockerAddr, gauges[i], data, signatures);

            // Transfer to burn address
            data = abi.encodeWithSignature("transfer(address,uint256)", burnAddress, balance);
            SafeLibrary.execOnLocker(payable(gateway), lockerAddr, lpToken, data, signatures);
        }
    }

    function simulateRewards(RewardVault vault, uint256 amount) internal override {
        address lockerAddr = config.base.locker;
        if (lockerAddr == address(0)) lockerAddr = address(gateway);

        address gauge = vault.gauge();
        address minter = IL2LiquidityGauge(gauge).bal_pseudo_minter();

        uint256 currentMinterBalance = _balanceOf(address(rewardToken), minter);

        // Make sure the minter has enough balance to mint the new amount
        deal(address(rewardToken), minter, currentMinterBalance + amount);

        // Get the current integrate_fraction
        uint256 currentIntegrateFraction;
        try ILiquidityGauge(gauge).integrate_fraction(lockerAddr) returns (uint256 fraction) {
            currentIntegrateFraction = fraction;
        } catch {
            currentIntegrateFraction = IMinter(minter).minted(lockerAddr, gauge);
        }

        // Add the new amount to existing state (incremental)
        uint256 newIntegrateFraction = currentIntegrateFraction + amount;

        vm.mockCall(
            gauge,
            abi.encodeWithSelector(ILiquidityGauge.integrate_fraction.selector, lockerAddr),
            abi.encode(newIntegrateFraction)
        );
    }
}
