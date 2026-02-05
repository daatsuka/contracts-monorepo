// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {IBoostRegistry, Point} from "src/interfaces/IBoostRegistry.sol";
import {MockVotingPower} from "test/mocks/MockVotingPower.sol";

contract BoostRegistry__Boost is Test {
    BoostRegistry public registry;
    MockVotingPower public votingPower;

    address public governance = makeAddr("governance");
    address public delegator = makeAddr("delegator");
    address public recipient = makeAddr("recipient");
    address public operator = makeAddr("operator");

    uint256 public constant WEEK = 7 days;
    uint256 public constant AMOUNT = 100e18;

    function setUp() public {
        votingPower = new MockVotingPower();
        registry = new BoostRegistry(governance, address(votingPower));

        // Set voting power for delegator
        votingPower.setVotingPower(delegator, 1000e18);

        // Warp to a week-aligned timestamp for predictable tests
        vm.warp((block.timestamp / WEEK) * WEEK);
    }

    function test_RevertGiven_CallerIsNotDelegatorOrOperator() external {
        address stranger = makeAddr("stranger");
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(stranger);
        vm.expectRevert(IBoostRegistry.NOT_OPERATOR.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_RecipientIsZeroAddress() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        vm.expectRevert(IBoostRegistry.ZERO_ADDRESS.selector);
        registry.boost(delegator, AMOUNT, endtime, address(0));
    }

    function test_RevertGiven_AmountIsZero() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        vm.expectRevert(IBoostRegistry.ZERO_AMOUNT.selector);
        registry.boost(delegator, 0, endtime, recipient);
    }

    function test_RevertGiven_EndtimeIsInPast() external {
        // Warp to a time where we can have a past week
        vm.warp(10 * WEEK);
        uint256 endtime = block.timestamp - WEEK;

        vm.prank(delegator);
        vm.expectRevert(IBoostRegistry.INVALID_EXPIRY.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_EndtimeIsCurrentTime() external {
        // At week boundary, endtime must be at least next week (rounded down)
        uint256 endtime = block.timestamp;

        vm.prank(delegator);
        vm.expectRevert(IBoostRegistry.INVALID_EXPIRY.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_DurationExceedsMaxWeeks() external {
        // MAX_DURATION_WEEKS is 52
        uint256 endtime = block.timestamp + 53 * WEEK;

        vm.prank(delegator);
        vm.expectRevert(IBoostRegistry.INVALID_EXPIRY.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_InsufficientDelegableBalance() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 excessAmount = 2000e18; // More than voting power

        vm.prank(delegator);
        vm.expectRevert(IBoostRegistry.INSUFFICIENT_BALANCE.selector);
        registry.boost(delegator, excessAmount, endtime, recipient);
    }

    function test_UpdatesPointsCorrectly() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 expectedSlope = AMOUNT / duration;
        uint256 expectedBias = expectedSlope * duration;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        // Check delegated point
        (uint256 bias, uint256 slope, uint256 ts) = registry.delegated(delegator);
        assertEq(bias, expectedBias, "delegated bias");
        assertEq(slope, expectedSlope, "delegated slope");
        assertEq(ts, block.timestamp, "delegated ts");

        // Check received point
        (bias, slope, ts) = registry.received(recipient);
        assertEq(bias, expectedBias, "received bias");
        assertEq(slope, expectedSlope, "received slope");
        assertEq(ts, block.timestamp, "received ts");

        // Check slope changes
        assertEq(registry.delegatedSlopeChanges(delegator, alignedEndtime), expectedSlope);
        assertEq(registry.receivedSlopeChanges(recipient, alignedEndtime), expectedSlope);
    }

    function test_RoundsEndtimeDownToWeekBoundary() external {
        // endtime is mid-week
        uint256 endtime = block.timestamp + 2 * WEEK + 3 days;
        uint256 expectedAligned = ((block.timestamp + 2 * WEEK + 3 days) / WEEK) * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        // Check slope change is at the aligned week
        uint256 duration = expectedAligned - block.timestamp;
        uint256 expectedSlope = AMOUNT / duration;
        assertEq(registry.delegatedSlopeChanges(delegator, expectedAligned), expectedSlope);
    }

    function test_EmitsBoostEvent() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 expectedSlope = AMOUNT / duration;
        uint256 expectedBias = expectedSlope * duration;

        vm.prank(delegator);
        vm.expectEmit(true, true, true, true);
        emit IBoostRegistry.Boost(delegator, recipient, expectedBias, expectedSlope, block.timestamp);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_OperatorCanCreateDelegationOnBehalfOfDelegator() external {
        // Delegator approves operator
        vm.prank(delegator);
        registry.setOperator(operator, true);

        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 expectedSlope = AMOUNT / duration;
        uint256 expectedBias = expectedSlope * duration;

        // Operator creates delegation on behalf of delegator
        vm.prank(operator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        assertEq(registry.delegatedOut(delegator), expectedBias);
        assertEq(registry.delegatedIn(recipient), expectedBias);
    }

    function test_MultipleDelegationsReduceDelegableBalance() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;

        // First delegation
        uint256 amount1 = 300e18;
        uint256 slope1 = amount1 / duration;
        uint256 bias1 = slope1 * duration;

        vm.prank(delegator);
        registry.boost(delegator, amount1, endtime, recipient);

        assertEq(registry.delegableBalance(delegator), 1000e18 - bias1);

        // Second delegation
        uint256 amount2 = 200e18;
        uint256 slope2 = amount2 / duration;
        uint256 bias2 = slope2 * duration;

        vm.prank(delegator);
        registry.boost(delegator, amount2, endtime, recipient);

        assertEq(registry.delegableBalance(delegator), 1000e18 - bias1 - bias2);
    }

    function test_DelegatorCanSelfDelegate() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 slope = AMOUNT / duration;
        uint256 bias = slope * duration;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, delegator);

        // Self-delegation: delegatedOut and delegatedIn both increase
        assertEq(registry.delegatedOut(delegator), bias);
        assertEq(registry.delegatedIn(delegator), bias);
    }

    function test_MultipleDelegationsAccumulate() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;

        uint256 amount = 100e18;
        uint256 slope = amount / duration;
        uint256 biasPerDelegation = slope * duration;

        vm.startPrank(delegator);
        registry.boost(delegator, amount, endtime, recipient);
        registry.boost(delegator, amount, endtime, recipient);
        registry.boost(delegator, amount, endtime, recipient);
        vm.stopPrank();

        // All three delegations accumulate
        assertEq(registry.delegatedOut(delegator), biasPerDelegation * 3);
        assertEq(registry.delegatedIn(recipient), biasPerDelegation * 3);
    }

    function test_DelegationAtMinDuration() external {
        // Very short delegation - 1 second more than current (will round to next week)
        uint256 endtime = block.timestamp + WEEK + 1;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 slope = AMOUNT / duration;
        uint256 bias = slope * duration;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        assertEq(registry.delegatedOut(delegator), bias);
    }

    function test_DelegationAtMaxDuration() external {
        // Exactly 52 weeks duration (MAX_DURATION_WEEKS)
        uint256 endtime = block.timestamp + 52 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 slope = AMOUNT / duration;
        uint256 bias = slope * duration;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        assertEq(registry.delegatedOut(delegator), bias);
    }

    function test_DifferentExpiriesStoredSeparately() external {
        uint256 endtime1 = block.timestamp + 2 * WEEK;
        uint256 endtime2 = block.timestamp + 4 * WEEK;
        uint256 aligned1 = (endtime1 / WEEK) * WEEK;
        uint256 aligned2 = (endtime2 / WEEK) * WEEK;

        uint256 duration1 = aligned1 - block.timestamp;
        uint256 duration2 = aligned2 - block.timestamp;

        uint256 amount1 = 100e18;
        uint256 amount2 = 200e18;
        uint256 slope1 = amount1 / duration1;
        uint256 slope2 = amount2 / duration2;
        uint256 bias1 = slope1 * duration1;
        uint256 bias2 = slope2 * duration2;

        vm.startPrank(delegator);
        registry.boost(delegator, amount1, endtime1, recipient);
        registry.boost(delegator, amount2, endtime2, recipient);
        vm.stopPrank();

        assertEq(registry.delegatedSlopeChanges(delegator, aligned1), slope1);
        assertEq(registry.delegatedSlopeChanges(delegator, aligned2), slope2);
        assertEq(registry.delegatedOut(delegator), bias1 + bias2);
    }
}
