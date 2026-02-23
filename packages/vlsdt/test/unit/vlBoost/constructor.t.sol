// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {vlBoost} from "src/vlBoost.sol";
import {IvlBoost} from "src/interfaces/IvlBoost.sol";
import {MockVotingPower} from "test/mocks/MockVotingPower.sol";

contract vlBoost__Constructor is Test {
    MockVotingPower public votingPower;

    function setUp() public {
        votingPower = new MockVotingPower();
    }

    function test_RevertGiven_VlSDTIsZero() external {
        vm.expectRevert(IvlBoost.ZERO_ADDRESS.selector);
        new vlBoost(address(0));
    }

    function test_InitializesVlSDTCorrectly() external {
        vlBoost registry = new vlBoost(address(votingPower));

        assertEq(address(registry.vlSDT()), address(votingPower));
    }

    function test_InitializesPointsAtZero() external {
        address user = makeAddr("user");
        vlBoost registry = new vlBoost(address(votingPower));

        // New model uses Points, but delegatedOut/delegatedIn views return 0 initially
        assertEq(registry.delegatedOut(user), 0);
        assertEq(registry.delegatedIn(user), 0);
    }
}
