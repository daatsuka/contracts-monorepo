// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__totalSupply is VeBoostDelegationTest {
    function test_ReturnsZeroInitially() external view {
        assertEq(delegation.totalSupply(), 0);
    }

    function test_IncreasesAfterBoost() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        assertTrue(delegation.totalSupply() > 0);
    }

    function test_EqualsSumOfAllBalances() external {
        veBoost.setDelegableBalance(alice, 1000 ether);
        veBoost.setDelegableBalance(bob, 500 ether);
        uint256 endtime = _weeksFromNow(8);

        vm.prank(alice);
        delegation.boost(1000 ether, endtime, alice);

        vm.prank(bob);
        delegation.boost(500 ether, endtime, bob);

        uint256 total = delegation.totalSupply();
        uint256 sumBalances = delegation.balanceOf(alice) + delegation.balanceOf(bob);

        assertEq(total, sumBalances);
    }

    function test_DecaysOverTime() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));

        uint256 supplyNow = delegation.totalSupply();

        vm.warp(block.timestamp + 2 * WEEK);
        uint256 supplyLater = delegation.totalSupply();

        assertTrue(supplyNow > supplyLater);
    }

    function test_ReturnsZeroWhenAllBoostsExpired() external {
        uint256 endtime = _weeksFromNow(4);
        _setupAliceBoost(1000 ether, endtime);

        vm.warp(endtime + 1);

        assertEq(delegation.totalSupply(), 0);
    }

    function test_TracksMultipleUsersCorrectly() external {
        veBoost.setDelegableBalance(alice, 1000 ether);
        veBoost.setDelegableBalance(bob, 1000 ether);

        vm.prank(alice);
        delegation.boost(1000 ether, _weeksFromNow(4), alice);

        vm.prank(bob);
        delegation.boost(1000 ether, _weeksFromNow(8), bob);

        // After alice's boost expires
        vm.warp(_weeksFromNow(4) + 1);

        uint256 total = delegation.totalSupply();
        uint256 bobBalance = delegation.balanceOf(bob);

        // Total should only reflect bob's remaining boost
        assertEq(total, bobBalance);
    }
}
