// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {VeBoostDelegation} from "src/common/VeBoostDelegation.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__setMinBoostDuration is VeBoostDelegationTest {
    event MinBoostDurationSet(uint256 _duration);

    function test_RevertsIfCallerIsNotOwner() external {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        delegation.setMinBoostDuration(2 * WEEK);
    }

    function test_SetsMinBoostDurationToGivenValue() external {
        uint256 newDuration = 8 * WEEK;

        vm.prank(owner);
        delegation.setMinBoostDuration(newDuration);

        assertEq(delegation.minBoostDuration(), newDuration);
    }

    function test_AllowsZeroDuration() external {
        vm.prank(owner);
        delegation.setMinBoostDuration(0);

        assertEq(delegation.minBoostDuration(), 0);
    }

    function test_EmitsMinBoostDurationSetEvent() external {
        uint256 newDuration = 6 * WEEK;

        vm.prank(owner);
        vm.expectEmit(true, true, true, true);
        emit MinBoostDurationSet(newDuration);
        delegation.setMinBoostDuration(newDuration);
    }
}
