// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {BalancerLocker, BalancerProtocol, BalancerStrategy} from "@address-book/src/BalancerEthereum.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {ERC20} from "solady/src/tokens/ERC20.sol";
import {IVeBoost} from "src/interfaces/IVeBoost.sol";
import {IVeBoostDelegation} from "src/interfaces/IVeBoostDelegation.sol";
import {BalancerAccumulator} from "src/integrations/balancer/Accumulator.sol";
import {BaseAccumulatorTest} from "test/fork/BaseAccumulatorTest.sol";
import {IFeeDistributor} from "@interfaces/balancer/IFeeDistributor.sol";

contract BalancerAccumulatorTest is BaseAccumulatorTest {
    address public constant USDC = External.USDC;
    address public constant BAL = BalancerProtocol.BAL;
    address public constant FEE_DISTRIBUTOR = BalancerProtocol.FEE_DISTRIBUTOR;

    IVeBoost public veBoost = IVeBoost(BalancerProtocol.VE_BOOST);
    IVeBoostDelegation public veBoostDelegation = IVeBoostDelegation(BalancerStrategy.VE_BOOST_DELEGATION);

    constructor()
        BaseAccumulatorTest(
            24_190_376, // blockNumber - has BAL claimable
            "mainnet", // chain
            BalancerLocker.LOCKER, // locker
            BalancerLocker.SDTOKEN, // sdToken
            BalancerProtocol.VEBAL, // veToken
            BalancerLocker.GAUGE, // liquidityGauge
            USDC, // rewardToken (primary)
            BAL // strategyRewardToken (secondary, also delegatable)
        )
    {}

    function _deployAccumulator() internal override returns (address payable _accumulator) {
        _accumulator = payable(
            new BalancerAccumulator(address(liquidityGauge), locker, address(this), BalancerStrategy.GATEWAY)
        );

        // Get governance of the gateway (Safe owner)
        address governance = 0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62; // Balancer gateway owner

        // Enable the new accumulator as a module on the gateway
        vm.prank(governance);
        _enableModule(governance, BalancerStrategy.GATEWAY, address(_accumulator));

        // For parent tests, disable veBoost and veBoostDelegation initially
        BalancerAccumulator(_accumulator).setVeBoost(address(0));
        BalancerAccumulator(_accumulator).setVeBoostDelegation(address(0));
    }

    /// @notice Test claiming from FeeDistributor and notifying to gauge
    /// @dev Uses existing claimable state at fork block 24190376
    function test_claimAll() public override {
        BalancerAccumulator balancerAccumulator = BalancerAccumulator(payable(accumulator));

        // Snapshot BAL balance before claim
        uint256 gaugeBalBefore = ERC20(BAL).balanceOf(address(liquidityGauge));

        // Execute claim and notify using existing claimable state at fork block
        balancerAccumulator.claimAndNotifyAll();

        // Verify tokens were claimed and notified to gauge
        // Note: At this fork block, there may be 0 USDC claimable but BAL should be claimable
        uint256 gaugeBalAfter = ERC20(BAL).balanceOf(address(liquidityGauge));
        assertGt(gaugeBalAfter, gaugeBalBefore, "BAL should be notified to gauge");
    }

    /// @notice Test notifying multiple reward tokens (USDC + BAL) to gauge
    /// @dev Tests the accumulator's multi-token notify flow. The FeeDistributor claim
    ///      mechanics are tested via the inherited test_claimAll() from BaseAccumulatorTest.
    function test_notifyReward_multiToken() public {
        BalancerAccumulator balancerAccumulator = BalancerAccumulator(payable(accumulator));

        // Snapshot balances before notification
        uint256 gaugeUsdcBefore = ERC20(USDC).balanceOf(address(liquidityGauge));
        uint256 gaugeBalBefore = ERC20(BAL).balanceOf(address(liquidityGauge));

        // Deal tokens directly to accumulator (simulates post-claim state)
        uint256 usdcAmount = 100_000e6; // 100k USDC
        uint256 balAmount = 10_000e18; // 10k BAL
        deal(USDC, address(accumulator), usdcAmount);
        deal(BAL, address(accumulator), balAmount);

        // Notify USDC reward (charges fees)
        balancerAccumulator.notifyReward(USDC);

        // Verify USDC was notified to gauge (minus fees)
        uint256 gaugeUsdcAfter = ERC20(USDC).balanceOf(address(liquidityGauge));
        assertGt(gaugeUsdcAfter, gaugeUsdcBefore, "USDC should be notified to gauge");

        // Notify BAL reward
        balancerAccumulator.notifyReward(BAL);

        // Verify BAL was notified to gauge
        uint256 gaugeBalAfter = ERC20(BAL).balanceOf(address(liquidityGauge));
        assertGt(gaugeBalAfter, gaugeBalBefore, "BAL should be notified to gauge");

        // Verify no tokens stuck in accumulator
        assertEq(ERC20(USDC).balanceOf(address(accumulator)), 0, "USDC should not be stuck");
        assertEq(ERC20(BAL).balanceOf(address(accumulator)), 0, "BAL should not be stuck");
    }

    /// @notice Test that BAL token is correctly registered as both reward and delegatable
    function test_balIsRewardAndDelegatableToken() public {
        BalancerAccumulator balancerAccumulator = BalancerAccumulator(payable(accumulator));

        // BAL should be in rewardTokens array (check first two indices)
        // Index 0 = USDC (primary), Index 1 = BAL (set in constructor via _setRewardToken)
        assertEq(balancerAccumulator.rewardTokens(0), USDC, "USDC should be reward token at index 0");
        assertEq(balancerAccumulator.rewardTokens(1), BAL, "BAL should be reward token at index 1");

        // BAL should also be the delegatable token
        assertEq(balancerAccumulator.DELEGATABLE_TOKEN(), BAL, "BAL should be delegatable token");
    }

    /// @notice Test that delegation sharing only applies to feeReceiver.split() portion
    /// @dev FeeDistributor rewards (protocol fees) go 100% to gauge
    ///      feeReceiver rewards (bribes/votemarket) are shared with boost delegators
    function test_shareWithDelegation_onlyFeeReceiverPortion() public {
        BalancerAccumulator balancerAccumulator = BalancerAccumulator(payable(accumulator));

        // Enable delegation
        balancerAccumulator.setVeBoost(address(veBoost));
        balancerAccumulator.setVeBoostDelegation(address(veBoostDelegation));

        // Reset delegation contract balance
        deal(BAL, address(veBoostDelegation), 0);

        // Set 100% multiplier (full delegation share)
        balancerAccumulator.setMultiplier(1e18);

        // Snapshot gauge balance
        uint256 gaugeBalBefore = ERC20(BAL).balanceOf(address(liquidityGauge));

        // Deal BAL directly to accumulator (simulates FeeDistributor claim)
        uint256 feeDistributorBal = 5_000e18;
        deal(BAL, address(accumulator), feeDistributorBal);

        // Notify BAL reward - this should NOT share with delegation since it's from FeeDistributor
        // (no feeReceiver set, so balanceBeforeSplit == balanceAfterSplit)
        balancerAccumulator.notifyReward(BAL);

        // Since we don't have a feeReceiver set, delegation contract should receive 0
        uint256 delegationBalance = ERC20(BAL).balanceOf(address(veBoostDelegation));
        assertEq(delegationBalance, 0, "Delegation should receive 0 when no feeReceiver split");

        // Verify gauge received the BAL from FeeDistributor
        uint256 gaugeBalAfter = ERC20(BAL).balanceOf(address(liquidityGauge));
        assertEq(gaugeBalAfter, gaugeBalBefore + feeDistributorBal, "Gauge should receive all BAL");
    }

    /// @notice Test that direct BAL deposits (not from feeReceiver.split()) don't trigger delegation
    /// @dev This verifies the _notifyReward logic correctly isolates feeReceiver.split() amounts
    function test_shareWithDelegation_directDeposit() public {
        BalancerAccumulator balancerAccumulator = BalancerAccumulator(payable(accumulator));

        // Enable delegation
        balancerAccumulator.setVeBoost(address(veBoost));
        balancerAccumulator.setVeBoostDelegation(address(veBoostDelegation));

        // Reset delegation contract balance
        deal(BAL, address(veBoostDelegation), 0);

        // Set 100% multiplier (full delegation share)
        balancerAccumulator.setMultiplier(1e18);

        // Deal BAL directly to accumulator (simulates FeeDistributor claim or direct deposit)
        uint256 depositAmount = 1_000_000e18;
        deal(BAL, address(accumulator), depositAmount);

        uint256 gaugeBalBefore = ERC20(BAL).balanceOf(address(liquidityGauge));

        // Notify reward - this should NOT share with delegation
        // because balanceBeforeSplit == balanceAfterSplit (no feeReceiver to add more)
        balancerAccumulator.notifyReward(BAL);

        // Delegation contract should receive 0 (no feeReceiver.split() occurred)
        assertEq(
            ERC20(BAL).balanceOf(address(veBoostDelegation)),
            0,
            "Delegation should receive 0 for direct deposits"
        );

        // Gauge should receive all BAL
        assertEq(
            ERC20(BAL).balanceOf(address(liquidityGauge)),
            gaugeBalBefore + depositAmount,
            "Gauge should receive all directly deposited BAL"
        );
    }
}
