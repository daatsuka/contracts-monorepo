// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {VeBoostDelegation} from "src/common/VeBoostDelegation.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__migrateDirectDelegator is VeBoostDelegationTest {
    event DirectDelegatorMigrated(address indexed _user, uint256 _amount, uint256 _endtime);

    function test_RevertsIfCallerIsNotOwner() external {
        uint256 endtime = _weeksFromNow(8);

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        delegation.migrateDirectDelegator(bob, 1000 ether, endtime);
    }

    function test_RevertsIfUserIsZeroAddress() external {
        uint256 endtime = _weeksFromNow(8);

        vm.prank(owner);
        vm.expectRevert(VeBoostDelegation.ZERO_ADDRESS.selector);
        delegation.migrateDirectDelegator(address(0), 1000 ether, endtime);
    }

    function test_RevertsIfUserAlreadyMigrated() external {
        uint256 endtime = _weeksFromNow(8);

        vm.startPrank(owner);
        delegation.migrateDirectDelegator(alice, 1000 ether, endtime);

        vm.expectRevert(VeBoostDelegation.ALREADY_MIGRATED.selector);
        delegation.migrateDirectDelegator(alice, 500 ether, endtime);
        vm.stopPrank();
    }

    function test_RevertsIfAmountIsZero() external {
        uint256 endtime = _weeksFromNow(8);

        vm.prank(owner);
        vm.expectRevert(VeBoostDelegation.TOO_LOW.selector);
        delegation.migrateDirectDelegator(alice, 0, endtime);
    }

    function test_RevertsIfEndtimeNotInFuture() external {
        uint256 endtime = block.timestamp; // Current time, not future

        vm.prank(owner);
        vm.expectRevert(VeBoostDelegation.TOO_LOW.selector);
        delegation.migrateDirectDelegator(alice, 1000 ether, endtime);
    }

    function test_RevertsIfEndtimeInPast() external {
        // Warp to a future time to ensure we can calculate a past week
        vm.warp(block.timestamp + 10 * WEEK);
        uint256 endtime = ((block.timestamp / WEEK) - 1) * WEEK; // Past week

        vm.prank(owner);
        vm.expectRevert(VeBoostDelegation.TOO_LOW.selector);
        delegation.migrateDirectDelegator(alice, 1000 ether, endtime);
    }

    function test_RevertsIfEndtimeNotWeekAligned() external {
        uint256 endtime = _weeksFromNow(8) + 100;

        vm.prank(owner);
        vm.expectRevert(VeBoostDelegation.NOT_WEEK_ALIGNED.selector);
        delegation.migrateDirectDelegator(alice, 1000 ether, endtime);
    }

    function test_SetsMigratedFlagToTrue() external {
        uint256 endtime = _weeksFromNow(8);

        assertFalse(delegation.migrated(alice));

        vm.prank(owner);
        delegation.migrateDirectDelegator(alice, 1000 ether, endtime);

        assertTrue(delegation.migrated(alice));
    }

    function test_UpdatesUserBoostPoint() external {
        uint256 amount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);

        vm.prank(owner);
        delegation.migrateDirectDelegator(alice, amount, endtime);

        (uint112 bias, uint112 slope, uint32 ts) = delegation.getBoost(alice);
        assertTrue(bias > 0);
        assertTrue(slope > 0);
    }

    function test_UpdatesGlobalBoostPoint() external {
        uint256 amount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);

        vm.prank(owner);
        delegation.migrateDirectDelegator(alice, amount, endtime);

        (uint112 bias, uint112 slope,) = delegation.getBoost(address(0));
        assertTrue(bias > 0);
        assertTrue(slope > 0);
    }

    function test_InitializesClaimIndex() external {
        uint256 endtime = _weeksFromNow(8);

        vm.prank(owner);
        delegation.migrateDirectDelegator(alice, 1000 ether, endtime);

        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;
        assertEq(delegation.getClaimIndex(alice, address(rewardToken1)), currentWeek);
        assertEq(delegation.getClaimIndex(alice, address(rewardToken2)), currentWeek);
    }

    function test_EmitsDirectDelegatorMigratedEvent() external {
        uint256 amount = 1000 ether;
        uint256 endtime = _weeksFromNow(8);

        vm.prank(owner);
        vm.expectEmit(true, true, true, true);
        emit DirectDelegatorMigrated(alice, amount, endtime);
        delegation.migrateDirectDelegator(alice, amount, endtime);
    }

    function test_DoesNotEmitBoostEvent() external {
        uint256 endtime = _weeksFromNow(8);

        // Record logs
        vm.recordLogs();

        vm.prank(owner);
        delegation.migrateDirectDelegator(alice, 1000 ether, endtime);

        // Check no Boost event was emitted
        Vm.Log[] memory logs = vm.getRecordedLogs();
        bytes32 boostEventSig = keccak256("Boost(address,address,uint256,uint256)");

        for (uint256 i = 0; i < logs.length; i++) {
            assertTrue(logs[i].topics[0] != boostEventSig, "Boost event should not be emitted");
        }
    }

    function test_DoesNotCallVeBoost() external {
        uint256 endtime = _weeksFromNow(8);

        vm.prank(owner);
        delegation.migrateDirectDelegator(alice, 1000 ether, endtime);

        // VeBoost.boost should NOT be called for migration
        assertEq(veBoost.getBoostCallsCount(), 0);
    }

    function test_AllowsMigratingMultipleDifferentUsers() external {
        uint256 endtime = _weeksFromNow(8);

        vm.startPrank(owner);
        delegation.migrateDirectDelegator(alice, 1000 ether, endtime);
        delegation.migrateDirectDelegator(bob, 500 ether, endtime);
        vm.stopPrank();

        assertTrue(delegation.migrated(alice));
        assertTrue(delegation.migrated(bob));
        assertTrue(delegation.balanceOf(alice) > 0);
        assertTrue(delegation.balanceOf(bob) > 0);
    }

    function test_DoesNotRequireMinBoostDuration() external {
        // Migration should work even with endtime < currentWeek + minBoostDuration
        // as long as endtime > block.timestamp and week-aligned
        uint256 endtime = _weeksFromNow(1); // Only 1 week, less than 4 week minimum

        vm.prank(owner);
        delegation.migrateDirectDelegator(alice, 1000 ether, endtime);

        assertTrue(delegation.balanceOf(alice) > 0);
    }
}
