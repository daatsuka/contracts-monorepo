// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "test/integration/balancer/BalancerIntegration.sol";
import {BalancerLocker, BalancerProtocol} from "@address-book/src/BalancerEthereum.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";
import {IMinter} from "@interfaces/curve/IMinter.sol";
import {IGaugeController} from "@interfaces/curve/IGaugeController.sol";
import {ERC20Mock} from "test/mocks/ERC20Mock.sol";
import {SafeLibrary} from "test/utils/SafeLibrary.sol";
import {IAuraBooster} from "@interfaces/aura/IAuraBooster.sol";
import {IAuraBaseRewardPool} from "@interfaces/aura/IAuraBaseRewardPool.sol";
import {AuraSidecar} from "src/integrations/balancer/AuraSidecar.sol";
import {AuraSidecarFactory} from "src/integrations/balancer/AuraSidecarFactory.sol";

contract BalancerMainnetIntegrationTest is BalancerIntegration {
    using Math for uint256;

    // Override MAX_REWARDS to be smaller to avoid BAL token max supply issues
    function MAX_REWARDS() public pure override returns (uint256) {
        return 1_000e18; // 1,000 BAL max per reward simulation
    }

    // Override MAX_ACCOUNT_POSITIONS to match gauge count
    // This ensures each gauge gets at most 1 position, avoiding cumulative BPT issues
    function MAX_ACCOUNT_POSITIONS() public view override returns (uint256) {
        return gauges.length; // 3 gauges = 3 positions max
    }

    // Balancer gauge addresses for testing
    // These are active gauges with liquidity
    address[] public balancerTestGauges;

    // Mapping to store extra reward tokens for each gauge
    mapping(address => address[]) public gaugeExtraTokens;

    function getConfig() internal pure returns (Config memory) {
        return Config({
            base: BaseConfig({
                chain: "mainnet",
                protocolId: bytes4(keccak256("BALANCER")),
                blockNumber: 23_933_980,
                locker: BalancerLocker.LOCKER,
                rewardToken: BalancerProtocol.BAL,
                harvestPolicy: IStrategy.HarvestPolicy.CHECKPOINT,
                minter: BalancerProtocol.MINTER,
                boostProvider: BalancerProtocol.VE_BOOST,
                oldStrategy: BalancerLocker.STRATEGY,
                gaugeController: BalancerProtocol.GAUGE_CONTROLLER,
                veCrv: address(0) // Not applicable for Balancer - v2.0 formula will fall back
            }),
            aura: AuraConfig({
                enabled: true,
                aura: AuraProtocol.AURA,
                auraBoostHolder: AuraProtocol.BOOSTER,
                booster: AuraProtocol.BOOSTER
            })
        });
    }

    constructor() BalancerIntegration(getConfig()) {
        vm.label(BalancerProtocol.BAL, "BAL");
        vm.label(BalancerLocker.LOCKER, "Locker");
        vm.label(BalancerProtocol.MINTER, "Minter");
        vm.label(BalancerProtocol.GAUGE_CONTROLLER, "Gauge Controller");
        vm.label(BalancerLocker.STRATEGY, "Old Strategy");
        vm.label(AuraProtocol.AURA, "AURA");
        vm.label(AuraProtocol.BOOSTER, "Aura Booster");
    }

    function poolIds() public pure returns (uint256[] memory) {
        uint256[] memory _poolIds = new uint256[](3);
        _poolIds[0] = 246; // B-80BAL-20WETH - 0x9fdD52eFEb601E4Bc78b89C6490505B8aC637E9f
        _poolIds[1] = 254; // rETH-WETH - 0x1CCE9d493224A19FcB5f7fBade8478630141CB54
        _poolIds[2] = 260; // wstETH-WETH - 0x70A1c01902DAb7a45dcA1098Ca76A8314dd8aDbA
        return _poolIds;
    }

    function getGauges() internal override returns (address[] memory) {
        IAuraBooster booster = IAuraBooster(AuraProtocol.BOOSTER);
        uint256[] memory _poolIds = poolIds();
        address[] memory _gauges = new address[](_poolIds.length);

        for (uint256 i = 0; i < _poolIds.length; i++) {
            (,, address gauge,,,) = booster.poolInfo(_poolIds[i]);

            // Mock shutdown in old strategy
            vm.mockCall(
                BalancerLocker.STRATEGY,
                abi.encodeWithSelector(bytes4(keccak256("isShutdown(address)")), gauge),
                abi.encode(true)
            );

            // Mock reward distributor as zero
            vm.mockCall(
                BalancerLocker.STRATEGY,
                abi.encodeWithSelector(bytes4(keccak256("rewardDistributors(address)")), gauge),
                abi.encode(address(0))
            );

            _gauges[i] = gauge;
        }

        return _gauges;
    }

    /// @notice Acquire BPT tokens for an account by transferring from the gauge
    /// @dev BPT tokens don't work with deal() due to Balancer V3 vault proxy storage.
    ///      The gauge holds staked BPT, so we use it as a whale.
    function acquireAsset(RewardVault rewardVault, address account, uint256 amount) internal override {
        address gauge = rewardVault.gauge();
        address asset = rewardVault.asset();
        
        uint256 available = IERC20(asset).balanceOf(gauge);
        uint256 transferAmount = amount > available ? available : amount;
        if (transferAmount == 0) return;
        
        vm.prank(gauge);
        IERC20(asset).transfer(account, transferAmount);
    }

    /// @notice Override position generation to use amounts that fit within gauge BPT balance
    /// @dev Balancer BPT can't be deal()'d, so we're limited to what the gauge holds.
    function _generateAccountPositionsAndRewards()
        internal
        override
        returns (AccountPosition[] memory, uint256[] memory)
    {
        uint256 length = bound(uint256(keccak256(abi.encode("length"))), 1, MAX_ACCOUNT_POSITIONS());

        uint256[] memory rewards = new uint256[](length);
        AccountPosition[] memory positions = new AccountPosition[](length);

        for (uint256 i = 0; i < length; i++) {
            uint256 gaugeIndex = i % gauges.length;
            uint256 maxAmount = _getMaxPositionAmount(gaugeIndex, length);
            
            positions[i] = _createPosition(i, gaugeIndex, maxAmount);
            rewards[i] = bound(uint256(keccak256(abi.encode("rewards", i))), 1e18, MAX_REWARDS());
        }

        return (positions, rewards);
    }

    function _getMaxPositionAmount(uint256 gaugeIndex, uint256 totalPositions) internal view returns (uint256) {
        address gauge = gauges[gaugeIndex];
        address bpt = ILiquidityGauge(gauge).lp_token();
        uint256 gaugeBptBalance = IERC20(bpt).balanceOf(gauge);
        
        // Calculate positions for this gauge
        uint256 positionsForGauge = (totalPositions + gauges.length - 1 - gaugeIndex) / gauges.length;
        if (positionsForGauge == 0) positionsForGauge = 1;
        
        // Use 60% of gauge balance, split among positions (leaves 40% for additional deposits + shutdown)
        return (gaugeBptBalance * 60) / (100 * positionsForGauge * 2); // /2 for base+additional
    }

    function _createPosition(uint256 i, uint256 gaugeIndex, uint256 maxAmount) internal returns (AccountPosition memory) {
        uint256 baseAmount = bound(uint256(keccak256(abi.encode("baseAmount", i))), 1e18, maxAmount);
        uint256 additionalAmount = bound(uint256(keccak256(abi.encode("additionalAmount", i))), 1e18, baseAmount);
        uint256 partialWithdrawAmount = bound(uint256(keccak256(abi.encode("partialWithdrawAmount", i))), 1e18, baseAmount);

        return AccountPosition({
            account: makeAddr(string(abi.encodePacked("Account", i))),
            baseAmount: baseAmount,
            additionalAmount: additionalAmount,
            partialWithdrawAmount: partialWithdrawAmount,
            gaugeIndex: gaugeIndex,
            transferReceiver: makeAddr(string(abi.encodePacked("TransferReceiver", i)))
        });
    }

    function deployRewardVaults()
        internal
        override
        returns (RewardVault[] memory vaults, RewardReceiver[] memory receivers)
    {
        // Set up extra rewards for all gauges before vault deployment
        for (uint256 i = 0; i < gauges.length; i++) {
            _setupGaugeExtraRewards(gauges[i]);
        }

        uint256[] memory _poolIds = poolIds();
        vaults = new RewardVault[](_poolIds.length);
        receivers = new RewardReceiver[](_poolIds.length);

        for (uint256 i = 0; i < _poolIds.length; i++) {
            uint256 poolId = _poolIds[i];

            // Deploy vault with sidecar using pool ID
            (address vault, address receiver,) = BalancerFactory(factory).create(poolId);

            vaults[i] = RewardVault(vault);
            receivers[i] = RewardReceiver(receiver);
        }
    }

    function simulateRewards(RewardVault vault, uint256 amount) internal override {
        address gauge = vault.gauge();
        simulateLockerRewards(gauge, amount);

        // Mock sidecar's earned rewards to 0 so we only count our simulated locker rewards
        // The sidecar would otherwise have real earned rewards from the forked state
        if (sidecarFactory != address(0)) {
            address sidecar = AuraSidecarFactory(sidecarFactory).getSidecar(gauge);
            if (sidecar != address(0)) {
                address baseRewardPool = address(AuraSidecar(sidecar).baseRewardPool());
                vm.mockCall(
                    baseRewardPool,
                    abi.encodeWithSelector(IAuraBaseRewardPool.earned.selector, sidecar),
                    abi.encode(uint256(0))
                );
                // Also mock getReward to return true but not transfer any tokens
                vm.mockCall(
                    baseRewardPool,
                    abi.encodeWithSelector(IAuraBaseRewardPool.getReward.selector, sidecar, false),
                    abi.encode(true)
                );
            }
        }
    }

    function simulateLockerRewards(address gauge, uint256 amount) internal {
        // Get current integrate_fraction
        uint256 currentIntegrateFraction;
        try ILiquidityGauge(gauge).integrate_fraction(config.base.locker) returns (uint256 fraction) {
            currentIntegrateFraction = fraction;
        } catch {
            try IMinter(config.base.minter).minted(config.base.locker, gauge) returns (uint256 minted) {
                currentIntegrateFraction = minted;
            } catch {
                currentIntegrateFraction = 0;
            }
        }

        uint256 newIntegrateFraction = currentIntegrateFraction + amount;

        vm.mockCall(
            gauge,
            abi.encodeWithSelector(ILiquidityGauge.integrate_fraction.selector, config.base.locker),
            abi.encode(newIntegrateFraction)
        );
    }

    /// @notice Override harvest for mainnet to handle extra rewards
    function harvest() internal override {
        // First do the normal harvest
        super.harvest();

        // Then manually claim and distribute extra rewards
        for (uint256 i = 0; i < rewardVaults.length; i++) {
            _claimAndDistributeExtraRewards(rewardVaults[i], rewardReceivers[i]);

            // Also claim sidecar extra rewards if sidecar exists
            if (sidecarFactory != address(0)) {
                address gauge = rewardVaults[i].gauge();
                address sidecar = AuraSidecarFactory(sidecarFactory).getSidecar(gauge);
                if (sidecar != address(0)) {
                    AuraSidecar(sidecar).claimExtraRewards();
                }
            }
        }
    }

    function _claimAndDistributeExtraRewards(RewardVault vault, RewardReceiver receiver) internal {
        address gauge = vault.gauge();
        address[] memory extraTokens = vault.getRewardTokens();

        if (extraTokens.length == 0) return;

        // Execute claim_rewards on the gauge via the gateway
        bytes memory signatures = abi.encodePacked(uint256(uint160(admin)), uint8(0), uint256(1));
        bytes memory data = abi.encodeWithSignature("claim_rewards(address)", address(receiver));
        SafeLibrary.execOnLocker(payable(gateway), config.base.locker, gauge, data, signatures);

        // Distribute the rewards from receiver to vault
        try receiver.distributeRewards() {}
        catch {
            for (uint256 i = 0; i < extraTokens.length; i++) {
                try receiver.distributeRewardToken(IERC20(extraTokens[i])) {} catch {}
            }
        }
    }

    function _setupGaugeExtraRewards(address gauge) internal {
        address[] memory extraTokens = new address[](8);
        uint256 tokenCount = 0;

        // Check for existing extra rewards
        for (uint256 i = 0; i < 8; i++) {
            try ILiquidityGauge(gauge).reward_tokens(i) returns (address token) {
                if (token == address(0)) break;
                extraTokens[tokenCount] = token;
                tokenCount++;
            } catch {
                break;
            }
        }

        // If no extra rewards exist, add a mock token for testing
        if (tokenCount == 0) {
            address mockToken = address(new ERC20Mock("Mock Reward", "RWRD", 18));
            extraTokens[0] = mockToken;
            tokenCount = 1;

            vm.mockCall(gauge, abi.encodeWithSelector(ILiquidityGauge.reward_tokens.selector, 0), abi.encode(mockToken));

            vm.mockCall(
                gauge,
                abi.encodeWithSelector(ILiquidityGauge.reward_data.selector, mockToken),
                abi.encode(
                    mockToken,
                    makeAddr("Distributor"),
                    block.timestamp + 1 days,
                    1e18,
                    block.timestamp,
                    0
                )
            );

            vm.mockCall(
                gauge, abi.encodeWithSelector(ILiquidityGauge.reward_tokens.selector, 1), abi.encode(address(0))
            );
        }

        assembly {
            mstore(extraTokens, tokenCount)
        }
        gaugeExtraTokens[gauge] = extraTokens;
    }

    function _simulateExtraRewardForToken(RewardVault, address gauge, address token, uint256 amount) internal override {
        address rewardReceiver = protocolController.rewardReceiver(gauge);

        // Deal tokens to the gauge
        deal(token, gauge, IERC20(token).balanceOf(gauge) + amount);

        // Mock claimable rewards
        vm.mockCall(
            gauge,
            abi.encodeWithSelector(ILiquidityGauge.claimable_reward.selector, rewardReceiver, token),
            abi.encode(amount)
        );

        // Deal tokens directly to the reward receiver instead of minting
        // This avoids issues with tokens like GHO that have special minting restrictions
        deal(token, rewardReceiver, IERC20(token).balanceOf(rewardReceiver) + amount);

        // Handle AURA rewards through sidecar
        if (token == AuraProtocol.AURA && sidecarFactory != address(0)) {
            address sidecar = AuraSidecarFactory(sidecarFactory).getSidecar(gauge);
            if (sidecar != address(0)) {
                address baseRewardPool = address(AuraSidecar(sidecar).baseRewardPool());
                deal(token, baseRewardPool, IERC20(token).balanceOf(baseRewardPool) + amount);
            }
        }
    }
}
