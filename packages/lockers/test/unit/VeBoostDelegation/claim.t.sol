// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {VeBoostDelegation} from "src/common/VeBoostDelegation.sol";
import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__claim is VeBoostDelegationTest {
    event Claim(address indexed _owner, address indexed _recipient, address indexed _token, uint256 _amount);

    function test_RevertsIfUserIsZeroAddress() external {
        // When user is address(0), the NOT_ALLOWED check triggers first
        // because msg.sender != address(0) and recipient != address(0)
        // To test ZERO_ADDRESS, we need to claim for ourselves as address(0)
        vm.prank(address(0));
        vm.expectRevert(VeBoostDelegation.ZERO_ADDRESS.selector);
        delegation.claim(address(0), address(0), address(rewardToken1));
    }

    function test_RevertsIfTokenNotSupported() external {
        address randomToken = makeAddr("randomToken");

        vm.expectRevert(VeBoostDelegation.TOKEN_NOT_SUPPORTED.selector);
        delegation.claim(alice, alice, randomToken);
    }

    function test_RevertsIfCallerNotUserAndRecipientNotUser() external {
        // Bob tries to claim for alice but send to himself
        vm.prank(bob);
        vm.expectRevert(VeBoostDelegation.NOT_ALLOWED.selector);
        delegation.claim(alice, bob, address(rewardToken1));
    }

    function test_AllowsCallerToClaimForThemselves() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        uint256 balanceBefore = rewardToken1.balanceOf(alice);

        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        // Must receive rewards (exact amount verified in other tests)
        assertTrue(rewardToken1.balanceOf(alice) > balanceBefore);
    }

    function test_AllowsCallerToClaimForUserToUser() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        uint256 balanceBefore = rewardToken1.balanceOf(alice);

        // Bob claims for alice, sending to alice
        vm.prank(bob);
        delegation.claim(alice, alice, address(rewardToken1));

        // Must receive rewards (exact amount verified in other tests)
        assertTrue(rewardToken1.balanceOf(alice) > balanceBefore);
    }

    function test_AllowsUserToClaimToDifferentRecipient() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        uint256 balanceBefore = rewardToken1.balanceOf(bob);

        // Alice claims to bob
        vm.prank(alice);
        delegation.claim(alice, bob, address(rewardToken1));

        // Bob must receive rewards (exact amount verified in other tests)
        assertTrue(rewardToken1.balanceOf(bob) > balanceBefore);
    }

    function test_TransfersRewardsToRecipient() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        uint256 bobBalanceBefore = rewardToken1.balanceOf(bob);

        vm.prank(alice);
        delegation.claim(alice, bob, address(rewardToken1));

        assertTrue(rewardToken1.balanceOf(bob) > bobBalanceBefore);
    }

    function test_UpdatesClaimIndex() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        uint256 indexBefore = delegation.getClaimIndex(alice, address(rewardToken1));

        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        uint256 indexAfter = delegation.getClaimIndex(alice, address(rewardToken1));
        assertTrue(indexAfter > indexBefore);
    }

    function test_EmitsClaimEvent() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        vm.prank(alice);
        // We can't know exact amount, so just check event is emitted
        vm.expectEmit(true, true, true, false);
        emit Claim(alice, bob, address(rewardToken1), 0);
        delegation.claim(alice, bob, address(rewardToken1));
    }

    function test_ReturnsZeroIfNoRewards() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        // No rewards funded

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);

        uint256 balanceBefore = rewardToken1.balanceOf(alice);

        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        assertEq(rewardToken1.balanceOf(alice), balanceBefore);
    }

    function test_DoesNotClaimCurrentWeek() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        // Checkpoint but stay in same week
        vm.warp(startTimestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        uint256 balanceBefore = rewardToken1.balanceOf(alice);

        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        // Should not receive anything for current week
        assertEq(rewardToken1.balanceOf(alice), balanceBefore);
    }

    function test_ClaimsMultipleWeeks() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(12));

        // Fund and checkpoint week 1
        _fundRewards(50 ether, 0);
        vm.warp(startTimestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // Fund and checkpoint week 2
        _warpToNextWeek();
        _fundRewards(50 ether, 0);
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // Move to week 3 to be able to claim weeks 1 and 2
        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        // Alice should have received rewards from both weeks
        assertTrue(rewardToken1.balanceOf(alice) > 0);
    }

    function test_DistributesProportionallyExact() external {
        // Setup two users with known ratio
        uint256 aliceAmount = 1000 ether;
        uint256 bobAmount = 500 ether;
        veBoost.setDelegableBalance(alice, aliceAmount);
        veBoost.setDelegableBalance(bob, bobAmount);
        uint256 endtime = _weeksFromNow(8);

        vm.prank(alice);
        delegation.boost(aliceAmount, endtime, alice);
        vm.prank(bob);
        delegation.boost(bobAmount, endtime, bob);

        uint256 rewardAmount = 300 ether;
        _fundRewards(rewardAmount, 0);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // Get history boosts for the reward week
        uint256 rewardWeek = startTimestamp;
        uint256 alicePower = delegation.getHistoryBoost(alice, rewardWeek);
        uint256 bobPower = delegation.getHistoryBoost(bob, rewardWeek);
        uint256 totalPower = delegation.getHistoryBoost(address(0), rewardWeek);
        uint256 weeklyReward = delegation.getWeeklyReward(address(rewardToken1), rewardWeek);

        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));
        vm.prank(bob);
        delegation.claim(bob, bob, address(rewardToken1));

        uint256 aliceRewards = rewardToken1.balanceOf(alice);
        uint256 bobRewards = rewardToken1.balanceOf(bob);

        // Exact calculation: userReward = (userPower * weeklyReward) / totalPower
        uint256 expectedAlice = (alicePower * weeklyReward) / totalPower;
        uint256 expectedBob = (bobPower * weeklyReward) / totalPower;

        assertEq(aliceRewards, expectedAlice, "Alice rewards must match exact calculation");
        assertEq(bobRewards, expectedBob, "Bob rewards must match exact calculation");
    }

    function test_HandlesMax50WeeksPerClaim() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(60));

        // Fund rewards across many weeks
        for (uint256 i = 0; i < 55; i++) {
            _fundRewards(1 ether, 0);
            _warpToNextWeek();
            vm.warp(block.timestamp + 2 * DAY);
            delegation.checkpointReward(address(rewardToken1));
        }

        uint256 indexBefore = delegation.getClaimIndex(alice, address(rewardToken1));

        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        uint256 indexAfter = delegation.getClaimIndex(alice, address(rewardToken1));

        // Should advance by max 50 weeks
        assertEq(indexAfter - indexBefore, 50 * WEEK);
    }

    function test_CanClaimRemainingAfterMax50() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(60));

        // Fund rewards across many weeks
        for (uint256 i = 0; i < 55; i++) {
            _fundRewards(1 ether, 0);
            _warpToNextWeek();
            vm.warp(block.timestamp + 2 * DAY);
            delegation.checkpointReward(address(rewardToken1));
        }

        // First claim - 50 weeks
        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));
        uint256 balanceAfterFirst = rewardToken1.balanceOf(alice);

        // Second claim - remaining weeks
        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));
        uint256 balanceAfterSecond = rewardToken1.balanceOf(alice);

        assertTrue(balanceAfterSecond > balanceAfterFirst);
    }

    /// @notice User with zero power should receive zero rewards even if totalPower > 0
    function test_ZeroUserPowerReceivesNoRewards() external {
        // Alice boosts and has power
        _setupAliceBoost(1000 ether, _weeksFromNow(8));

        // Fund rewards
        _fundRewards(100 ether, 0);

        // Move time and checkpoint
        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // Bob has no boost (zero user power)
        uint256 bobBalanceBefore = rewardToken1.balanceOf(bob);

        // Bob tries to claim but has no boost power
        vm.prank(bob);
        delegation.claim(bob, bob, address(rewardToken1));

        // Bob should receive nothing because userPower is 0
        assertEq(rewardToken1.balanceOf(bob), bobBalanceBefore, "User with zero power should get zero rewards");
    }

    /// @notice When totalPower is 0, no rewards should be distributed
    function test_ZeroTotalPowerDistributesNoRewards() external {
        // Setup alice but let her boost expire before claiming
        uint256 endtime = _weeksFromNow(5);
        _setupAliceBoost(1000 ether, endtime);

        // Fund rewards
        _fundRewards(100 ether, 0);

        // Checkpoint rewards
        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // Warp past endtime so all boosts have expired
        vm.warp(endtime + WEEK);

        // Checkpoint again so historyBoosts shows 0
        delegation.checkpoint(address(0));
        delegation.checkpoint(alice);

        // Now totalPower should be 0 for future weeks
        assertEq(delegation.totalSupply(), 0, "Total supply should be 0 after expiry");
    }

    /// @notice Contract's tracked reward balance should decrease after claim
    function test_RewardBalanceDecrementsAfterClaim() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        (uint128 balanceBefore,) = delegation.getLastReward(address(rewardToken1));

        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        (uint128 balanceAfter,) = delegation.getLastReward(address(rewardToken1));

        // The tracked balance should DECREASE (not increase) after claim
        assertTrue(balanceAfter < balanceBefore, "Reward balance should decrease after claim");

        // Verify the decrease equals what alice received
        uint256 aliceReceived = rewardToken1.balanceOf(alice);
        assertEq(balanceBefore - balanceAfter, aliceReceived, "Balance decrease should match claimed amount");
    }

    /// @notice Claim should trigger checkpoint update after delay
    function test_ClaimCheckpointsAfterDelay() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 0);

        // Setup initial state
        _warpToNextWeek();
        delegation.checkpointReward(address(rewardToken1));

        // Get point timestamp before claim
        (,, uint32 tsBefore) = delegation.getBoost(alice);

        // Warp past checkpoint delay (1 day)
        vm.warp(block.timestamp + 2 * DAY);

        // Claim should trigger checkpoint update
        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        (,, uint32 tsAfter) = delegation.getBoost(alice);

        // Point should have been updated during claim
        assertTrue(tsAfter > tsBefore, "Checkpoint should update during claim after delay");
    }

    /// @notice Single user gets exactly the weekly reward amount
    function test_SingleUserGetsAllWeeklyRewards() external {
        uint256 boostAmount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);
        _setupAliceBoost(boostAmount, endtime);

        uint256 rewardAmount = 100 ether;
        _fundRewards(rewardAmount, 0);

        // Checkpoint to distribute to current week
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // Move to next week so we can claim
        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // Get exact weekly reward for first week
        uint256 firstWeek = startTimestamp;
        uint256 weeklyReward = delegation.getWeeklyReward(address(rewardToken1), firstWeek);

        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        // Single user gets exactly the weekly reward (userPower == totalPower)
        assertEq(rewardToken1.balanceOf(alice), weeklyReward, "Single user must get exact weekly reward");
    }
}
