// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {MockVotingPower} from "test/mocks/MockVotingPower.sol";

contract BoostRegistry__Queries is Test {
    BoostRegistry public registry;
    MockVotingPower public votingPower;

    address public governance = makeAddr("governance");
    address public delegator = makeAddr("delegator");
    address public delegator2 = makeAddr("delegator2");
    address public recipient = makeAddr("recipient");
    address public recipient2 = makeAddr("recipient2");

    uint256 public constant WEEK = 7 days;

    function setUp() public {
        votingPower = new MockVotingPower();
        registry = new BoostRegistry(governance, address(votingPower));

        // Set voting power
        votingPower.setVotingPower(delegator, 1000e18);
        votingPower.setVotingPower(delegator2, 500e18);

        // Warp to a week-aligned timestamp
        vm.warp((block.timestamp / WEEK) * WEEK);
    }

    // --- delegableBalance tests ---

    function test_DelegableBalanceReturnsVotingPowerMinusDelegatedOut() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 300e18, endtime, recipient);

        assertEq(registry.delegableBalance(delegator), 700e18);
    }

    function test_DelegableBalanceReturnsZeroWhenFullyDelegated() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 1000e18, endtime, recipient);

        assertEq(registry.delegableBalance(delegator), 0);
    }

    function test_DelegableBalanceExcludesExpiredDelegations() external {
        uint256 endtime = block.timestamp + WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 300e18, endtime, recipient);

        // Before expiry
        assertEq(registry.delegableBalance(delegator), 700e18);

        // After expiry - move past the expiry week
        vm.warp(endtime + WEEK);
        assertEq(registry.delegableBalance(delegator), 1000e18);
    }

    // --- delegatedOut tests ---

    function test_DelegatedOutReturnsSumOfActiveDelegations() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);
        registry.boost(delegator, 200e18, endtime, recipient2);
        vm.stopPrank();

        assertEq(registry.delegatedOut(delegator), 300e18);
    }

    function test_DelegatedOutExcludesExpiredDelegations() external {
        uint256 shortEndtime = block.timestamp + WEEK;
        uint256 longEndtime = block.timestamp + 4 * WEEK;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, shortEndtime, recipient);
        registry.boost(delegator, 200e18, longEndtime, recipient2);
        vm.stopPrank();

        // Before any expiry
        assertEq(registry.delegatedOut(delegator), 300e18);

        // After short delegation expires
        vm.warp(shortEndtime + WEEK);
        assertEq(registry.delegatedOut(delegator), 200e18);
    }

    // --- delegatedIn tests ---

    function test_DelegatedInReturnsSumOfReceivedDelegations() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);

        vm.prank(delegator2);
        registry.boost(delegator2, 150e18, endtime, recipient);

        assertEq(registry.delegatedIn(recipient), 250e18);
    }

    function test_DelegatedInExcludesExpiredDelegations() external {
        uint256 shortEndtime = block.timestamp + WEEK;
        uint256 longEndtime = block.timestamp + 4 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 100e18, shortEndtime, recipient);

        vm.prank(delegator2);
        registry.boost(delegator2, 200e18, longEndtime, recipient);

        // Before any expiry
        assertEq(registry.delegatedIn(recipient), 300e18);

        // After short delegation expires
        vm.warp(shortEndtime + WEEK);
        assertEq(registry.delegatedIn(recipient), 200e18);
    }

    // --- adjustedBalance tests ---

    function test_AdjustedBalanceReturnsVotingPowerMinusDelegatedPlusReceived() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        // delegator delegates 300 to recipient
        vm.prank(delegator);
        registry.boost(delegator, 300e18, endtime, recipient);

        // delegator: 1000 - 300 + 0 = 700
        assertEq(registry.adjustedBalance(delegator), 700e18);

        // recipient has 0 voting power, but received 300
        assertEq(registry.adjustedBalance(recipient), 300e18);
    }

    // --- Edge cases ---

    function test_MultipleExpiredDelegationsDecreaseCorrectly() external {
        uint256 shortEndtime = block.timestamp + WEEK;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, shortEndtime, recipient);
        registry.boost(delegator, 100e18, shortEndtime, recipient);
        registry.boost(delegator, 100e18, shortEndtime, recipient);
        vm.stopPrank();

        // Before expiry
        assertEq(registry.delegatedOut(delegator), 300e18);

        // After expiry
        vm.warp(shortEndtime + WEEK);
        assertEq(registry.delegatedOut(delegator), 0);
        assertEq(registry.delegableBalance(delegator), 1000e18);
    }

    function test_MixedActiveAndExpiredDelegations() external {
        uint256 shortEndtime = block.timestamp + WEEK;
        uint256 mediumEndtime = block.timestamp + 2 * WEEK;
        uint256 longEndtime = block.timestamp + 4 * WEEK;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, shortEndtime, recipient);
        registry.boost(delegator, 200e18, mediumEndtime, recipient);
        registry.boost(delegator, 300e18, longEndtime, recipient);
        vm.stopPrank();

        // Warp past short and medium expirations
        vm.warp(mediumEndtime + WEEK);

        // Only long delegation should remain
        assertEq(registry.delegatedOut(delegator), 300e18);
        assertEq(registry.delegableBalance(delegator), 700e18);
    }

    function test_DelegationsToSameWeekAggregated() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);
        registry.boost(delegator, 100e18, endtime, recipient);
        registry.boost(delegator, 100e18, endtime, recipient);
        vm.stopPrank();

        // All aggregated in the same expiry bucket
        assertEq(registry.delegatedOut(delegator), 300e18);
        assertEq(registry.expiringOut(delegator, (endtime / WEEK) * WEEK), 300e18);
    }
}
