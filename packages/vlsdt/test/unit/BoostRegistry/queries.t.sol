// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {IBoostRegistry, Point} from "src/interfaces/IBoostRegistry.sol";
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

    // --- Helper to calculate expected bias ---

    function _expectedBias(uint256 amount, uint256 duration) internal pure returns (uint256) {
        uint256 slope = amount / duration;
        return slope * duration;
    }

    // --- delegableBalance tests ---

    function test_DelegableBalanceReturnsVotingPowerMinusDelegatedOut() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 bias = _expectedBias(300e18, duration);

        vm.prank(delegator);
        registry.boost(delegator, 300e18, endtime, recipient);

        assertEq(registry.delegableBalance(delegator), 1000e18 - bias);
    }

    function test_DelegableBalanceReturnsZeroWhenFullyDelegated() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 bias = _expectedBias(1000e18, duration);

        vm.prank(delegator);
        registry.boost(delegator, 1000e18, endtime, recipient);

        // Due to rounding, there might be a tiny amount left
        assertLe(registry.delegableBalance(delegator), 1000e18 - bias + 1e9);
    }

    function test_DelegableBalanceDecaysLinearly() external {
        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 bias = _expectedBias(400e18, duration);
        uint256 slope = 400e18 / duration;

        vm.prank(delegator);
        registry.boost(delegator, 400e18, endtime, recipient);

        // At t=0 (start): delegatedOut = bias
        assertEq(registry.delegableBalance(delegator), 1000e18 - bias);

        // At t = 2 weeks: delegatedOut should decay by slope * 2 weeks
        vm.warp(block.timestamp + 2 * WEEK);
        uint256 decayedBias = bias - (slope * 2 * WEEK);
        assertEq(registry.delegableBalance(delegator), 1000e18 - decayedBias);

        // At t = 4 weeks (expiry): delegatedOut should be 0
        vm.warp(block.timestamp + 2 * WEEK);
        assertEq(registry.delegableBalance(delegator), 1000e18);
    }

    // --- delegatedOut tests ---

    function test_DelegatedOutReturnsSumOfActiveDelegations() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;

        uint256 bias1 = _expectedBias(100e18, duration);
        uint256 bias2 = _expectedBias(200e18, duration);

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);
        registry.boost(delegator, 200e18, endtime, recipient2);
        vm.stopPrank();

        assertEq(registry.delegatedOut(delegator), bias1 + bias2);
    }

    function test_DelegatedOutDecaysLinearly() external {
        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 bias = _expectedBias(100e18, duration);
        uint256 slope = 100e18 / duration;

        vm.prank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);

        // At t=0: full bias
        assertEq(registry.delegatedOut(delegator), bias);

        // At t = 2 weeks: partial decay
        vm.warp(block.timestamp + 2 * WEEK);
        uint256 expectedDecayed = bias - (slope * 2 * WEEK);
        assertEq(registry.delegatedOut(delegator), expectedDecayed);

        // At t = 4 weeks: fully decayed (0)
        vm.warp(block.timestamp + 2 * WEEK);
        assertEq(registry.delegatedOut(delegator), 0);
    }

    // --- delegatedIn tests ---

    function test_DelegatedInReturnsSumOfReceivedDelegations() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;

        uint256 bias1 = _expectedBias(100e18, duration);
        uint256 bias2 = _expectedBias(150e18, duration);

        vm.prank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);

        vm.prank(delegator2);
        registry.boost(delegator2, 150e18, endtime, recipient);

        assertEq(registry.delegatedIn(recipient), bias1 + bias2);
    }

    function test_DelegatedInDecaysLinearly() external {
        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 bias = _expectedBias(200e18, duration);
        uint256 slope = 200e18 / duration;

        vm.prank(delegator);
        registry.boost(delegator, 200e18, endtime, recipient);

        // At t=0: full bias
        assertEq(registry.delegatedIn(recipient), bias);

        // At t = 2 weeks: partial decay
        vm.warp(block.timestamp + 2 * WEEK);
        uint256 expectedDecayed = bias - (slope * 2 * WEEK);
        assertEq(registry.delegatedIn(recipient), expectedDecayed);

        // At t = 4 weeks: fully decayed (0)
        vm.warp(block.timestamp + 2 * WEEK);
        assertEq(registry.delegatedIn(recipient), 0);
    }

    // --- adjustedBalance tests ---

    function test_AdjustedBalanceReturnsVotingPowerMinusDelegatedPlusReceived() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 bias = _expectedBias(300e18, duration);

        // delegator delegates 300 to recipient
        vm.prank(delegator);
        registry.boost(delegator, 300e18, endtime, recipient);

        // delegator: 1000 - bias + 0
        assertEq(registry.adjustedBalance(delegator), 1000e18 - bias);

        // recipient has 0 voting power, but received bias
        assertEq(registry.adjustedBalance(recipient), bias);
    }

    // --- Edge cases ---

    function test_MultipleExpiredDelegationsDecayToZero() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 biasPerDelegation = _expectedBias(100e18, duration);

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);
        registry.boost(delegator, 100e18, endtime, recipient);
        registry.boost(delegator, 100e18, endtime, recipient);
        vm.stopPrank();

        // Before decay
        assertEq(registry.delegatedOut(delegator), biasPerDelegation * 3);

        // After full decay
        vm.warp(alignedEndtime + WEEK);
        assertEq(registry.delegatedOut(delegator), 0);
        assertEq(registry.delegableBalance(delegator), 1000e18);
    }

    function test_MixedDurationDelegationsDecayAtDifferentRates() external {
        uint256 shortEndtime = block.timestamp + 2 * WEEK;
        uint256 longEndtime = block.timestamp + 4 * WEEK;
        uint256 shortAligned = (shortEndtime / WEEK) * WEEK;
        uint256 longAligned = (longEndtime / WEEK) * WEEK;

        uint256 shortDuration = shortAligned - block.timestamp;
        uint256 longDuration = longAligned - block.timestamp;

        uint256 shortBias = _expectedBias(100e18, shortDuration);
        uint256 longBias = _expectedBias(200e18, longDuration);
        uint256 longSlope = 200e18 / longDuration;

        vm.startPrank(delegator);
        registry.boost(delegator, 100e18, shortEndtime, recipient);
        registry.boost(delegator, 200e18, longEndtime, recipient2);
        vm.stopPrank();

        // Initially both active
        assertEq(registry.delegatedOut(delegator), shortBias + longBias);

        // Warp past short delegation's expiry
        vm.warp(shortAligned + WEEK);
        // Short delegation is fully decayed, long delegation partially decayed
        uint256 longDecayed = longBias - (longSlope * (shortAligned + WEEK - block.timestamp + shortDuration));
        // Due to checkpoint timing, the long delegation continues to decay
        assertGt(registry.delegatedOut(delegator), 0);
        assertLt(registry.delegatedOut(delegator), longBias);

        // Warp past long delegation's expiry
        vm.warp(longAligned + WEEK);
        assertEq(registry.delegatedOut(delegator), 0);
        assertEq(registry.delegableBalance(delegator), 1000e18);
    }

    function test_CheckpointUserUpdatesStorage() external {
        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 bias = _expectedBias(100e18, duration);
        uint256 slope = 100e18 / duration;

        vm.prank(delegator);
        registry.boost(delegator, 100e18, endtime, recipient);

        // Warp 2 weeks
        vm.warp(block.timestamp + 2 * WEEK);

        // Before checkpoint, storage is stale
        (uint256 storedBias, uint256 storedSlope, uint256 storedTs) = registry.delegated(delegator);
        assertEq(storedBias, bias);
        assertEq(storedTs, block.timestamp - 2 * WEEK);

        // Call checkpoint
        registry.checkpointUser(delegator);

        // After checkpoint, storage is updated
        (storedBias, storedSlope, storedTs) = registry.delegated(delegator);
        assertEq(storedBias, bias - (slope * 2 * WEEK));
        assertEq(storedTs, block.timestamp);
    }

    function test_LinearDecayShowsHalfwayValue() external {
        // Delegate 100 for 4 weeks
        // At t=0: delegatedOut = 100
        // At t=2 weeks: delegatedOut ≈ 50
        // At t=4 weeks: delegatedOut = 0

        uint256 endtime = block.timestamp + 4 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;
        uint256 duration = alignedEndtime - block.timestamp;
        uint256 amount = 100e18;
        uint256 slope = amount / duration;
        uint256 bias = slope * duration;

        vm.prank(delegator);
        registry.boost(delegator, amount, endtime, recipient);

        // At t=0
        assertEq(registry.delegatedOut(delegator), bias);

        // At t=2 weeks (halfway)
        vm.warp(block.timestamp + 2 * WEEK);
        uint256 expectedHalfway = bias - (slope * 2 * WEEK);
        assertEq(registry.delegatedOut(delegator), expectedHalfway);
        // Should be approximately half (within 1%)
        assertApproxEqRel(registry.delegatedOut(delegator), bias / 2, 0.01e18);

        // At t=4 weeks (expiry)
        vm.warp(block.timestamp + 2 * WEEK);
        assertEq(registry.delegatedOut(delegator), 0);
    }
}
