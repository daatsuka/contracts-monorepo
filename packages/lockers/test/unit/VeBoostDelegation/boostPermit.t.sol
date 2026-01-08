// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {VeBoostDelegation} from "src/common/VeBoostDelegation.sol";
import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__boostPermit is VeBoostDelegationTest {
    function test_CallsPermitWithCorrectParameters() external {
        uint256 amount = 1000 ether;
        veBoost.setDelegableBalance(alice, amount);
        uint256 endtime = _weeksFromNow(8);
        uint256 deadline = block.timestamp + 1 hours;
        uint8 v = 27;
        bytes32 r = bytes32(uint256(1));
        bytes32 s = bytes32(uint256(2));

        vm.prank(alice);
        delegation.boostPermit(amount, endtime, alice, deadline, v, r, s);

        assertEq(veBoost.getPermitCallsCount(), 1);
        (
            address permitOwner,
            address spender,
            uint256 value,
            uint256 permitDeadline,
            uint8 permitV,
            bytes32 permitR,
            bytes32 permitS
        ) = veBoost.permitCalls(0);

        assertEq(permitOwner, alice);
        assertEq(spender, address(delegation));
        assertEq(value, amount);
        assertEq(permitDeadline, deadline);
        assertEq(permitV, v);
        assertEq(permitR, r);
        assertEq(permitS, s);
    }

    function test_CallsBoostAfterPermit() external {
        uint256 amount = 1000 ether;
        veBoost.setDelegableBalance(alice, amount);
        uint256 endtime = _weeksFromNow(8);

        vm.prank(alice);
        delegation.boostPermit(amount, endtime, bob, block.timestamp + 1 hours, 27, bytes32(0), bytes32(0));

        // Verify boost was called
        assertEq(veBoost.getBoostCallsCount(), 1);
        assertTrue(delegation.balanceOf(bob) > 0);
    }

    function test_RevertsIfBoostValidationFails() external {
        veBoost.setDelegableBalance(alice, 1000 ether);
        uint256 endtime = _weeksFromNow(8) + 1; // Not week aligned

        vm.prank(alice);
        vm.expectRevert(VeBoostDelegation.NOT_WEEK_ALIGNED.selector);
        delegation.boostPermit(1000 ether, endtime, alice, block.timestamp + 1 hours, 27, bytes32(0), bytes32(0));
    }
}
