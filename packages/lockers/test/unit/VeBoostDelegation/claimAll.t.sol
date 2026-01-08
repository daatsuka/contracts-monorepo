// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__claimAll is VeBoostDelegationTest {
    function test_ClaimsBothTokens() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 50 ether);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointRewards();

        vm.prank(alice);
        delegation.claimAll(alice, alice);

        assertTrue(rewardToken1.balanceOf(alice) > 0);
        assertTrue(rewardToken2.balanceOf(alice) > 0);
    }

    function test_SendsBothTokensToRecipient() external {
        _setupAliceBoost(1000 ether, _weeksFromNow(8));
        _fundRewards(100 ether, 50 ether);

        _warpToNextWeek();
        vm.warp(block.timestamp + 2 * DAY);
        delegation.checkpointRewards();

        vm.prank(alice);
        delegation.claimAll(alice, bob);

        assertTrue(rewardToken1.balanceOf(bob) > 0);
        assertTrue(rewardToken2.balanceOf(bob) > 0);
    }
}
