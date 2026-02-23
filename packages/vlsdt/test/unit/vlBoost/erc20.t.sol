// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {vlBoost} from "src/vlBoost.sol";
import {IvlBoost} from "src/interfaces/IvlBoost.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockVotingPower} from "test/mocks/MockVotingPower.sol";

contract vlBoost__ERC20 is Test {
    vlBoost public registry;
    MockVotingPower public votingPower;

    address public delegator = makeAddr("delegator");
    address public recipient = makeAddr("recipient");

    uint256 public constant WEEK = 7 days;

    function setUp() public {
        votingPower = new MockVotingPower();
        registry = new vlBoost(address(votingPower));

        votingPower.setVotingPower(delegator, 1000e18);
        votingPower.setTotalSupply(10_000e18);

        vm.warp((block.timestamp / WEEK) * WEEK);
    }

    // --- Metadata ---

    function test_Name() external view {
        assertEq(registry.name(), "Vote-Locked SDT Boost");
    }

    function test_Symbol() external view {
        assertEq(registry.symbol(), "vlBoost");
    }

    function test_Decimals() external view {
        assertEq(registry.decimals(), 18);
    }

    // --- Non-transferable ---

    function test_TransferReverts() external {
        vm.expectRevert(IvlBoost.NON_TRANSFERABLE.selector);
        registry.transfer(recipient, 1);
    }

    function test_TransferFromReverts() external {
        vm.expectRevert(IvlBoost.NON_TRANSFERABLE.selector);
        registry.transferFrom(delegator, recipient, 1);
    }

    function test_ApproveReverts() external {
        vm.expectRevert(IvlBoost.NON_TRANSFERABLE.selector);
        registry.approve(recipient, 1);
    }

    // --- balanceOf reflects delegations ---

    function test_BalanceOfEqualsVotingPowerWithNoDelegations() external view {
        assertEq(registry.balanceOf(delegator), 1000e18);
    }

    function test_BalanceOfDecreasesAfterDelegatingOut() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 300e18, endtime, recipient);

        assertEq(registry.balanceOf(delegator), 700e18);
    }

    function test_BalanceOfIncreasesForRecipient() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 300e18, endtime, recipient);

        assertEq(registry.balanceOf(recipient), 300e18);
    }

    function test_BalanceOfRestoresAfterExpiry() external {
        uint256 endtime = block.timestamp + 2 * WEEK;
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;

        vm.prank(delegator);
        registry.boost(delegator, 300e18, endtime, recipient);

        vm.warp(alignedEndtime);
        assertEq(registry.balanceOf(delegator), 1000e18);
        assertEq(registry.balanceOf(recipient), 0);
    }

    // --- Transfer events on boost ---

    function test_BoostEmitsTransferEvents() external {
        uint256 endtime = block.timestamp + 2 * WEEK;

        vm.prank(delegator);
        vm.expectEmit(true, true, true, true);
        emit IERC20.Transfer(delegator, address(0), 100e18);
        vm.expectEmit(true, true, true, true);
        emit IERC20.Transfer(address(0), recipient, 100e18);
        registry.boost(delegator, 100e18, endtime, recipient);
    }

    // --- totalSupply ---

    function test_TotalSupplyMatchesVlSDT() external view {
        assertEq(registry.totalSupply(), 10_000e18);
    }

    function test_TotalSupplyUpdatesWhenVlSDTChanges() external {
        votingPower.setTotalSupply(50_000e18);
        assertEq(registry.totalSupply(), 50_000e18);
    }

    // --- allowance ---

    function test_AllowanceAlwaysZero() external view {
        assertEq(registry.allowance(delegator, recipient), 0);
    }
}
