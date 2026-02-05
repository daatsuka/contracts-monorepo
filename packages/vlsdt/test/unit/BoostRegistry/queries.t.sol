// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {Delegation, IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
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

    function test_DelegatedOutCleansUpExpiredDelegations() external {
        uint256 shortEndtime = block.timestamp + WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 100e18, shortEndtime, recipient);

        // Warp past expiry
        vm.warp(shortEndtime + WEEK);

        // Call delegatedOut which triggers cleanup
        registry.delegatedOut(delegator);

        // getDelegationsFrom should return empty array after cleanup
        uint256[] memory ids = registry.getDelegationsFrom(delegator);
        assertEq(ids.length, 0);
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

    // --- getDelegationsFrom tests ---

    function test_GetDelegationsFromReturnsActiveDelegationIds() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);
        registry.boost(delegator, 200e18, endtime, recipient2);
        vm.stopPrank();

        uint256[] memory ids = registry.getDelegationsFrom(delegator);
        assertEq(ids.length, 2);
        assertEq(ids[0], 1);
        assertEq(ids[1], 2);
    }

    function test_GetDelegationsFromCleansUpExpired() external {
        uint256 shortEndtime = block.timestamp + WEEK;
        uint256 longEndtime = block.timestamp + 4 * WEEK;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, shortEndtime, recipient);
        registry.boost(delegator, 200e18, longEndtime, recipient2);
        vm.stopPrank();

        // Warp past short delegation expiry
        vm.warp(shortEndtime + WEEK);

        uint256[] memory ids = registry.getDelegationsFrom(delegator);
        assertEq(ids.length, 1);
        assertEq(ids[0], 2); // Only the long delegation remains
    }

    // --- getDelegationsTo tests ---

    function test_GetDelegationsToReturnsActiveDelegationIds() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);

        vm.prank(delegator2);
        registry.boost(delegator2, 150e18, endtime, recipient);

        uint256[] memory ids = registry.getDelegationsTo(recipient);
        assertEq(ids.length, 2);
        assertEq(ids[0], 1);
        assertEq(ids[1], 2);
    }

    function test_GetDelegationsToCleansUpExpired() external {
        uint256 shortEndtime = block.timestamp + WEEK;
        uint256 longEndtime = block.timestamp + 4 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 100e18, shortEndtime, recipient);

        vm.prank(delegator2);
        registry.boost(delegator2, 200e18, longEndtime, recipient);

        // Warp past short delegation expiry
        vm.warp(shortEndtime + WEEK);

        uint256[] memory ids = registry.getDelegationsTo(recipient);
        assertEq(ids.length, 1);
        assertEq(ids[0], 2); // Only the long delegation remains
    }

    // --- getDelegation tests ---

    function test_GetDelegationReturnsCorrectData() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);

        Delegation memory d = registry.getDelegation(1);
        assertEq(d.delegator, delegator);
        assertEq(d.delegatee, recipient);
        assertEq(d.amount, 100e18);
        assertEq(d.expiry, alignedEndtime);
    }

    function test_GetDelegationReturnsEmptyForNonexistent() external view {
        Delegation memory d = registry.getDelegation(999);
        assertEq(d.delegator, address(0));
        assertEq(d.delegatee, address(0));
        assertEq(d.amount, 0);
        assertEq(d.expiry, 0);
    }

    // --- Edge cases ---

    function test_MultipleExpiredDelegationsCleanedUp() external {
        uint256 shortEndtime = block.timestamp + WEEK;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, shortEndtime, recipient);
        registry.boost(delegator, 100e18, shortEndtime, recipient);
        registry.boost(delegator, 100e18, shortEndtime, recipient);
        vm.stopPrank();

        // Warp past expiry
        vm.warp(shortEndtime + WEEK);

        // All should be cleaned up
        uint256[] memory ids = registry.getDelegationsFrom(delegator);
        assertEq(ids.length, 0);
        assertEq(registry.delegatedOut(delegator), 0);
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
}
