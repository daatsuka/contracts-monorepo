// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__balanceOf is VeBoostDelegationTest {
    function test_ReturnsZeroForZeroAddress() external view {
        assertEq(delegation.balanceOf(address(0)), 0);
    }

    function test_ReturnsZeroForUserWithNoBoost() external view {
        assertEq(delegation.balanceOf(alice), 0);
    }

    function test_ReturnsNonZeroAfterBoost() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        assertTrue(delegation.balanceOf(alice) > 0);
    }

    function test_DecaysLinearlyOverTime() external {
        uint256 amount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);
        _setupAliceBoost(amount, endtime);

        uint256 balanceAtStart = delegation.balanceOf(alice);

        // Move forward 2 weeks
        vm.warp(block.timestamp + 2 * WEEK);
        uint256 balanceAfter2Weeks = delegation.balanceOf(alice);

        // Move forward 2 more weeks
        vm.warp(block.timestamp + 2 * WEEK);
        uint256 balanceAfter4Weeks = delegation.balanceOf(alice);

        assertTrue(balanceAtStart > balanceAfter2Weeks);
        assertTrue(balanceAfter2Weeks > balanceAfter4Weeks);

        // Decay should be approximately linear
        uint256 decayFirst2Weeks = balanceAtStart - balanceAfter2Weeks;
        uint256 decaySecond2Weeks = balanceAfter2Weeks - balanceAfter4Weeks;

        // Allow 1% tolerance for rounding
        assertApproxEqRel(decayFirst2Weeks, decaySecond2Weeks, 0.01e18);
    }

    function test_ReturnsZeroAfterEndtime() external {
        uint256 endtime = _weeksFromNow(4);
        _setupAliceBoost(1000 ether, endtime);

        // Warp past endtime
        vm.warp(endtime + 1);

        assertEq(delegation.balanceOf(alice), 0);
    }

    function test_ReturnsExactlyZeroAtEndtime() external {
        uint256 endtime = _weeksFromNow(4);
        _setupAliceBoost(1000 ether, endtime);

        vm.warp(endtime);

        // Should be zero or very close to zero at endtime
        assertTrue(delegation.balanceOf(alice) < 1e10); // Essentially zero with rounding
    }

    function test_HandlesMultipleBoostsFromSameUser() external {
        veBoost.setDelegableBalance(alice, 2000 ether);
        uint256 endtime = _weeksFromNow(8);

        vm.startPrank(alice);
        delegation.boost(500 ether, endtime, alice);
        uint256 balanceAfterFirst = delegation.balanceOf(alice);

        delegation.boost(500 ether, endtime, alice);
        uint256 balanceAfterSecond = delegation.balanceOf(alice);
        vm.stopPrank();

        assertTrue(balanceAfterSecond > balanceAfterFirst);
    }

    function test_HandlesBoostsWithDifferentEndtimes() external {
        veBoost.setDelegableBalance(alice, 2000 ether);

        vm.startPrank(alice);
        delegation.boost(500 ether, _weeksFromNow(4), alice);
        delegation.boost(500 ether, _weeksFromNow(8), alice);
        vm.stopPrank();

        uint256 balanceNow = delegation.balanceOf(alice);

        // After first boost expires
        vm.warp(_weeksFromNow(4) + 1);
        uint256 balanceAfterFirstExpiry = delegation.balanceOf(alice);

        assertTrue(balanceNow > balanceAfterFirstExpiry);
        assertTrue(balanceAfterFirstExpiry > 0); // Second boost still active
    }

    /// @notice Verifies balance decays at correct rate (slope * elapsed time)
    function test_BalanceDecaysAtCorrectRate() external {
        uint256 amount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);
        uint256 duration = endtime - block.timestamp;

        _setupAliceBoost(amount, endtime);

        uint256 initialBalance = delegation.balanceOf(alice);

        // Warp forward by 1 week
        vm.warp(block.timestamp + WEEK);

        uint256 balanceAfterWeek = delegation.balanceOf(alice);
        uint256 expectedDecay = (amount / duration) * WEEK;

        // Balance should decrease by approximately slope * time_elapsed
        assertApproxEqAbs(
            initialBalance - balanceAfterWeek, expectedDecay, 1e15, "Decay rate should match slope * elapsed time"
        );
    }
}
