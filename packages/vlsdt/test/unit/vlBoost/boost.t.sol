// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {vlBoost} from "src/vlBoost.sol";
import {IvlBoost} from "src/interfaces/IvlBoost.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockVotingPower} from "test/mocks/MockVotingPower.sol";

contract vlBoost__Boost is Test {
    vlBoost public registry;
    MockVotingPower public votingPower;

    address public delegator = makeAddr("delegator");
    address public recipient = makeAddr("recipient");
    address public operator = makeAddr("operator");

    uint256 public constant WEEK = 7 days;
    uint256 public constant AMOUNT = 100e18;

    function setUp() public {
        votingPower = new MockVotingPower();
        registry = new vlBoost(address(votingPower));

        // Set voting power for delegator
        votingPower.setVotingPower(delegator, 1000e18);

        // Warp to a week-aligned timestamp for predictable tests
        vm.warp((block.timestamp / WEEK) * WEEK);
    }

    function test_RevertGiven_CallerIsNotDelegatorOrOperator() external {
        address stranger = makeAddr("stranger");
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(stranger);
        vm.expectRevert(IvlBoost.NOT_OPERATOR.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_RecipientIsZeroAddress() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        vm.expectRevert(IvlBoost.ZERO_ADDRESS.selector);
        registry.boost(delegator, AMOUNT, endtime, address(0));
    }

    function test_RevertGiven_AmountIsZero() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        vm.expectRevert(IvlBoost.ZERO_AMOUNT.selector);
        registry.boost(delegator, 0, endtime, recipient);
    }

    function test_RevertGiven_EndtimeIsInPast() external {
        // Warp to a time where we can have a past week
        vm.warp(10 * WEEK);
        uint256 endtime = block.timestamp - WEEK;

        vm.prank(delegator);
        vm.expectRevert(IvlBoost.INVALID_EXPIRY.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_EndtimeIsCurrentTime() external {
        // At week boundary, endtime must be at least next week (rounded down)
        uint256 endtime = block.timestamp;

        vm.prank(delegator);
        vm.expectRevert(IvlBoost.INVALID_EXPIRY.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_DurationExceedsMaxWeeks() external {
        // MAX_DURATION_WEEKS is 52
        uint256 endtime = block.timestamp + 53 * WEEK;

        vm.prank(delegator);
        vm.expectRevert(IvlBoost.INVALID_EXPIRY.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_InsufficientDelegableBalance() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 excessAmount = 2000e18; // More than voting power

        vm.prank(delegator);
        vm.expectRevert(IvlBoost.INSUFFICIENT_BALANCE.selector);
        registry.boost(delegator, excessAmount, endtime, recipient);
    }

    function test_UpdatesDelegationCorrectly() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        // Flat model: exact amount, no precision loss
        assertEq(registry.delegatedOut(delegator), AMOUNT, "delegated out");
        assertEq(registry.delegatedIn(recipient), AMOUNT, "delegated in");

        // Check expiring amounts
        assertEq(registry.delegatedExpiring(delegator, alignedEndtime), AMOUNT, "delegated expiring");
        assertEq(registry.receivedExpiring(recipient, alignedEndtime), AMOUNT, "received expiring");

        // Check storage updates
        assertEq(registry.delegatedTotal(delegator), AMOUNT, "delegated total");
        assertEq(registry.receivedTotal(recipient), AMOUNT, "received total");
        assertEq(registry.delegatedLastUpdate(delegator), block.timestamp, "delegated last update");
        assertEq(registry.receivedLastUpdate(recipient), block.timestamp, "received last update");
    }

    function test_RoundsEndtimeDownToWeekBoundary() external {
        // endtime is mid-week
        uint256 endtime = block.timestamp + 2 * WEEK + 3 days;
        uint256 expectedAligned = ((block.timestamp + 2 * WEEK + 3 days) / WEEK) * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        // Check expiring amount is at the aligned week
        assertEq(registry.delegatedExpiring(delegator, expectedAligned), AMOUNT);
    }

    function test_EmitsTransferAndBoostEvents() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;

        vm.prank(delegator);
        vm.expectEmit(true, true, true, true);
        emit IERC20.Transfer(delegator, address(0), AMOUNT);
        vm.expectEmit(true, true, true, true);
        emit IERC20.Transfer(address(0), recipient, AMOUNT);
        vm.expectEmit(true, true, true, true);
        emit IvlBoost.Boost(delegator, recipient, AMOUNT, alignedEndtime);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_OperatorCanCreateDelegationOnBehalfOfDelegator() external {
        // Delegator approves operator
        vm.prank(delegator);
        registry.setOperator(operator, true);

        uint256 endtime = block.timestamp + 2 * WEEK;

        // Operator creates delegation on behalf of delegator
        vm.prank(operator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        // Flat model: exact amount
        assertEq(registry.delegatedOut(delegator), AMOUNT);
        assertEq(registry.delegatedIn(recipient), AMOUNT);
    }

    function test_MultipleDelegationsReduceDelegableBalance() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        // First delegation
        uint256 amount1 = 300e18;
        vm.prank(delegator);
        registry.boost(delegator, amount1, endtime, recipient);
        assertEq(registry.delegableBalance(delegator), 1000e18 - amount1);

        // Second delegation
        uint256 amount2 = 200e18;
        vm.prank(delegator);
        registry.boost(delegator, amount2, endtime, recipient);
        assertEq(registry.delegableBalance(delegator), 1000e18 - amount1 - amount2);
    }

    function test_DelegatorCanSelfDelegate() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, delegator);

        // Self-delegation: delegatedOut and delegatedIn both increase
        assertEq(registry.delegatedOut(delegator), AMOUNT);
        assertEq(registry.delegatedIn(delegator), AMOUNT);
    }

    function test_MultipleDelegationsAccumulate() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 amount = 100e18;

        vm.startPrank(delegator);
        registry.boost(delegator, amount, endtime, recipient);
        registry.boost(delegator, amount, endtime, recipient);
        registry.boost(delegator, amount, endtime, recipient);
        vm.stopPrank();

        // All three delegations accumulate (exact amounts)
        assertEq(registry.delegatedOut(delegator), amount * 3);
        assertEq(registry.delegatedIn(recipient), amount * 3);
    }

    function test_DelegationAtMinDuration() external {
        // Very short delegation - 1 second more than current (will round to next week)
        uint256 endtime = block.timestamp + WEEK + 1;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        // Flat model: exact amount
        assertEq(registry.delegatedOut(delegator), AMOUNT);
    }

    function test_DelegationAtMaxDuration() external {
        // Exactly 52 weeks duration (MAX_DURATION_WEEKS)
        uint256 endtime = block.timestamp + 52 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        // Flat model: exact amount
        assertEq(registry.delegatedOut(delegator), AMOUNT);
    }

    function test_DifferentExpiriesStoredSeparately() external {
        uint256 endtime1 = block.timestamp + 2 * WEEK;
        uint256 endtime2 = block.timestamp + 4 * WEEK;
        uint256 aligned1 = (endtime1 / WEEK) * WEEK;
        uint256 aligned2 = (endtime2 / WEEK) * WEEK;

        uint256 amount1 = 100e18;
        uint256 amount2 = 200e18;

        vm.startPrank(delegator);
        registry.boost(delegator, amount1, endtime1, recipient);
        registry.boost(delegator, amount2, endtime2, recipient);
        vm.stopPrank();

        // Different expiries tracked separately
        assertEq(registry.delegatedExpiring(delegator, aligned1), amount1);
        assertEq(registry.delegatedExpiring(delegator, aligned2), amount2);
        assertEq(registry.delegatedOut(delegator), amount1 + amount2);
    }
}
