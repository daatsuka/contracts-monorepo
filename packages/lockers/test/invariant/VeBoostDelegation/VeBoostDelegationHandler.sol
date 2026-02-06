// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {MockERC20} from "forge-std/src/mocks/MockERC20.sol";
import {VeBoostDelegationHarness} from "test/unit/VeBoostDelegation/utils/VeBoostDelegationHarness.sol";
import {MockVeBoost} from "test/unit/VeBoostDelegation/utils/MockVeBoost.sol";

contract VeBoostDelegationHandler is Test {
    uint256 internal constant WEEK = 86400 * 7;
    uint256 internal constant DAY = 86400;
    uint256 internal constant NUM_USERS = 5;

    VeBoostDelegationHarness public delegation;
    MockVeBoost public veBoost;
    MockERC20 public rewardToken1;
    MockERC20 public rewardToken2;

    address[] public users;
    uint256[] public endtimes;

    mapping(address => uint256) public userTotalBoosted;
    mapping(address => mapping(address => uint256)) public previousClaimIndex;

    constructor(
        VeBoostDelegationHarness _delegation,
        MockVeBoost _veBoost,
        MockERC20 _rewardToken1,
        MockERC20 _rewardToken2
    ) {
        delegation = _delegation;
        veBoost = _veBoost;
        rewardToken1 = _rewardToken1;
        rewardToken2 = _rewardToken2;

        // Create test users
        for (uint256 i = 0; i < NUM_USERS; i++) {
            address user = address(uint160(0x1000 + i));
            users.push(user);
            veBoost.setDelegableBalance(user, 10000 ether);
        }
    }

    function boost(uint256 userSeed, uint256 amount, uint256 weeksFuture) public {
        address user = users[userSeed % NUM_USERS];
        amount = bound(amount, 1 ether, 1000 ether);
        weeksFuture = bound(weeksFuture, 4, 52); // 4 weeks min, 1 year max

        uint256 endtime = ((block.timestamp / WEEK) + weeksFuture) * WEEK;

        // Track endtime for invariant checks
        bool found = false;
        for (uint256 i = 0; i < endtimes.length; i++) {
            if (endtimes[i] == endtime) {
                found = true;
                break;
            }
        }
        if (!found) endtimes.push(endtime);

        veBoost.setDelegableBalance(user, amount);

        vm.prank(user);
        delegation.boost(amount, endtime, user);

        userTotalBoosted[user] += amount;
    }

    function warpWeek(uint256 weeksForward) public {
        weeksForward = bound(weeksForward, 1, 4);
        vm.warp(block.timestamp + weeksForward * WEEK);
    }

    function fundRewards(uint256 amount1, uint256 amount2) public {
        amount1 = bound(amount1, 0, 100 ether);
        amount2 = bound(amount2, 0, 100 ether);

        if (amount1 > 0) {
            deal(address(rewardToken1), address(delegation), rewardToken1.balanceOf(address(delegation)) + amount1);
        }
        if (amount2 > 0) {
            deal(address(rewardToken2), address(delegation), rewardToken2.balanceOf(address(delegation)) + amount2);
        }
    }

    function checkpointReward(uint256 tokenSeed) public {
        // Ensure we're past the delay
        vm.warp(block.timestamp + 2 * DAY);

        address token = tokenSeed % 2 == 0 ? address(rewardToken1) : address(rewardToken2);
        delegation.checkpointReward(token);
    }

    function claim(uint256 userSeed, uint256 tokenSeed) public {
        address user = users[userSeed % NUM_USERS];
        address token = tokenSeed % 2 == 0 ? address(rewardToken1) : address(rewardToken2);

        // Store previous index for invariant check
        previousClaimIndex[user][token] = delegation.getClaimIndex(user, token);

        // Only claim if user has a claim index (has boosted before)
        if (delegation.getClaimIndex(user, token) > 0) {
            vm.prank(user);
            delegation.claim(user, user, token);
        }
    }

    // Getters for invariant checks
    function getUsers() external view returns (address[] memory) {
        return users;
    }

    function getEndtimes() external view returns (uint256[] memory) {
        return endtimes;
    }

    function getUserTotalBoosted(address user) external view returns (uint256) {
        return userTotalBoosted[user];
    }

    function getPreviousClaimIndex(address user, address token) external view returns (uint256) {
        return previousClaimIndex[user][token];
    }
}
