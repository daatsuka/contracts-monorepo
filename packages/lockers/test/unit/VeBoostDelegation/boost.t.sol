// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {VeBoostDelegation} from "src/common/VeBoostDelegation.sol";
import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__boost is VeBoostDelegationTest {
    event Boost(address indexed _owner, address indexed _recipient, uint256 _amount, uint256 _endtime);

    function test_RevertsIfRecipientIsZeroAddress() external {
        veBoost.setDelegableBalance(alice, 1000 ether);
        uint256 endtime = _weeksFromNow(5);

        vm.prank(alice);
        vm.expectRevert(VeBoostDelegation.ZERO_ADDRESS.selector);
        delegation.boost(100 ether, endtime, address(0));
    }

    function test_RevertsIfAmountIsZero() external {
        uint256 endtime = _weeksFromNow(5);

        vm.prank(alice);
        vm.expectRevert(VeBoostDelegation.TOO_LOW.selector);
        delegation.boost(0, endtime, alice);
    }

    function test_RevertsIfAmountIsZeroAfterMaxResolution() external {
        veBoost.setDelegableBalance(alice, 0);
        uint256 endtime = _weeksFromNow(5);

        vm.prank(alice);
        vm.expectRevert(VeBoostDelegation.TOO_LOW.selector);
        delegation.boost(type(uint256).max, endtime, alice);
    }

    function test_RevertsIfEndtimeNotWeekAligned() external {
        veBoost.setDelegableBalance(alice, 1000 ether);
        uint256 endtime = _weeksFromNow(5) + 1; // Off by 1 second

        vm.prank(alice);
        vm.expectRevert(VeBoostDelegation.NOT_WEEK_ALIGNED.selector);
        delegation.boost(100 ether, endtime, alice);
    }

    function test_RevertsIfEndtimeTooSoon() external {
        veBoost.setDelegableBalance(alice, 1000 ether);
        uint256 endtime = _weeksFromNow(3); // Less than 4 weeks (default minBoostDuration)

        vm.prank(alice);
        vm.expectRevert(VeBoostDelegation.TOO_LOW.selector);
        delegation.boost(100 ether, endtime, alice);
    }

    function test_AcceptsEndtimeExactlyAtMinDuration() external {
        veBoost.setDelegableBalance(alice, 1000 ether);
        uint256 endtime = _weeksFromNow(4); // Exactly 4 weeks

        vm.prank(alice);
        delegation.boost(100 ether, endtime, alice);

        // Should not revert
        assertTrue(delegation.balanceOf(alice) > 0);
    }

    function test_ResolvesMaxAmountToDelegableBalance() external {
        uint256 delegableAmount = 500 ether;
        veBoost.setDelegableBalance(alice, delegableAmount);
        uint256 endtime = _weeksFromNow(5);

        vm.prank(alice);
        delegation.boost(type(uint256).max, endtime, alice);

        // Verify VeBoost.boost was called with resolved amount
        (address to, uint256 amount, uint256 end, address from) = veBoost.boostCalls(0);
        assertEq(amount, delegableAmount);
        assertEq(to, lockerProxy);
        assertEq(from, alice);
        assertEq(end, endtime);
    }

    function test_CallsVeBoostWithCorrectParameters() external {
        uint256 amount = 200 ether;
        veBoost.setDelegableBalance(alice, amount);
        uint256 endtime = _weeksFromNow(5);

        vm.prank(alice);
        delegation.boost(amount, endtime, bob);

        assertEq(veBoost.getBoostCallsCount(), 1);
        (address to, uint256 amt, uint256 end, address from) = veBoost.boostCalls(0);
        assertEq(to, lockerProxy);
        assertEq(amt, amount);
        assertEq(end, endtime);
        assertEq(from, alice);
    }

    function test_UpdatesUserBoostPoint() external {
        uint256 amount = 1000 ether;
        veBoost.setDelegableBalance(alice, amount);
        uint256 endtime = _weeksFromNow(8);

        vm.prank(alice);
        delegation.boost(amount, endtime, alice);

        (uint112 bias, uint112 slope, uint32 ts) = delegation.getBoost(alice);
        assertTrue(bias > 0);
        assertTrue(slope > 0);
        assertEq(ts, uint32(block.timestamp));
    }

    function test_UpdatesGlobalBoostPoint() external {
        uint256 amount = 1000 ether;
        veBoost.setDelegableBalance(alice, amount);
        uint256 endtime = _weeksFromNow(8);

        vm.prank(alice);
        delegation.boost(amount, endtime, alice);

        (uint112 bias, uint112 slope, uint32 ts) = delegation.getBoost(address(0));
        assertTrue(bias > 0);
        assertTrue(slope > 0);
    }

    function test_RecordsSlopeChangeAtEndtime() external {
        uint256 amount = 1000 ether;
        veBoost.setDelegableBalance(alice, amount);
        uint256 endtime = _weeksFromNow(8);

        vm.prank(alice);
        delegation.boost(amount, endtime, alice);

        uint256 userSlopeChange = delegation.getSlopeChange(alice, endtime);
        uint256 globalSlopeChange = delegation.getSlopeChange(address(0), endtime);

        assertTrue(userSlopeChange > 0);
        assertTrue(globalSlopeChange > 0);
        assertEq(userSlopeChange, globalSlopeChange);
    }

    function test_InitializesClaimIndexForNewRecipient() external {
        uint256 amount = 1000 ether;
        veBoost.setDelegableBalance(alice, amount);
        uint256 endtime = _weeksFromNow(8);

        // Verify no claim index before boost
        assertEq(delegation.getClaimIndex(bob, address(rewardToken1)), 0);

        vm.prank(alice);
        delegation.boost(amount, endtime, bob);

        // Claim index should be initialized to current week
        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;
        assertEq(delegation.getClaimIndex(bob, address(rewardToken1)), currentWeek);
        assertEq(delegation.getClaimIndex(bob, address(rewardToken2)), currentWeek);
    }

    function test_EmitsBoostEvent() external {
        uint256 amount = 1000 ether;
        veBoost.setDelegableBalance(alice, amount);
        uint256 endtime = _weeksFromNow(8);

        vm.prank(alice);
        vm.expectEmit(true, true, true, true);
        emit Boost(alice, bob, amount, endtime);
        delegation.boost(amount, endtime, bob);
    }

    function test_AllowsMultipleBoostsFromSameUser() external {
        veBoost.setDelegableBalance(alice, 2000 ether);
        uint256 endtime = _weeksFromNow(8);

        vm.startPrank(alice);
        delegation.boost(500 ether, endtime, alice);

        uint256 balanceAfterFirst = delegation.balanceOf(alice);

        delegation.boost(500 ether, endtime, alice);
        vm.stopPrank();

        assertTrue(delegation.balanceOf(alice) > balanceAfterFirst);
    }

    function test_AllowsBoostToDifferentRecipient() external {
        veBoost.setDelegableBalance(alice, 1000 ether);
        uint256 endtime = _weeksFromNow(8);

        vm.prank(alice);
        delegation.boost(1000 ether, endtime, bob);

        assertEq(delegation.balanceOf(alice), 0);
        assertTrue(delegation.balanceOf(bob) > 0);
    }

    /// @notice Verifies slope is calculated correctly as amount / duration
    function test_SlopeCalculationIsCorrect() external {
        uint256 amount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);
        uint256 duration = endtime - block.timestamp;
        uint256 expectedSlope = amount / duration;

        _setupAliceBoost(amount, endtime);

        (, uint112 slope,) = delegation.getBoost(alice);
        assertEq(slope, expectedSlope, "Slope should be amount / duration");

        // Also verify the bias is slope * duration
        (uint112 bias,,) = delegation.getBoost(alice);
        assertEq(bias, expectedSlope * duration, "Bias should equal slope * duration");
    }
}
