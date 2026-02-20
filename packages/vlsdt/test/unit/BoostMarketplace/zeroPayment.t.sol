// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, BuyOffer} from "src/interfaces/IBoostMarketplace.sol";

/// @notice Tests that zero-payment orders/fills revert.
/// @dev Payment = amount * pricePerWeek * effectiveDuration / WEEK / 1e18 can truncate to 0
///      for small values, allowing free boost delegations.
contract BoostMarketplace__ZeroPayment is BaseMarketplaceTest {
    function test_RevertGiven_CreateOfferZeroEscrow() external {
        vm.prank(governance);
        marketplace.setMinOrderAmount(1);

        // amount=1, pricePerWeek=1, duration=1 → worst-case escrow truncates to 0
        _setupBuyer(buyer, 1e18); // enough for approval
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_PAYMENT.selector);
        marketplace.createOffer(1, 1, 1, address(paymentToken), block.timestamp + 7 days, address(0));
    }

    function test_RevertGiven_FillListingZeroPayment() external {
        vm.prank(governance);
        marketplace.setMinOrderAmount(1);
        vm.prank(governance);
        marketplace.setMinFillAmount(1);

        // Create listing with tiny price: amount=1e18, pricePerWeek=1
        _setupSeller(seller, 1e18);
        vm.prank(seller);
        uint256 listingId = marketplace.createListing(1e18, 1, 1, address(paymentToken), 0);

        // Fill with amount=1 → payment = 1*1*effectiveDuration/WEEK/1e18 = 0
        _setupBuyer(buyer, 1e18);
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_PAYMENT.selector);
        marketplace.fillListing(listingId, 1, 1, type(uint256).max, address(0));
    }

    function test_RevertGiven_AcceptOfferZeroPayment() external {
        vm.prank(governance);
        marketplace.setMinOrderAmount(1);
        vm.prank(governance);
        marketplace.setMinFillAmount(1);

        // Create offer with amount=1e18, pricePerWeek=1, duration=1
        // Worst-case escrow = 1e18 * 1 * (WEEK + WEEK - 1) / WEEK / 1e18 = 1 (just barely non-zero)
        uint256 escrow = _worstCaseEscrow(1e18, 1, 1);
        _setupBuyer(buyer, escrow);
        vm.prank(buyer);
        uint256 offerId =
            marketplace.createOffer(1e18, 1, 1, address(paymentToken), block.timestamp + 7 days, address(0));

        // Accept with fillAmount=1 → payment = 1*1*effectiveDuration/WEEK/1e18 = 0
        _setupSeller(seller, 1);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.ZERO_PAYMENT.selector);
        marketplace.acceptOffer(offerId, 1, 0);
    }

    function test_RevertGiven_UpdateOfferZeroPayment() external {
        vm.prank(governance);
        marketplace.setMinOrderAmount(1);

        // Create a valid offer
        uint256 amount = 1e18;
        uint256 price = 100e6;
        uint256 duration = 1;
        uint256 escrow = _worstCaseEscrow(amount, price, duration);
        _setupBuyer(buyer, escrow);
        vm.prank(buyer);
        uint256 offerId = marketplace.createOffer(
            amount, price, duration, address(paymentToken), block.timestamp + 7 days, address(0)
        );

        // Update to a tiny price that truncates to zero
        // newAmount=1, newPrice=1, duration=1 → worstCaseEscrow = 1*1*(WEEK+WEEK-1)/WEEK/1e18 = 0
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_PAYMENT.selector);
        marketplace.updateOffer(offerId, 1, 1);
    }
}
