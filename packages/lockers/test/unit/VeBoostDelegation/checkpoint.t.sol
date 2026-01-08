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
}
