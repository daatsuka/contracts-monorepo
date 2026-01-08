// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {MockERC20} from "forge-std/src/mocks/MockERC20.sol";
import {VeBoostDelegationHarness} from "./utils/VeBoostDelegationHarness.sol";
import {MockVeBoost} from "./utils/MockVeBoost.sol";

contract VeBoostDelegation__constructor is Test {
    function test_InitializesImmutablesCorrectly() external {
        address lockerProxy = makeAddr("lockerProxy");
        MockVeBoost veBoost = new MockVeBoost();
        MockERC20 rewardToken1 = new MockERC20();
        rewardToken1.initialize("R1", "R1", 18);
        MockERC20 rewardToken2 = new MockERC20();
        rewardToken2.initialize("R2", "R2", 18);
        uint256 startTimestamp = block.timestamp;

        VeBoostDelegationHarness delegation = new VeBoostDelegationHarness(
            lockerProxy,
            address(veBoost),
            address(rewardToken1),
            address(rewardToken2),
            "Test Delegation",
            "TEST",
            startTimestamp
        );

        assertEq(delegation.lockerProxy(), lockerProxy);
        assertEq(delegation.veBoost(), address(veBoost));
        assertEq(delegation.rewardToken1(), address(rewardToken1));
        assertEq(delegation.rewardToken2(), address(rewardToken2));
        assertEq(delegation.name(), "Test Delegation");
        assertEq(delegation.symbol(), "TEST");
        assertEq(delegation.decimals(), 18);
    }

    function test_InitializesGlobalBoostPoint() external {
        VeBoostDelegationHarness delegation = _deployDelegation();

        (uint112 bias, uint112 slope, uint32 ts) = delegation.getBoost(address(0));
        assertEq(bias, 0);
        assertEq(slope, 0);
        assertEq(ts, uint32(block.timestamp));
    }

    function test_InitializesLastRewardsForBothTokens() external {
        uint256 startTimestamp = block.timestamp + 1000;
        VeBoostDelegationHarness delegation = _deployDelegationWithStart(startTimestamp);

        (uint128 balance1, uint128 timestamp1) = delegation.getLastReward(delegation.rewardToken1());
        (uint128 balance2, uint128 timestamp2) = delegation.getLastReward(delegation.rewardToken2());

        assertEq(balance1, 0);
        assertEq(timestamp1, startTimestamp);
        assertEq(balance2, 0);
        assertEq(timestamp2, startTimestamp);
    }

    function test_SetsOwnerToMsgSender() external {
        address deployer = makeAddr("deployer");
        MockERC20 r1 = new MockERC20();
        r1.initialize("R1", "R1", 18);
        MockERC20 r2 = new MockERC20();
        r2.initialize("R2", "R2", 18);
        MockVeBoost veBoost = new MockVeBoost();

        vm.prank(deployer);
        VeBoostDelegationHarness delegation = new VeBoostDelegationHarness(
            makeAddr("lockerProxy"),
            address(veBoost),
            address(r1),
            address(r2),
            "Test",
            "TST",
            block.timestamp
        );

        assertEq(delegation.owner(), deployer);
    }

    function test_SetsDefaultMinBoostDuration() external {
        VeBoostDelegationHarness delegation = _deployDelegation();
        uint256 WEEK = 86400 * 7;
        assertEq(delegation.minBoostDuration(), 4 * WEEK);
    }

    // Helper
    function _deployDelegation() internal returns (VeBoostDelegationHarness) {
        return _deployDelegationWithStart(block.timestamp);
    }

    function _deployDelegationWithStart(uint256 start) internal returns (VeBoostDelegationHarness) {
        MockERC20 r1 = new MockERC20();
        r1.initialize("R1", "R1", 18);
        MockERC20 r2 = new MockERC20();
        r2.initialize("R2", "R2", 18);
        return new VeBoostDelegationHarness(
            makeAddr("lockerProxy"),
            address(new MockVeBoost()),
            address(r1),
            address(r2),
            "Test",
            "TST",
            start
        );
    }
}
