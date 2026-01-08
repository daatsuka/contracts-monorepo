// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {VeBoostDelegation} from "src/common/VeBoostDelegation.sol";
import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__checkpointReward is VeBoostDelegationTest {
    event CheckpointReward(uint256 _timestamp, address _rewardToken, uint256 _amount);

    function test_RevertsForUnsupportedToken() external {
        address randomToken = makeAddr("randomToken");

        vm.expectRevert(VeBoostDelegation.TOKEN_NOT_SUPPORTED.selector);
        delegation.checkpointReward(randomToken);
    }

    function test_AcceptsRewardToken1_UpdatesState() external {
        _fundRewards(100 ether, 0);
        vm.warp(startTimestamp + 2 * DAY);

        delegation.checkpointReward(address(rewardToken1));

        (, uint128 timestamp) = delegation.getLastReward(address(rewardToken1));
        assertEq(timestamp, block.timestamp);

        (uint128 balance,) = delegation.getLastReward(address(rewardToken1));
        assertEq(balance, 100 ether);
    }

    function test_AcceptsRewardToken2_UpdatesState() external {
        _fundRewards(0, 50 ether);
        vm.warp(startTimestamp + 2 * DAY);

        delegation.checkpointReward(address(rewardToken2));

        (, uint128 timestamp) = delegation.getLastReward(address(rewardToken2));
        assertEq(timestamp, block.timestamp);

        (uint128 balance,) = delegation.getLastReward(address(rewardToken2));
        assertEq(balance, 50 ether);
    }

    function test_RevertsIfBeforeStartTimestamp() external {
        // Deploy with future start timestamp
        uint256 futureStart = block.timestamp + 10 * WEEK;

        VeBoostDelegationHarness futureDelegation = new VeBoostDelegationHarness(
            lockerProxy,
            address(veBoost),
            address(rewardToken1),
            address(rewardToken2),
            "Future Delegation",
            "FUTURE",
            futureStart
        );

        // Fund it with rewards
        deal(address(rewardToken1), address(futureDelegation), 100 ether);

        // Should revert because block.timestamp < lastRewards.timestamp
        vm.expectRevert(VeBoostDelegation.NOT_STARTED_YET.selector);
        futureDelegation.checkpointReward(address(rewardToken1));
    }

    function test_UpdatesLastRewardTimestamp() external {
        vm.warp(startTimestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        (, uint128 timestamp) = delegation.getLastReward(address(rewardToken1));
        assertEq(timestamp, block.timestamp);
    }

    function test_TracksNewRewardBalance() external {
        uint256 rewardAmount = 100 ether;
        _fundRewards(rewardAmount, 0);

        vm.warp(startTimestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        (uint128 balance,) = delegation.getLastReward(address(rewardToken1));
        assertEq(balance, rewardAmount);
    }

    function test_DistributesRewardsToCurrentWeek() external {
        uint256 rewardAmount = 100 ether;
        _fundRewards(rewardAmount, 0);

        vm.warp(startTimestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;
        uint256 weeklyReward = delegation.getWeeklyReward(address(rewardToken1), currentWeek);

        assertTrue(weeklyReward > 0);
    }

    function test_EmitsCheckpointRewardEvent() external {
        uint256 rewardAmount = 100 ether;
        _fundRewards(rewardAmount, 0);

        vm.warp(startTimestamp + 2 * DAY);

        vm.expectEmit(true, true, true, true);
        emit CheckpointReward(block.timestamp, address(rewardToken1), rewardAmount);
        delegation.checkpointReward(address(rewardToken1));
    }

    function test_DistributesRewardsAcrossMultipleWeeks() external {
        // First checkpoint
        vm.warp(startTimestamp + DAY);
        _fundRewards(50 ether, 0);
        delegation.checkpointReward(address(rewardToken1));

        // Second checkpoint in next week
        _warpToNextWeek();
        vm.warp(block.timestamp + DAY);
        _fundRewards(50 ether, 0);
        delegation.checkpointReward(address(rewardToken1));

        // Both weeks should have rewards
        uint256 week1 = startTimestamp;

        assertTrue(delegation.getWeeklyReward(address(rewardToken1), week1) > 0);
    }

    /// @notice Verifies checkpoint respects delay without force flag
    function test_CheckpointRewardRespectsDelay() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        // Get initial timestamp
        (, uint128 initialTimestamp) = delegation.getLastReward(address(rewardToken1));

        // Try to checkpoint without force - should not update if within delay
        vm.warp(block.timestamp + 12 hours); // Less than 1 day delay
        delegation.exposed_checkpointReward(address(rewardToken1), false);

        (, uint128 timestampAfterNoForce) = delegation.getLastReward(address(rewardToken1));
        assertEq(timestampAfterNoForce, initialTimestamp, "Should not update within delay without force");

        // Force checkpoint should update regardless
        delegation.exposed_checkpointReward(address(rewardToken1), true);

        (, uint128 timestampAfterForce) = delegation.getLastReward(address(rewardToken1));
        assertTrue(timestampAfterForce > initialTimestamp, "Force should update timestamp");
    }

    /// @notice Verifies rewards are added (not subtracted) to weekly totals
    function test_WeeklyRewardsAccumulatePositively() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));

        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;

        // Initial weekly rewards should be 0
        uint256 rewardsBefore = delegation.getWeeklyReward(address(rewardToken1), currentWeek);
        assertEq(rewardsBefore, 0, "Initial weekly rewards should be 0");

        // Fund and checkpoint
        _fundRewards(100 ether, 0);
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // Weekly rewards should increase (not decrease)
        uint256 rewardsAfter = delegation.getWeeklyReward(address(rewardToken1), currentWeek);
        assertTrue(rewardsAfter > rewardsBefore, "Weekly rewards should increase after funding");
        assertTrue(rewardsAfter > 0, "Weekly rewards should be positive");
    }

    /// @notice Test rewards distributed across multiple weeks accumulate correctly
    function test_MultiWeekRewardsAccumulateCorrectly() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(12));

        uint256 week1 = (block.timestamp / WEEK) * WEEK;

        // Fund in week 1
        _fundRewards(50 ether, 0);
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        uint256 week1Rewards = delegation.getWeeklyReward(address(rewardToken1), week1);

        // Move to week 2
        _warpToNextWeek();
        uint256 week2 = (block.timestamp / WEEK) * WEEK;

        // Fund in week 2
        _fundRewards(75 ether, 0);
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        uint256 week2Rewards = delegation.getWeeklyReward(address(rewardToken1), week2);

        // Both weeks should have positive rewards
        assertTrue(week1Rewards > 0, "Week 1 should have rewards");
        assertTrue(week2Rewards > 0, "Week 2 should have rewards");
    }

    /// @notice Verifies reward amount is proportional to time (multiplication not division)
    function test_RewardDistributionUsesMultiplication() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));

        // Fund a known amount
        uint256 fundAmount = 100 ether;
        _fundRewards(fundAmount, 0);

        // Checkpoint at end of week to get full week's worth
        vm.warp(_nextWeek() - 1);
        delegation.checkpointReward(address(rewardToken1));

        uint256 currentWeek = (startTimestamp / WEEK) * WEEK;
        uint256 weeklyReward = delegation.getWeeklyReward(address(rewardToken1), currentWeek);

        // Reward should be close to funded amount (most of it assigned to this week)
        // If division was used instead of multiplication, result would be tiny
        assertTrue(weeklyReward > fundAmount / 2, "Weekly reward should be substantial portion of funded amount");
    }

    /// @notice Verifies REWARD_CHECKPOINT_DELAY constant behavior (1 day)
    function test_RewardCheckpointDelayIs1Day() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        (, uint128 initialTimestamp) = delegation.getLastReward(address(rewardToken1));

        // Warp just under 1 day - should not checkpoint
        vm.warp(block.timestamp + 23 hours);
        delegation.exposed_checkpointReward(address(rewardToken1), false);

        (, uint128 timestamp1) = delegation.getLastReward(address(rewardToken1));
        assertEq(timestamp1, initialTimestamp, "Should not checkpoint before 1 day delay");

        // Warp past 1 day - should checkpoint
        vm.warp(block.timestamp + 2 hours);
        delegation.exposed_checkpointReward(address(rewardToken1), false);

        (, uint128 timestamp2) = delegation.getLastReward(address(rewardToken1));
        assertTrue(timestamp2 > initialTimestamp, "Should checkpoint after 1 day delay");
    }
}
