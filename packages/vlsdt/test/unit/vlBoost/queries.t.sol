// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {vlBoost} from "src/vlBoost.sol";
import {IvlBoost} from "src/interfaces/IvlBoost.sol";
import {MockVotingPower} from "test/mocks/MockVotingPower.sol";

contract vlBoost__Queries is Test {
    vlBoost public registry;
    MockVotingPower public votingPower;

    address public delegator = makeAddr("delegator");
    address public delegator2 = makeAddr("delegator2");
    address public recipient = makeAddr("recipient");
    address public recipient2 = makeAddr("recipient2");

    uint256 public constant WEEK = 7 days;

    function setUp() public {
        votingPower = new MockVotingPower();
        registry = new vlBoost(address(votingPower));

        // Set voting power
        votingPower.setVotingPower(delegator, 1000e18);
        votingPower.setVotingPower(delegator2, 500e18);

        // Warp to a week-aligned timestamp
        vm.warp((block.timestamp / WEEK) * WEEK);
    }

    // --- delegableBalance tests ---

    function test_DelegableBalanceReturnsVotingPowerMinusDelegatedOut() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 amount = 300e18;

        vm.prank(delegator);
        registry.boost(delegator, amount, endtime, recipient);

        // Flat model: exact amount deducted
        assertEq(registry.delegableBalance(delegator), 1000e18 - amount);
    }

    function test_DelegableBalanceReturnsZeroWhenFullyDelegated() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 amount = 1000e18;

        vm.prank(delegator);
        registry.boost(delegator, amount, endtime, recipient);

        // Flat model: exact amount, no precision loss
        assertEq(registry.delegableBalance(delegator), 0);
    }

    function test_DelegableBalanceStaysConstantUntilExpiry() external {
        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 amount = 400e18;

        vm.prank(delegator);
        registry.boost(delegator, amount, endtime, recipient);

        // At t=0 (start): delegableBalance = votingPower - amount
        assertEq(registry.delegableBalance(delegator), 1000e18 - amount);

        // At t = 2 weeks (halfway): still same (flat, no decay)
        vm.warp(block.timestamp + 2 * WEEK);
        assertEq(registry.delegableBalance(delegator), 1000e18 - amount);

        // Just before expiry: still same
        vm.warp(alignedEndtime - 1);
        assertEq(registry.delegableBalance(delegator), 1000e18 - amount);

        // At expiry: delegableBalance returns to full
        vm.warp(alignedEndtime);
        assertEq(registry.delegableBalance(delegator), 1000e18);
    }

    // --- delegatedOut tests ---

    function test_DelegatedOutReturnsSumOfActiveDelegations() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 amount1 = 100e18;
        uint256 amount2 = 200e18;

        vm.startPrank(delegator);
        registry.boost(delegator, amount1, endtime, recipient);
        registry.boost(delegator, amount2, endtime, recipient2);
        vm.stopPrank();

        // Flat model: exact sum
        assertEq(registry.delegatedOut(delegator), amount1 + amount2);
    }

    function test_DelegatedOutStaysConstantUntilExpiry() external {
        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 amount = 100e18;

        vm.prank(delegator);
        registry.boost(delegator, amount, endtime, recipient);

        // At t=0: full amount
        assertEq(registry.delegatedOut(delegator), amount);

        // At t = 2 weeks: still full amount (flat, no decay)
        vm.warp(block.timestamp + 2 * WEEK);
        assertEq(registry.delegatedOut(delegator), amount);

        // At expiry: drops to 0
        vm.warp(alignedEndtime);
        assertEq(registry.delegatedOut(delegator), 0);
    }

    // --- delegatedIn tests ---

    function test_DelegatedInReturnsSumOfReceivedDelegations() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 amount1 = 100e18;
        uint256 amount2 = 150e18;

        vm.prank(delegator);
        registry.boost(delegator, amount1, endtime, recipient);

        vm.prank(delegator2);
        registry.boost(delegator2, amount2, endtime, recipient);

        // Flat model: exact sum
        assertEq(registry.delegatedIn(recipient), amount1 + amount2);
    }

    function test_DelegatedInStaysConstantUntilExpiry() external {
        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 amount = 200e18;

        vm.prank(delegator);
        registry.boost(delegator, amount, endtime, recipient);

        // At t=0: full amount
        assertEq(registry.delegatedIn(recipient), amount);

        // At t = 2 weeks: still full amount (flat, no decay)
        vm.warp(block.timestamp + 2 * WEEK);
        assertEq(registry.delegatedIn(recipient), amount);

        // At expiry: drops to 0
        vm.warp(alignedEndtime);
        assertEq(registry.delegatedIn(recipient), 0);
    }

    // --- balanceOf tests ---

    function test_BalanceOfReturnsVotingPowerMinusDelegatedPlusReceived() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 amount = 300e18;

        // delegator delegates 300 to recipient
        vm.prank(delegator);
        registry.boost(delegator, amount, endtime, recipient);

        // delegator: 1000 - 300 + 0
        assertEq(registry.balanceOf(delegator), 1000e18 - amount);

        // recipient has 0 voting power, but received amount
        assertEq(registry.balanceOf(recipient), amount);
    }

    // --- totalSupply tests ---

    function test_TotalSupplyDelegatesToVlSDT() external view {
        assertEq(registry.totalSupply(), 0);
    }

    function test_TotalSupplyReflectsVlSDTTotalSupply() external {
        votingPower.setTotalSupply(5000e18);
        assertEq(registry.totalSupply(), 5000e18);
    }

    // --- allowance tests ---

    function test_AllowanceAlwaysReturnsZero() external view {
        assertEq(registry.allowance(delegator, recipient), 0);
        assertEq(registry.allowance(address(0), address(0)), 0);
    }

    // --- Edge cases ---

    function test_MultipleExpiredDelegationsDropToZero() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 amount = 100e18;

        vm.startPrank(delegator);
        registry.boost(delegator, amount, endtime, recipient);
        registry.boost(delegator, amount, endtime, recipient);
        registry.boost(delegator, amount, endtime, recipient);
        vm.stopPrank();

        // Before expiry
        assertEq(registry.delegatedOut(delegator), amount * 3);

        // After expiry
        vm.warp(alignedEndtime);
        assertEq(registry.delegatedOut(delegator), 0);
        assertEq(registry.delegableBalance(delegator), 1000e18);
    }

    function test_MixedDurationDelegationsExpireAtDifferentTimes() external {
        uint256 shortEndtime = block.timestamp + 2 * WEEK;
        uint256 longEndtime = block.timestamp + 4 * WEEK;
        uint256 shortAligned = (shortEndtime / WEEK) * WEEK;
        uint256 longAligned = (longEndtime / WEEK) * WEEK;

        uint256 shortAmount = 100e18;
        uint256 longAmount = 200e18;

        vm.startPrank(delegator);
        registry.boost(delegator, shortAmount, shortEndtime, recipient);
        registry.boost(delegator, longAmount, longEndtime, recipient2);
        vm.stopPrank();

        // Initially both active
        assertEq(registry.delegatedOut(delegator), shortAmount + longAmount);

        // After short delegation expires
        vm.warp(shortAligned);
        assertEq(registry.delegatedOut(delegator), longAmount);

        // After long delegation expires
        vm.warp(longAligned);
        assertEq(registry.delegatedOut(delegator), 0);
        assertEq(registry.delegableBalance(delegator), 1000e18);
    }

    function test_CheckpointUserUpdatesStorage() external {
        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 amount = 100e18;

        vm.prank(delegator);
        registry.boost(delegator, amount, endtime, recipient);

        // Warp 2 weeks
        vm.warp(block.timestamp + 2 * WEEK);

        // Before checkpoint, storage might be stale (but view functions still work)
        uint256 storedTotal = registry.delegatedTotal(delegator);
        uint256 storedLastUpdate = registry.delegatedLastUpdate(delegator);
        assertEq(storedTotal, amount);
        assertEq(storedLastUpdate, block.timestamp - 2 * WEEK);

        // View functions still return correct value (lazy checkpoint)
        assertEq(registry.delegatedOut(delegator), amount);

        // Call checkpoint
        registry.checkpointUser(delegator);

        // After checkpoint, storage is updated
        storedTotal = registry.delegatedTotal(delegator);
        storedLastUpdate = registry.delegatedLastUpdate(delegator);
        assertEq(storedTotal, amount); // Still same (flat, no decay)
        assertEq(storedLastUpdate, block.timestamp);
    }

    function test_FlatBoostStaysConstantUntilExpiry() external {
        // Delegate 100 for 4 weeks
        // At t=0: delegatedOut = 100
        // At t=2 weeks: delegatedOut = 100 (no decay!)
        // At t=4 weeks: delegatedOut = 0 (expired)

        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 amount = 100e18;

        vm.prank(delegator);
        registry.boost(delegator, amount, endtime, recipient);

        // At t=0
        assertEq(registry.delegatedOut(delegator), amount);

        // At t=2 weeks (halfway) - still full amount!
        vm.warp(block.timestamp + 2 * WEEK);
        assertEq(registry.delegatedOut(delegator), amount);

        // At t=4 weeks (expiry)
        vm.warp(alignedEndtime);
        assertEq(registry.delegatedOut(delegator), 0);
    }

    function test_NoPrecisionLossWithFlatBoost() external {
        // In decay model: slope = amount / duration causes precision loss
        // In flat model: exact amount preserved

        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 oddAmount = 123456789012345678901; // Odd number that would cause precision loss

        vm.prank(delegator);
        registry.boost(delegator, oddAmount, endtime, recipient);

        // Exact amount preserved (no precision loss!)
        assertEq(registry.delegatedOut(delegator), oddAmount);
        assertEq(registry.delegatedIn(recipient), oddAmount);
    }
}
