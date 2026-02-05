// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {MockVotingPower} from "test/mocks/MockVotingPower.sol";

contract BoostRegistry__Governance is Test {
    BoostRegistry public registry;
    MockVotingPower public votingPower;
    MockVotingPower public newVotingPower;

    address public governance = makeAddr("governance");
    address public newGovernance = makeAddr("newGovernance");
    address public stranger = makeAddr("stranger");

    function setUp() public {
        votingPower = new MockVotingPower();
        newVotingPower = new MockVotingPower();
        registry = new BoostRegistry(governance, address(votingPower));
    }

    // --- transferGovernance tests ---

    function test_TransferGovernance_OnlyCallableByGovernance() external {
        vm.prank(stranger);
        vm.expectRevert(IBoostRegistry.AUTH_GOVERNANCE_ONLY.selector);
        registry.transferGovernance(newGovernance);
    }

    function test_TransferGovernance_SetsFutureGovernance() external {
        vm.prank(governance);
        registry.transferGovernance(newGovernance);

        assertEq(registry.futureGovernance(), newGovernance);
        assertEq(registry.governance(), governance); // Not changed yet
    }

    // --- acceptGovernance tests ---

    function test_AcceptGovernance_OnlyCallableByFutureGovernance() external {
        vm.prank(governance);
        registry.transferGovernance(newGovernance);

        vm.prank(stranger);
        vm.expectRevert(IBoostRegistry.AUTH_GOVERNANCE_ONLY.selector);
        registry.acceptGovernance();
    }

    function test_AcceptGovernance_TransfersGovernance() external {
        vm.prank(governance);
        registry.transferGovernance(newGovernance);

        vm.prank(newGovernance);
        registry.acceptGovernance();

        assertEq(registry.governance(), newGovernance);
        assertEq(registry.futureGovernance(), address(0));
    }

    function test_AcceptGovernance_OldGovernanceCannotCallAfterTransfer() external {
        vm.prank(governance);
        registry.transferGovernance(newGovernance);

        vm.prank(newGovernance);
        registry.acceptGovernance();

        // Old governance should not be able to call governance functions
        vm.prank(governance);
        vm.expectRevert(IBoostRegistry.AUTH_GOVERNANCE_ONLY.selector);
        registry.transferGovernance(stranger);
    }

    // --- setVotingPowerSource tests ---

    function test_SetVotingPowerSource_OnlyCallableByGovernance() external {
        vm.prank(stranger);
        vm.expectRevert(IBoostRegistry.AUTH_GOVERNANCE_ONLY.selector);
        registry.setVotingPowerSource(address(newVotingPower));
    }

    function test_SetVotingPowerSource_RevertsOnZeroAddress() external {
        vm.prank(governance);
        vm.expectRevert(IBoostRegistry.ZERO_ADDRESS.selector);
        registry.setVotingPowerSource(address(0));
    }

    function test_SetVotingPowerSource_UpdatesVotingPowerSource() external {
        vm.prank(governance);
        registry.setVotingPowerSource(address(newVotingPower));

        assertEq(address(registry.votingPowerSource()), address(newVotingPower));
    }

    function test_SetVotingPowerSource_AffectsDelegableBalance() external {
        address user = makeAddr("user");

        // Set voting power on old source
        votingPower.setVotingPower(user, 1000e18);
        assertEq(registry.delegableBalance(user), 1000e18);

        // Update to new source with different balance
        newVotingPower.setVotingPower(user, 500e18);
        vm.prank(governance);
        registry.setVotingPowerSource(address(newVotingPower));

        assertEq(registry.delegableBalance(user), 500e18);
    }
}
