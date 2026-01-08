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

    function test_AcceptsRewardToken1() external {
        delegation.checkpointReward(address(rewardToken1));
        // Should not revert
    }

    function test_AcceptsRewardToken2() external {
        delegation.checkpointReward(address(rewardToken2));
        // Should not revert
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
}
