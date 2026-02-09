// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace} from "src/interfaces/IBoostMarketplace.sol";

contract BoostMarketplace__Governance is BaseMarketplaceTest {
    address public newGovernance = makeAddr("newGovernance");

    // --- transferGovernance ---

    function test_transferGovernance_RevertGiven_NotGovernance() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.AUTH_GOVERNANCE_ONLY.selector);
        marketplace.transferGovernance(newGovernance);
    }

    function test_transferGovernance_SetsFutureGovernance() external {
        vm.prank(governance);
        marketplace.transferGovernance(newGovernance);
        assertEq(marketplace.futureGovernance(), newGovernance);
    }

    // --- acceptGovernance ---

    function test_acceptGovernance_RevertGiven_NotFutureGovernance() external {
        vm.prank(governance);
        marketplace.transferGovernance(newGovernance);

        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.AUTH_GOVERNANCE_ONLY.selector);
        marketplace.acceptGovernance();
    }

    function test_acceptGovernance_TransfersGovernance() external {
        vm.prank(governance);
        marketplace.transferGovernance(newGovernance);

        vm.prank(newGovernance);
        marketplace.acceptGovernance();

        assertEq(marketplace.governance(), newGovernance);
        assertEq(marketplace.futureGovernance(), address(0));
    }

    // --- setFee ---

    function test_setFee_RevertGiven_NotGovernance() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.AUTH_GOVERNANCE_ONLY.selector);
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

    function test_setFeeCollector_RevertGiven_NotGovernance() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.AUTH_GOVERNANCE_ONLY.selector);
        marketplace.setFeeCollector(newGovernance);
    }

    function test_setFeeCollector_UpdatesCollector() external {
        vm.prank(governance);
        marketplace.setFeeCollector(newGovernance);
        assertEq(marketplace.feeCollector(), newGovernance);
    }

    // --- setMinOrderAmount ---

    function test_setMinOrderAmount_RevertGiven_NotGovernance() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.AUTH_GOVERNANCE_ONLY.selector);
        marketplace.setMinOrderAmount(2e18);
    }

    function test_setMinOrderAmount_UpdatesAmount(uint256 newAmount) external {
        vm.prank(governance);
        marketplace.setMinOrderAmount(newAmount);
        assertEq(marketplace.minOrderAmount(), newAmount);
    }

    // --- setMinFillAmount ---

    function test_setMinFillAmount_RevertGiven_NotGovernance() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.AUTH_GOVERNANCE_ONLY.selector);
        marketplace.setMinFillAmount(0.2e18);
    }

    function test_setMinFillAmount_UpdatesAmount(uint256 newAmount) external {
        vm.prank(governance);
        marketplace.setMinFillAmount(newAmount);
        assertEq(marketplace.minFillAmount(), newAmount);
    }

    // --- setMaxDurationWeeks ---

    function test_setMaxDurationWeeks_RevertGiven_NotGovernance() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.AUTH_GOVERNANCE_ONLY.selector);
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
        vm.expectRevert(IBoostMarketplace.EXCEEDS_REGISTRY_MAX_DURATION.selector);
        marketplace.setMaxDurationWeeks(53);
    }

    // --- setAllowedToken ---

    function test_setAllowedToken_RevertGiven_NotGovernance() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.AUTH_GOVERNANCE_ONLY.selector);
        marketplace.setAllowedToken(address(paymentToken), false);
    }

    function test_setAllowedToken_UpdatesAllowance() external {
        address newToken = makeAddr("newToken");

        vm.prank(governance);
        marketplace.setAllowedToken(newToken, true);
        assertTrue(marketplace.allowedTokens(newToken));

        vm.prank(governance);
        marketplace.setAllowedToken(newToken, false);
        assertFalse(marketplace.allowedTokens(newToken));
    }
}
