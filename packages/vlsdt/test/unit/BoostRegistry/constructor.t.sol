// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {MockVotingPower} from "test/mocks/MockVotingPower.sol";

contract BoostRegistry__Constructor is Test {
    MockVotingPower public votingPower;

    function setUp() public {
        votingPower = new MockVotingPower();
    }

    function test_RevertGiven_GovernanceIsZero() external {
        vm.expectRevert(IBoostRegistry.ZERO_ADDRESS.selector);
        new BoostRegistry(address(0), address(votingPower));
    }

    function test_RevertGiven_VotingPowerSourceIsZero() external {
        vm.expectRevert(IBoostRegistry.ZERO_ADDRESS.selector);
        new BoostRegistry(makeAddr("governance"), address(0));
    }

    function test_InitializesGovernanceCorrectly() external {
        address gov = makeAddr("governance");
        BoostRegistry registry = new BoostRegistry(gov, address(votingPower));

        assertEq(registry.governance(), gov);
    }

    function test_InitializesVotingPowerSourceCorrectly() external {
        address gov = makeAddr("governance");
        BoostRegistry registry = new BoostRegistry(gov, address(votingPower));

        assertEq(address(registry.votingPowerSource()), address(votingPower));
    }

    function test_InitializesPointsAtZero() external {
        address gov = makeAddr("governance");
        address user = makeAddr("user");
        BoostRegistry registry = new BoostRegistry(gov, address(votingPower));

        // New model uses Points, but delegatedOut/delegatedIn views return 0 initially
        assertEq(registry.delegatedOut(user), 0);
        assertEq(registry.delegatedIn(user), 0);
    }
}
