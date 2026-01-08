// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "forge-std/src/Test.sol";
import {MockERC20} from "forge-std/src/mocks/MockERC20.sol";
import {VeBoostDelegationHarness} from "./VeBoostDelegationHarness.sol";
import {MockVeBoost} from "./MockVeBoost.sol";

abstract contract VeBoostDelegationTest is Test {
    uint256 internal constant WEEK = 86400 * 7;
    uint256 internal constant DAY = 86400;

    VeBoostDelegationHarness internal delegation;
    MockVeBoost internal veBoost;
    MockERC20 internal rewardToken1;
    MockERC20 internal rewardToken2;

    address internal lockerProxy;
    address internal owner;
    address internal alice;
    address internal bob;

    uint256 internal startTimestamp;

    function setUp() public virtual {
        // Set to a week-aligned timestamp (ensure non-zero to avoid edge cases)
        startTimestamp = ((block.timestamp / WEEK) + 1) * WEEK;
        vm.warp(startTimestamp);

        // Create addresses
        lockerProxy = makeAddr("lockerProxy");
        owner = makeAddr("owner");
        alice = makeAddr("alice");
        bob = makeAddr("bob");

        // Deploy mocks
        veBoost = new MockVeBoost();
        rewardToken1 = new MockERC20();
        rewardToken1.initialize("Reward1", "RWD1", 18);
        rewardToken2 = new MockERC20();
        rewardToken2.initialize("Reward2", "RWD2", 18);

        // Deploy delegation contract as owner
        vm.prank(owner);
        delegation = new VeBoostDelegationHarness(
            lockerProxy,
            address(veBoost),
            address(rewardToken1),
            address(rewardToken2),
            "VeBoost Delegation",
            "veBOOST",
            startTimestamp
        );

        // Label addresses for traces
        vm.label(address(delegation), "VeBoostDelegation");
        vm.label(address(veBoost), "MockVeBoost");
        vm.label(address(rewardToken1), "RewardToken1");
        vm.label(address(rewardToken2), "RewardToken2");
    }

    // Helper: Get next week-aligned timestamp
    function _nextWeek() internal view returns (uint256) {
        return ((block.timestamp / WEEK) + 1) * WEEK;
    }

    // Helper: Get week-aligned timestamp N weeks from now
    function _weeksFromNow(uint256 n) internal view returns (uint256) {
        return ((block.timestamp / WEEK) + n) * WEEK;
    }

    // Helper: Warp to next week boundary
    function _warpToNextWeek() internal {
        vm.warp(_nextWeek());
    }

    // Helper: Setup alice with delegable balance and do a boost
    function _setupAliceBoost(uint256 amount, uint256 endtime) internal {
        veBoost.setDelegableBalance(alice, amount);
        vm.prank(alice);
        delegation.boost(amount, endtime, alice);
    }

    // Helper: Fund contract with reward tokens
    function _fundRewards(uint256 amount1, uint256 amount2) internal {
        if (amount1 > 0) {
            deal(address(rewardToken1), address(delegation), rewardToken1.balanceOf(address(delegation)) + amount1);
        }
        if (amount2 > 0) {
            deal(address(rewardToken2), address(delegation), rewardToken2.balanceOf(address(delegation)) + amount2);
        }
    }

    // Helper: Calculate expected balance using linear decay
    function _expectedBalance(uint256 bias, uint256 slope, uint256 ts) internal view returns (uint256) {
        if (block.timestamp <= ts) return bias;
        uint256 elapsed = block.timestamp - ts;
        uint256 decayed = slope * elapsed;
        return decayed >= bias ? 0 : bias - decayed;
    }
}
