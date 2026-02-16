// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace} from "src/interfaces/IBoostMarketplace.sol";

contract BoostMarketplace__Governance is BaseMarketplaceTest {
    address public newOwner = makeAddr("newOwner");

    // --- transferOwnership ---

    function test_transferOwnership_RevertGiven_NotOwner() external {
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, seller));
        marketplace.transferOwnership(newOwner);
    }

    function test_transferOwnership_SetsPendingOwner() external {
        vm.prank(governance);
        marketplace.transferOwnership(newOwner);
        assertEq(marketplace.pendingOwner(), newOwner);
    }

    // --- acceptOwnership ---

    function test_acceptOwnership_RevertGiven_NotPendingOwner() external {
        vm.prank(governance);
        marketplace.transferOwnership(newOwner);

        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, seller));
        marketplace.acceptOwnership();
    }

    function test_acceptOwnership_TransfersOwnership() external {
        vm.prank(governance);
        marketplace.transferOwnership(newOwner);

        vm.prank(newOwner);
        marketplace.acceptOwnership();

        assertEq(marketplace.owner(), newOwner);
        assertEq(marketplace.pendingOwner(), address(0));
    }

    // --- setFee ---

    function test_setFee_RevertGiven_NotOwner() external {
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, seller));
        marketplace.setFee(200);
    }

    function test_setFee_UpdatesFee(uint256 newFee) external {
        newFee = bound(newFee, 0, 10000);
        vm.prank(governance);
        marketplace.setFee(newFee);
        assertEq(marketplace.feeBps(), newFee);
    }

    function test_setFee_RevertGiven_ExceedsMax() external {
        vm.prank(governance);
        vm.expectRevert(IBoostMarketplace.INVALID_FEE.selector);
        marketplace.setFee(10001);
    }

    // --- setFeeCollector ---

    function test_setFeeCollector_RevertGiven_NotOwner() external {
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, seller));
        marketplace.setFeeCollector(newOwner);
    }

    function test_setFeeCollector_UpdatesCollector() external {
        vm.prank(governance);
        marketplace.setFeeCollector(newOwner);
        assertEq(marketplace.feeCollector(), newOwner);
    }

    // --- setMinOrderAmount ---

    function test_setMinOrderAmount_RevertGiven_NotOwner() external {
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, seller));
        marketplace.setMinOrderAmount(2e18);
    }

    function test_setMinOrderAmount_UpdatesAmount(uint256 newAmount) external {
        vm.prank(governance);
        marketplace.setMinOrderAmount(newAmount);
        assertEq(marketplace.minOrderAmount(), newAmount);
    }

    // --- setMinFillAmount ---

    function test_setMinFillAmount_RevertGiven_NotOwner() external {
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, seller));
        marketplace.setMinFillAmount(0.2e18);
    }

    function test_setMinFillAmount_UpdatesAmount(uint256 newAmount) external {
        vm.prank(governance);
        marketplace.setMinFillAmount(newAmount);
        assertEq(marketplace.minFillAmount(), newAmount);
    }

    // --- setMaxDurationWeeks ---

    function test_setMaxDurationWeeks_RevertGiven_NotOwner() external {
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, seller));
        marketplace.setMaxDurationWeeks(104);
    }

    function test_setMaxDurationWeeks_UpdatesDuration(uint256 newDuration) external {
        newDuration = bound(newDuration, 0, 52);
        vm.prank(governance);
        marketplace.setMaxDurationWeeks(newDuration);
        assertEq(marketplace.maxDurationWeeks(), newDuration);
    }

    function test_setMaxDurationWeeks_RevertGiven_ExceedsRegistryMax() external {
        vm.prank(governance);
        vm.expectRevert(IBoostMarketplace.EXCEEDS_VL_BOOST_MAX_DURATION.selector);
        marketplace.setMaxDurationWeeks(53);
    }
}
