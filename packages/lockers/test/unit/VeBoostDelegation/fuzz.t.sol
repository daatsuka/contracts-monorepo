// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__fuzz is VeBoostDelegationTest {

    /// @notice Boost amount within uint112 range should work correctly
    function testFuzz_BoostAmount(uint256 amount) external {
        // Bound to realistic range, well under uint112 max
        amount = bound(amount, 1 ether, 1e15 ether);
        uint256 endtime = _weeksFromNow(8);
        uint256 duration = endtime - block.timestamp;

        veBoost.setDelegableBalance(alice, amount);

        vm.prank(alice);
        delegation.boost(amount, endtime, alice);

        // Verify slope calculation
        uint256 expectedSlope = amount / duration;
        uint256 expectedBias = expectedSlope * duration;

        (uint112 bias, uint112 slope,) = delegation.getBoost(alice);
        assertEq(slope, expectedSlope);
        assertEq(bias, expectedBias);

        // Balance should equal bias at t=0
        assertEq(delegation.balanceOf(alice), expectedBias);
    }

    /// @notice Any valid duration (4+ weeks) should work
    function testFuzz_BoostDuration(uint256 weeks_) external {
        weeks_ = bound(weeks_, 4, 208); // 4 weeks to 4 years
        uint256 endtime = _weeksFromNow(weeks_);
        uint256 amount = 1000 ether;

        veBoost.setDelegableBalance(alice, amount);

        vm.prank(alice);
        delegation.boost(amount, endtime, alice);

        // Verify zero balance at endtime
        vm.warp(endtime);

        // Balance should be zero or near-zero at endtime
        uint256 balanceAtEnd = delegation.balanceOf(alice);
        assertLt(balanceAtEnd, 1e10, "Balance should be ~0 at endtime");
    }

    /// @notice Multiple users' reward ratio must match boost ratio
    function testFuzz_ProportionalRewards(
        uint256 aliceAmount,
        uint256 bobAmount,
        uint256 rewardAmount
    ) external {
        aliceAmount = bound(aliceAmount, 1 ether, 1000 ether);
        bobAmount = bound(bobAmount, 1 ether, 1000 ether);
        rewardAmount = bound(rewardAmount, 1 ether, 100 ether);

        uint256 endtime = _weeksFromNow(8);
        veBoost.setDelegableBalance(alice, aliceAmount);
        veBoost.setDelegableBalance(bob, bobAmount);

        vm.prank(alice);
        delegation.boost(aliceAmount, endtime, alice);
        vm.prank(bob);
        delegation.boost(bobAmount, endtime, bob);

        _fundRewards(rewardAmount, 0);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointReward(address(rewardToken1));

        // Get powers for exact calculation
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

        // Exact calculation
        uint256 expectedAlice = (alicePower * weeklyReward) / totalPower;
        uint256 expectedBob = (bobPower * weeklyReward) / totalPower;

        assertEq(aliceRewards, expectedAlice, "Alice rewards must be exact");
        assertEq(bobRewards, expectedBob, "Bob rewards must be exact");
    }

    /// @notice Decay calculation must be exact for any time elapsed
    function testFuzz_DecayCalculation(uint256 elapsed) external {
        uint256 amount = 1000 ether;
        uint256 endtime = _weeksFromNow(52); // 1 year
        uint256 duration = endtime - block.timestamp;

        // Bound elapsed to before endtime
        elapsed = bound(elapsed, 0, duration - 1);

        _setupAliceBoost(amount, endtime);

        uint256 slope = amount / duration;
        uint256 initialBias = slope * duration;

        vm.warp(block.timestamp + elapsed);

        uint256 expectedBalance = initialBias - (slope * elapsed);
        uint256 actualBalance = delegation.balanceOf(alice);

        assertEq(actualBalance, expectedBalance, "Decay must be exact");
    }

    /// @notice Very small amounts should either work or have documented precision loss
    function testFuzz_SmallAmounts(uint256 amount) external {
        // Test amounts that may cause slope to round to 0
        amount = bound(amount, 1, 1 ether);
        uint256 endtime = _weeksFromNow(52);
        uint256 duration = endtime - block.timestamp;

        veBoost.setDelegableBalance(alice, amount);

        vm.prank(alice);
        delegation.boost(amount, endtime, alice);

        uint256 expectedSlope = amount / duration;
        uint256 expectedBias = expectedSlope * duration;
        (uint112 bias, uint112 slope,) = delegation.getBoost(alice);

        assertEq(slope, expectedSlope, "Slope calculation must match");
        assertEq(bias, expectedBias, "Bias calculation must match");

        // If slope is 0 due to small amounts, bias is also 0 (both truncate)
        // This is documented precision loss - amounts too small for the duration
        if (expectedSlope == 0) {
            assertEq(expectedBias, 0, "When slope rounds to 0, bias also rounds to 0");
            assertEq(delegation.balanceOf(alice), 0, "Balance is 0 when bias is 0");
        }
    }
}
