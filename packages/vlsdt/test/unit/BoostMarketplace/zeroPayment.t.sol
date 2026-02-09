// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, BuyOffer} from "src/interfaces/IBoostMarketplace.sol";

/// @notice Tests that zero-payment orders/fills revert.
/// @dev Payment = amount * pricePerWeek * duration / 1e18 can truncate to 0
///      for small values, allowing free boost delegations.
contract BoostMarketplace__ZeroPayment is BaseMarketplaceTest {
    /// @notice Smallest values that produce zero payment after truncation.
    /// 1e18 * 1 * 1 / 1e18 = 1, so we need sub-1e18 products.
    /// With minOrderAmount = 1e18 and pricePerWeek = 1, duration = 1:
    /// 1e18 * 1 * 1 / 1e18 = 1 (not zero).
    /// But with a very low-decimal token where price fits: amount=1e18, price=0 is blocked.
    /// The realistic vector is via updateOffer repricing to a tiny price.

    function test_RevertGiven_CreateOfferZeroEscrow() external {
        // amount=1e18, pricePerWeek that truncates: need amount*price*duration < 1e18
        // With minOrderAmount=1e18, price must be < 1e18 / (amount * duration) = 1/duration
        // duration=1: price < 1 → impossible since ZERO_PRICE blocks 0.
        // But with a custom low minOrderAmount marketplace, this is reachable.
        // Use governance to lower minOrderAmount to 1 wei for this test.
        vm.prank(governance);
        marketplace.setMinOrderAmount(1);

        // amount=1, pricePerWeek=1, duration=1 → 1*1*1/1e18 = 0
        _setupBuyer(buyer, 1e18); // enough for approval
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_PAYMENT.selector);
        marketplace.createOffer(1, 1, 1, address(paymentToken), block.timestamp + 7 days);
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

        // Fill with amount=1 → payment = 1*1*1/1e18 = 0
        _setupBuyer(buyer, 1e18);
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_PAYMENT.selector);
        marketplace.fillListing(listingId, 1, 1, type(uint256).max);
    }

    function test_RevertGiven_AcceptOfferZeroPayment() external {
        vm.prank(governance);
        marketplace.setMinOrderAmount(1);
        vm.prank(governance);
        marketplace.setMinFillAmount(1);

        // Create offer with amount=1e18, pricePerWeek=1, duration=1 → escrow = 1
        _setupBuyer(buyer, 1);
        vm.prank(buyer);
        uint256 offerId = marketplace.createOffer(1e18, 1, 1, address(paymentToken), block.timestamp + 7 days);

        // Accept with fillAmount=1 → payment = 1*1*1/1e18 = 0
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
        uint256 escrow = amount * price * duration / 1e18;
        _setupBuyer(buyer, escrow);
        vm.prank(buyer);
        uint256 offerId = marketplace.createOffer(amount, price, duration, address(paymentToken), block.timestamp + 7 days);

        // Update to a tiny price that truncates to zero for the remaining amount
        // newAmount=1e18 (unchanged), newPricePerWeek=1 → neededFunds = 1e18*1*1/1e18 = 1 (not zero)
        // Need: (newAmount - filled) * newPrice * duration / 1e18 = 0
        // filled=0, so newAmount * newPrice * duration < 1e18
        // newAmount=1, newPrice=1, duration=1 → 1*1*1/1e18 = 0
        // But newAmount must be >= minOrderAmount (1) ✓
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_PAYMENT.selector);
        marketplace.updateOffer(offerId, 1, 1);
    }
}
