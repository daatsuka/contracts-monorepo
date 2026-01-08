// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "./utils/VeBoostDelegationTest.sol";

contract VeBoostDelegation__checkpointRewards is VeBoostDelegationTest {
    function test_CheckpointsBothTokens() external {
        _fundRewards(100 ether, 50 ether);
        vm.warp(startTimestamp + 2 * DAY);

        delegation.checkpointRewards();

        (uint128 balance1,) = delegation.getLastReward(address(rewardToken1));
        (uint128 balance2,) = delegation.getLastReward(address(rewardToken2));

        assertEq(balance1, 100 ether);
        assertEq(balance2, 50 ether);
    }
}
