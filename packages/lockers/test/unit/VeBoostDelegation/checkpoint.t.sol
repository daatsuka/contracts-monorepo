// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__checkpoint is VeBoostDelegationTest {
    function test_UpdatesUserPointTimestamp() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));

        vm.warp(block.timestamp + 2 * WEEK);
        delegation.checkpoint(alice);

        (, , uint32 ts) = delegation.getBoost(alice);
        assertEq(ts, uint32(block.timestamp));
    }

    function test_UpdatesGlobalPointWhenCalledWithZeroAddress() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));

        vm.warp(block.timestamp + 2 * WEEK);
        delegation.checkpoint(address(0));

        (, , uint32 ts) = delegation.getBoost(address(0));
        assertEq(ts, uint32(block.timestamp));
    }

    function test_RecordsHistoryBoostsAtWeekBoundaries() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));

        uint256 nextWeek = _nextWeek();
        vm.warp(nextWeek);
        delegation.checkpoint(alice);

        uint256 historyBoost = delegation.getHistoryBoost(alice, nextWeek);
        assertTrue(historyBoost > 0);
    }

    function test_AppliesSlopeChangesAtEndtime() external {
        uint256 endtime = _weeksFromNow(4);
        _setupAliceBoost(1000 ether, endtime);

        // Get slope before endtime
        (uint112 biasBefore, uint112 slopeBefore, ) = delegation.getBoost(alice);

        // Checkpoint after endtime
        vm.warp(endtime + 1);
        delegation.checkpoint(alice);
        (uint112 biasAfter, uint112 slopeAfter,) = delegation.getBoost(alice);

        // Slope should be zero after endtime (slope change applied)
        assertEq(slopeAfter, 0);
        // Bias should be reduced to zero or very small
        assertTrue(biasAfter < biasBefore);
    }

    /// @notice Verifies week alignment is correct in checkpoint
    function test_CheckpointWeekAlignmentIsCorrect() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));

        // Warp to mid-week
        vm.warp(startTimestamp + 3 * DAY);

        // Force checkpoint
        delegation.checkpoint(alice);

        // Get the history boost for the current week start
        uint256 currentWeekStart = (block.timestamp / WEEK) * WEEK;
        uint256 historyBoost = delegation.getHistoryBoost(alice, currentWeekStart);

        // Should have recorded history at week boundary
        assertTrue(historyBoost > 0, "History boost should be recorded at week boundary");
    }

    /// @notice Verify historyBoosts is set correctly at week boundaries
    function test_HistoryBoostsSetAtWeekBoundaries() external {
        // Start exactly at week boundary
        uint256 weekStart = (block.timestamp / WEEK) * WEEK;
        vm.warp(weekStart);

        uint256 amount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);

        veBoost.setDelegableBalance(alice, amount);
        vm.prank(alice);
        delegation.boost(amount, endtime, alice);

        // Check history was recorded at this week
        uint256 historyBias = delegation.getHistoryBoost(alice, weekStart);
        assertTrue(historyBias > 0, "History should be recorded at week boundary");

        // Move to next week boundary and checkpoint
        _warpToNextWeek();
        delegation.checkpoint(alice);

        uint256 nextWeekStart = (block.timestamp / WEEK) * WEEK;
        uint256 nextHistoryBias = delegation.getHistoryBoost(alice, nextWeekStart);

        // Next week's history should be less (due to decay)
        assertTrue(nextHistoryBias < historyBias, "History should decay over time");
        assertTrue(nextHistoryBias > 0, "History should still be positive");
    }

    function test_HistoryBoostValueMatchesCalculation() external {
        uint256 amount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);
        uint256 duration = endtime - block.timestamp;

        // Calculate expected values using same formula as contract
        uint256 expectedSlope = amount / duration;
        uint256 expectedBias = expectedSlope * duration;

        _setupAliceBoost(amount, endtime);

        // At week-aligned timestamp, historyBoost should equal bias
        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;
        uint256 recordedBias = delegation.getHistoryBoost(alice, currentWeek);

        assertEq(recordedBias, expectedBias, "historyBoost must equal calculated bias");

        // Global should match
        uint256 globalBias = delegation.getHistoryBoost(address(0), currentWeek);
        assertEq(globalBias, expectedBias, "global historyBoost must equal calculated bias");
    }

    function test_HistoryBoostDecaysExactly() external {
        uint256 amount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);
        uint256 duration = endtime - block.timestamp;
        uint256 slope = amount / duration;
        uint256 initialBias = slope * duration;

        _setupAliceBoost(amount, endtime);

        uint256 week0 = (block.timestamp / WEEK) * WEEK;

        // Warp to next week and checkpoint
        _warpToNextWeek();
        delegation.checkpoint(alice);

        uint256 week1 = (block.timestamp / WEEK) * WEEK;
        uint256 elapsed = week1 - week0;
        uint256 expectedDecay = slope * elapsed;
        uint256 expectedBias = initialBias - expectedDecay;

        uint256 recordedBias = delegation.getHistoryBoost(alice, week1);
        assertEq(recordedBias, expectedBias, "historyBoost must decay by exactly slope * elapsed");
    }
}
