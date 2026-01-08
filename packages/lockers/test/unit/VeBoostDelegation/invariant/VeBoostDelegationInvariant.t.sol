// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {StdInvariant} from "forge-std/src/StdInvariant.sol";
import {Test} from "forge-std/src/Test.sol";
import {MockERC20} from "forge-std/src/mocks/MockERC20.sol";
import {VeBoostDelegationHarness} from "../utils/VeBoostDelegationHarness.sol";
import {MockVeBoost} from "../utils/MockVeBoost.sol";
import {VeBoostDelegationHandler} from "./VeBoostDelegationHandler.sol";

contract VeBoostDelegationInvariant is StdInvariant, Test {
    uint256 internal constant WEEK = 86400 * 7;

    VeBoostDelegationHarness public delegation;
    VeBoostDelegationHandler public handler;
    MockVeBoost public veBoost;
    MockERC20 public rewardToken1;
    MockERC20 public rewardToken2;

    function setUp() public {
        uint256 startTimestamp = ((block.timestamp / WEEK) + 1) * WEEK;
        vm.warp(startTimestamp);

        veBoost = new MockVeBoost();
        rewardToken1 = new MockERC20();
        rewardToken1.initialize("Reward1", "RWD1", 18);
        rewardToken2 = new MockERC20();
        rewardToken2.initialize("Reward2", "RWD2", 18);

        delegation = new VeBoostDelegationHarness(
            makeAddr("lockerProxy"),
            address(veBoost),
            address(rewardToken1),
            address(rewardToken2),
            "Invariant Test",
            "INV",
            startTimestamp
        );

        handler = new VeBoostDelegationHandler(
            delegation,
            veBoost,
            rewardToken1,
            rewardToken2
        );

        targetContract(address(handler));

        bytes4[] memory selectors = new bytes4[](5);
        selectors[0] = handler.boost.selector;
        selectors[1] = handler.warpWeek.selector;
        selectors[2] = handler.fundRewards.selector;
        selectors[3] = handler.checkpointReward.selector;
        selectors[4] = handler.claim.selector;

        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
    }

    /// @notice Total supply must equal sum of all user balances
    function invariant_totalSupplyEqualsSumOfBalances() public view {
        uint256 totalSupply = delegation.totalSupply();
        uint256 sumBalances = 0;

        address[] memory users = handler.getUsers();
        for (uint256 i = 0; i < users.length; i++) {
            sumBalances += delegation.balanceOf(users[i]);
        }

        assertEq(totalSupply, sumBalances, "Total supply must equal sum of balances");
    }

    /// @notice User balance must never exceed their cumulative boost amount
    function invariant_userBalanceNeverExceedsBoost() public view {
        address[] memory users = handler.getUsers();
        for (uint256 i = 0; i < users.length; i++) {
            uint256 balance = delegation.balanceOf(users[i]);
            uint256 totalBoosted = handler.getUserTotalBoosted(users[i]);
            assertLe(balance, totalBoosted, "Balance must not exceed total boosted");
        }
    }

    /// @notice Global slope changes must equal sum of user slope changes at each endtime
    function invariant_slopeChangesConsistent() public view {
        uint256[] memory endtimes = handler.getEndtimes();
        address[] memory users = handler.getUsers();

        for (uint256 i = 0; i < endtimes.length; i++) {
            uint256 globalSlopeChange = delegation.getSlopeChange(address(0), endtimes[i]);
            uint256 sumUserSlopeChanges = 0;

            for (uint256 j = 0; j < users.length; j++) {
                sumUserSlopeChanges += delegation.getSlopeChange(users[j], endtimes[i]);
            }

            assertEq(globalSlopeChange, sumUserSlopeChanges, "Global slope change must equal sum of user slope changes");
        }
    }

    /// @notice Reward token balance must be >= tracked balance
    function invariant_rewardBalanceConsistent() public view {
        (uint128 trackedBalance1,) = delegation.getLastReward(address(rewardToken1));
        uint256 actualBalance1 = rewardToken1.balanceOf(address(delegation));
        assertGe(actualBalance1, trackedBalance1, "Actual balance must be >= tracked for token1");

        (uint128 trackedBalance2,) = delegation.getLastReward(address(rewardToken2));
        uint256 actualBalance2 = rewardToken2.balanceOf(address(delegation));
        assertGe(actualBalance2, trackedBalance2, "Actual balance must be >= tracked for token2");
    }

    /// @notice Claim index must never decrease
    function invariant_claimIndexMonotonicallyIncreases() public view {
        address[] memory users = handler.getUsers();
        for (uint256 i = 0; i < users.length; i++) {
            uint256 currentIndex = delegation.getClaimIndex(users[i], address(rewardToken1));
            uint256 previousIndex = handler.getPreviousClaimIndex(users[i], address(rewardToken1));
            assertGe(currentIndex, previousIndex, "Claim index must never decrease");
        }
    }
}
