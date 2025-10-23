// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity ^0.8.19;

import "forge-std/src/Test.sol";
import {AllMight} from "../src/AllMight.sol";
import {CommandBuilder} from "weiroll/CommandBuilder.sol";

contract AllMightTest is Test {
    using CommandBuilder for bytes[];

    AllMight public allMight;
    address public governance = address(0x1);
    address public executor = address(0x2);

    event GovernanceProposed(address indexed newGovernance);
    event GovernanceChanged(address indexed newGovernance);
    event AddressAllowed(address indexed allowed);
    event AddressDisallowed(address indexed disallowed);
    event PlanExecuted(address indexed executor, uint256 commandsCount);

    function setUp() public {
        vm.prank(governance);
        allMight = new AllMight(governance);
    }

    function testConstructor() public {
        assertEq(allMight.governance(), governance);
        assertTrue(allMight.isAllowed(governance));
    }

    function testAllowAddress() public {
        vm.expectEmit(true, false, false, false);
        emit AddressAllowed(executor);

        vm.prank(governance);
        allMight.allowAddress(executor);

        assertTrue(allMight.isAllowed(executor));
    }

    function testDisallowAddress() public {
        vm.prank(governance);
        allMight.allowAddress(executor);
        assertTrue(allMight.isAllowed(executor));

        vm.expectEmit(true, false, false, false);
        emit AddressDisallowed(executor);

        vm.prank(governance);
        allMight.disallowAddress(executor);

        assertFalse(allMight.isAllowed(executor));
    }

    function testTransferGovernance() public {
        address newGovernance = address(0x3);

        vm.expectEmit(true, false, false, false);
        emit GovernanceProposed(newGovernance);

        vm.prank(governance);
        allMight.transferGovernance(newGovernance);

        assertEq(allMight.futureGovernance(), newGovernance);
        assertEq(allMight.governance(), governance); // Should not change yet
    }

    function testAcceptGovernance() public {
        address newGovernance = address(0x3);

        vm.prank(governance);
        allMight.transferGovernance(newGovernance);

        vm.expectEmit(true, false, false, false);
        emit GovernanceChanged(newGovernance);

        vm.prank(newGovernance);
        allMight.acceptGovernance();

        assertEq(allMight.governance(), newGovernance);
    }

    function testOnlyGovernanceModifier() public {
        vm.expectRevert(AllMight.GOVERNANCE.selector);
        allMight.allowAddress(executor);
    }

    function testOnlyAllowedModifier() public {
        bytes32[] memory commands = new bytes32[](0);
        bytes[] memory state = new bytes[](0);

        vm.expectRevert(AllMight.NOT_ALLOWED.selector);
        allMight.execute(commands, state);
    }

    function testWithdrawETH() public {
        // Send some ETH to the contract
        vm.deal(address(allMight), 1 ether);
        assertEq(address(allMight).balance, 1 ether);

        address recipient = address(0x4);
        uint256 recipientBalanceBefore = recipient.balance;

        address[] memory tokens = new address[](1);
        tokens[0] = address(0); // ETH

        uint256[] memory amounts = new uint256[](1);
        amounts[0] = 0.5 ether;

        vm.prank(governance);
        allMight.withdraw(tokens, amounts, recipient);

        assertEq(address(allMight).balance, 0.5 ether);
        assertEq(recipient.balance, recipientBalanceBefore + 0.5 ether);
    }

    function testWithdrawWrongLength() public {
        address[] memory tokens = new address[](1);
        tokens[0] = address(0);

        uint256[] memory amounts = new uint256[](2);
        amounts[0] = 0.5 ether;
        amounts[1] = 0.5 ether;

        vm.expectRevert(AllMight.WRONG_LENGTH.selector);
        vm.prank(governance);
        allMight.withdraw(tokens, amounts, address(0x4));
    }

    function testBalance() public {
        assertEq(address(allMight).balance, 0);

        vm.deal(address(allMight), 1 ether);
        assertEq(address(allMight).balance, 1 ether);
    }

    function testReceiveETH() public {
        uint256 balanceBefore = address(allMight).balance;
        
        (bool success,) = address(allMight).call{value: 1 ether}("");
        assertTrue(success);
        
        assertEq(address(allMight).balance, balanceBefore + 1 ether);
    }

    function testPlanCallOnlySelf() public {
        vm.expectRevert(AllMight.ONLY_SELF.selector);
        allMight.planCall(address(0x5), 0, "");
    }

    function testPlanStaticCallOnlySelf() public {
        vm.expectRevert(AllMight.ONLY_SELF.selector);
        allMight.planStaticCall(address(0x5), "");
    }

    function testPlanDelegateCallOnlySelf() public {
        vm.expectRevert(AllMight.ONLY_SELF.selector);
        allMight.planDelegateCall(address(0x5), "");
    }
}
