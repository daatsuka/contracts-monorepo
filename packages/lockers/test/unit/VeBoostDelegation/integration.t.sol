// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__integration is VeBoostDelegationTest {
    function test_FullLifecycle_SingleUser() external {
        // 1. User boosts
        uint256 boostAmount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);
        _setupAliceBoost(boostAmount, endtime);

        assertTrue(delegation.balanceOf(alice) > 0);
        assertTrue(delegation.totalSupply() > 0);

        // 2. Rewards are deposited
        uint256 rewardAmount = 100 ether;
        _fundRewards(rewardAmount, 0);

        // 3. Week passes, checkpoint
        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // 4. User claims
        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        assertTrue(rewardToken1.balanceOf(alice) > 0);

        // 5. More time passes, boost decays
        vm.warp(block.timestamp + 4 * WEEK);
        uint256 decayedBalance = delegation.balanceOf(alice);
        assertTrue(decayedBalance < boostAmount);

        // 6. Boost expires
        vm.warp(endtime + 1);
        assertEq(delegation.balanceOf(alice), 0);
    }

    function test_FullLifecycle_MultipleUsers() external {
        // 1. Multiple users boost with different amounts
        veBoost.setDelegableBalance(alice, 1000 ether);
        veBoost.setDelegableBalance(bob, 500 ether);
        uint256 endtime = _weeksFromNow(8);

        vm.prank(alice);
        delegation.boost(1000 ether, endtime, alice);
        vm.prank(bob);
        delegation.boost(500 ether, endtime, bob);

        uint256 totalSupply = delegation.totalSupply();
        uint256 aliceBalance = delegation.balanceOf(alice);
        uint256 bobBalance = delegation.balanceOf(bob);

        assertEq(totalSupply, aliceBalance + bobBalance);

        // 2. Rewards deposited over multiple weeks
        for (uint256 week = 0; week < 4; week++) {
            _fundRewards(25 ether, 0);
            _warpToNextWeek();
            vm.warp(block.timestamp + 2 * DAY);
            delegation.checkpointReward(address(rewardToken1));
        }

        // 3. Both users claim
        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));
        vm.prank(bob);
        delegation.claim(bob, bob, address(rewardToken1));

        uint256 aliceRewards = rewardToken1.balanceOf(alice);
        uint256 bobRewards = rewardToken1.balanceOf(bob);

        // Alice should get ~2x bob's rewards (2:1 boost ratio)
        assertApproxEqRel(aliceRewards, bobRewards * 2, 0.05e18); // 5% tolerance
    }

    function test_FullLifecycle_WithMigration() external {
        // 1. Governance migrates existing delegator
        uint256 migrateAmount = 500 ether;
        uint256 migrateEndtime = _weeksFromNow(6);

        vm.prank(owner);
        delegation.migrateDirectDelegator(alice, migrateAmount, migrateEndtime);

        assertTrue(delegation.balanceOf(alice) > 0);

        // 2. Rewards deposited
        _fundRewards(100 ether, 0);

        // 3. Week passes, checkpoint
        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // 4. Migrated user claims
        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        assertTrue(rewardToken1.balanceOf(alice) > 0);

        // 5. Cannot migrate same user again
        vm.prank(owner);
        vm.expectRevert();
        delegation.migrateDirectDelegator(alice, 100 ether, _weeksFromNow(8));
    }

    function test_FullLifecycle_BoostAndMigrationTogether() external {
        // 1. Migrate alice
        vm.prank(owner);
        delegation.migrateDirectDelegator(alice, 500 ether, _weeksFromNow(8));

        // 2. Bob does regular boost
        veBoost.setDelegableBalance(bob, 500 ether);
        vm.prank(bob);
        delegation.boost(500 ether, _weeksFromNow(8), bob);

        // Both should have similar balance
        assertApproxEqRel(delegation.balanceOf(alice), delegation.balanceOf(bob), 0.01e18);

        // 3. Fund rewards
        _fundRewards(100 ether, 50 ether);

        // 4. Time passes
        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointRewards();

        // 5. Both claim
        vm.prank(alice);
        delegation.claimAll(alice, alice);
        vm.prank(bob);
        delegation.claimAll(bob, bob);

        // Both should get similar rewards
        assertApproxEqRel(rewardToken1.balanceOf(alice), rewardToken1.balanceOf(bob), 0.05e18);
        assertApproxEqRel(rewardToken2.balanceOf(alice), rewardToken2.balanceOf(bob), 0.05e18);
    }

    function test_EdgeCase_ClaimBeforeAnyRewards() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));

        // Claim immediately without any rewards deposited
        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);

        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        assertEq(rewardToken1.balanceOf(alice), 0);
    }

    function test_EdgeCase_BoostExpiresBeforeClaim() external {
        uint256 endtime = _weeksFromNow(4);
        _setupAliceBoost(1000 ether, endtime);

        // Fund rewards in week 1
        _fundRewards(100 ether, 0);
        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // Warp past boost expiry
        vm.warp(endtime + WEEK);
        delegation.checkpointReward(address(rewardToken1));

        // User can still claim past rewards
        vm.prank(alice);
        delegation.claim(alice, alice, address(rewardToken1));

        assertTrue(rewardToken1.balanceOf(alice) > 0);
    }

    function test_EdgeCase_CheckpointLoopLimit255Weeks() external {
        // This tests the 255 week loop limit in _checkpointWrite
        _setupAliceBoost(1000 ether, _weeksFromNow(260));

        // Warp far into the future (beyond 255 weeks)
        vm.warp(block.timestamp + 260 * WEEK);

        // Checkpoint should handle this gracefully (loop caps at 255)
        delegation.checkpoint(alice);

        // Balance should be zero or near zero after such long time
        assertTrue(delegation.balanceOf(alice) < 1e10);
    }

    function test_EdgeCase_RewardCheckpointLoop20Weeks() external {
        // Test the 20 week loop limit in _checkpointReward
        _fundRewards(100 ether, 0);

        // Warp 25 weeks without checkpointing
        vm.warp(startTimestamp + 25 * WEEK);

        // Checkpoint should distribute across up to 20 weeks
        delegation.checkpointReward(address(rewardToken1));

        // Verify it didn't revert and updated timestamp
        (, uint128 timestamp) = delegation.getLastReward(address(rewardToken1));
        assertEq(timestamp, block.timestamp);
    }
}
