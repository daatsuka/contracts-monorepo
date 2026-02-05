// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {MockVotingPower} from "test/mocks/MockVotingPower.sol";

contract BoostRegistry__Operator is Test {
    BoostRegistry public registry;
    MockVotingPower public votingPower;

    address public governance = makeAddr("governance");
    address public user = makeAddr("user");
    address public operator = makeAddr("operator");

    function setUp() public {
        votingPower = new MockVotingPower();
        registry = new BoostRegistry(governance, address(votingPower));
    }

    function test_RevertGiven_OperatorIsZeroAddress() external {
        vm.prank(user);
        vm.expectRevert(IBoostRegistry.ZERO_ADDRESS.selector);
        registry.setOperator(address(0), true);
    }

    function test_SetsOperatorApprovalCorrectly() external {
        vm.prank(user);
        registry.setOperator(operator, true);

        assertTrue(registry.isOperator(user, operator));
    }

    function test_EmitsOperatorSetEvent() external {
        vm.prank(user);
        vm.expectEmit(true, true, false, true);
        emit IBoostRegistry.OperatorSet(user, operator, true);
        registry.setOperator(operator, true);
    }

    function test_IsOperatorReturnsFalseWhenNotApproved() external view {
        assertFalse(registry.isOperator(user, operator));
    }

    function test_CanRevokeOperatorApproval() external {
        // First approve
        vm.prank(user);
        registry.setOperator(operator, true);
        assertTrue(registry.isOperator(user, operator));

        // Then revoke
        vm.prank(user);
        registry.setOperator(operator, false);
        assertFalse(registry.isOperator(user, operator));
    }

    function test_OperatorApprovalIsPerUser() external {
        address user2 = makeAddr("user2");

        // User1 approves operator
        vm.prank(user);
        registry.setOperator(operator, true);

        // User2 has not approved operator
        assertTrue(registry.isOperator(user, operator));
        assertFalse(registry.isOperator(user2, operator));
    }
}
