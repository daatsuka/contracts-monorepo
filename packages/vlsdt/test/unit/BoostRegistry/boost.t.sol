// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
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
        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;
        uint256 endtime = currentWeek - WEEK;

        vm.prank(delegator);
        vm.expectRevert(IBoostRegistry.INVALID_EXPIRY.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_EndtimeIsCurrentWeek() external {
        // At week boundary, endtime must be at least next week
        uint256 endtime = block.timestamp;

        vm.prank(delegator);
        vm.expectRevert(IBoostRegistry.INVALID_EXPIRY.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_DurationLessThanMinWeeks() external {
        // MIN_DURATION_WEEKS is 1, so endtime within current week + 1 week should fail
        // when rounded down
        uint256 endtime = block.timestamp + WEEK - 1; // Rounds down to current week

        vm.prank(delegator);
        vm.expectRevert(IBoostRegistry.INVALID_EXPIRY.selector);
        registry.boost(delegator, AMOUNT, endtime, recipient);
    }

    function test_RevertGiven_DurationExceedsMaxWeeks() external {
        // MAX_DURATION_WEEKS is 26
        uint256 endtime = block.timestamp + 27 * WEEK;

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

    function test_UpdatesAggregatedTotalsCorrectly() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        // Check aggregated totals
        assertEq(registry.totalDelegatedOut(delegator), AMOUNT);
        assertEq(registry.expiringOut(delegator, alignedEndtime), AMOUNT);
        assertEq(registry.totalReceivedIn(recipient), AMOUNT);
        assertEq(registry.expiringIn(recipient, alignedEndtime), AMOUNT);
    }

    function test_RoundsEndtimeDownToWeekBoundary() external {
        // endtime is mid-week
        uint256 endtime = block.timestamp + 2 * WEEK + 3 days;
        uint256 expectedAligned = ((block.timestamp + 2 * WEEK + 3 days) / WEEK) * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        // Check expiring amount is at the aligned week
        assertEq(registry.expiringOut(delegator, expectedAligned), AMOUNT);
    }

    function test_EmitsBoostEvent() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;

        vm.prank(delegator);
        vm.expectEmit(true, true, true, true);
        emit IBoostRegistry.Boost(delegator, recipient, AMOUNT, alignedEndtime);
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

        assertEq(registry.delegatedOut(delegator), AMOUNT);
        assertEq(registry.delegatedIn(recipient), AMOUNT);
    }

    function test_MultipleDelegationsReduceDelegableBalance() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        // First delegation
        vm.prank(delegator);
        registry.boost(delegator, 300e18, endtime, recipient);

        assertEq(registry.delegableBalance(delegator), 700e18);

        // Second delegation
        vm.prank(delegator);
        registry.boost(delegator, 200e18, endtime, recipient);

        assertEq(registry.delegableBalance(delegator), 500e18);
    }

    function test_DelegatorCanSelfDelegate() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, delegator);

        // Self-delegation: delegatedOut and delegatedIn both increase
        assertEq(registry.delegatedOut(delegator), AMOUNT);
        assertEq(registry.delegatedIn(delegator), AMOUNT);
    }

    function test_MultipleDelegationsAggregateToSameExpiry() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);
        registry.boost(delegator, 100e18, endtime, recipient);
        registry.boost(delegator, 100e18, endtime, recipient);
        vm.stopPrank();

        // All three delegations aggregate into the same expiry bucket
        assertEq(registry.totalDelegatedOut(delegator), 300e18);
        assertEq(registry.expiringOut(delegator, alignedEndtime), 300e18);
    }

    function test_DelegationAtMinDuration() external {
        // Exactly 1 week duration (MIN_DURATION_WEEKS)
        uint256 endtime = block.timestamp + WEEK;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        assertEq(registry.delegatedOut(delegator), AMOUNT);
    }

    function test_DelegationAtMaxDuration() external {
        // Exactly 26 weeks duration (MAX_DURATION_WEEKS)
        uint256 endtime = block.timestamp + 26 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, AMOUNT, endtime, recipient);

        assertEq(registry.delegatedOut(delegator), AMOUNT);
    }

    function test_DifferentExpiriesStoredSeparately() external {
        uint256 endtime1 = block.timestamp + 2 * WEEK;
        uint256 endtime2 = block.timestamp + 4 * WEEK;
        uint256 aligned1 = (endtime1 / WEEK) * WEEK;
        uint256 aligned2 = (endtime2 / WEEK) * WEEK;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, endtime1, recipient);
        registry.boost(delegator, 200e18, endtime2, recipient);
        vm.stopPrank();

        assertEq(registry.expiringOut(delegator, aligned1), 100e18);
        assertEq(registry.expiringOut(delegator, aligned2), 200e18);
        assertEq(registry.totalDelegatedOut(delegator), 300e18);
    }
}
