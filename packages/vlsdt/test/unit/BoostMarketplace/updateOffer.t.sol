// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, BuyOffer} from "src/interfaces/IBoostMarketplace.sol";

contract BoostMarketplace__UpdateOffer is BaseMarketplaceTest {
    uint256 offerId;
    uint256 constant AMOUNT = 10e18;
    uint256 constant PRICE = 100e6;
    uint256 constant DURATION = 4;

    function setUp() public override {
        super.setUp();
        offerId = _createOffer(buyer, AMOUNT, PRICE, DURATION);
    }

    function test_RevertGiven_OfferNotFound() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.OFFER_NOT_FOUND.selector);
        marketplace.updateOffer(999, AMOUNT, PRICE);
    }

    function test_RevertGiven_NotOwner() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.NOT_OWNER.selector);
        marketplace.updateOffer(offerId, AMOUNT, PRICE);
    }

    function test_RevertGiven_NewAmountBelowFilled() external {
        // Partially fill the offer
        _setupSeller(seller, 5e18);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, 5e18);

        // Try to set amount below filled
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.INSUFFICIENT_AMOUNT.selector);
        marketplace.updateOffer(offerId, 4e18, PRICE);
    }

    function test_RevertGiven_ZeroPrice() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_PRICE.selector);
        marketplace.updateOffer(offerId, AMOUNT, 0);
    }

    function test_UpdatesOfferSameEscrow() external {
        // Update amount and price such that escrow stays the same
        // Original: 10e18 * 100e6 * 4 / 1e18 = 4000e6
        // New:      20e18 * 50e6  * 4 / 1e18 = 4000e6
        uint256 newAmount = 20e18;
        uint256 newPrice = 50e6;

        // Give buyer approval for potential additional escrow
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferUpdated(offerId, newAmount, newPrice);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, newAmount, newPrice);

        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.amount, newAmount);
        assertEq(offer.pricePerWeek, newPrice);
        assertEq(offer.escrowed, newAmount * newPrice * DURATION / 1e18);

        // No transfer since escrow unchanged
        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore);
    }

    function test_UpdatesOfferCollectsAdditionalEscrow() external {
        uint256 newPrice = 200e6; // double the price
        uint256 oldEscrow = AMOUNT * PRICE * DURATION / 1e18;
        uint256 newEscrow = AMOUNT * newPrice * DURATION / 1e18;
        uint256 additional = newEscrow - oldEscrow;

        // Give buyer tokens and approval for additional escrow
        paymentToken.mint(buyer, additional);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);

        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.pricePerWeek, newPrice);
        assertEq(offer.escrowed, newEscrow);

        // Buyer paid additional
        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore - additional);
    }

    function test_UpdatesOfferRefundsExcessEscrow() external {
        uint256 newPrice = 50e6; // half the price
        uint256 oldEscrow = AMOUNT * PRICE * DURATION / 1e18;
        uint256 newEscrow = AMOUNT * newPrice * DURATION / 1e18;
        uint256 refund = oldEscrow - newEscrow;

        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);

        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.pricePerWeek, newPrice);
        assertEq(offer.escrowed, newEscrow);

        // Buyer got refund
        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore + refund);
    }

    function test_UpdateAfterPartialFill_EscrowCorrect() external {
        // Fill 5e18 at original price
        _setupSeller(seller, 5e18);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, 5e18);

        // Update price to 200e6 for remaining 5e18
        uint256 newPrice = 200e6;

        // actualFunds = escrowed - filled * oldPrice * duration / 1e18
        //             = 4000e6 - 2000e6 = 2000e6
        // neededFunds = (10e18 - 5e18) * 200e6 * 4 / 1e18 = 4000e6
        // additional  = 4000e6 - 2000e6 = 2000e6
        uint256 additional = (AMOUNT - 5e18) * newPrice * DURATION / 1e18 - (AMOUNT - 5e18) * PRICE * DURATION / 1e18;

        paymentToken.mint(buyer, additional);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);

        // Now cancel and verify refund matches remaining escrow
        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.prank(buyer);
        marketplace.cancelOffer(offerId);

        // Refund should be (10e18 - 5e18) * 200e6 * 4 / 1e18 = 4000e6
        uint256 expectedRefund = (AMOUNT - 5e18) * newPrice * DURATION / 1e18;
        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore + expectedRefund);
    }

    function test_UpdateAfterPartialFill_AcceptAtNewPrice() external {
        // Fill 5e18 at original price (100e6)
        _setupSeller(seller, 5e18);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, 5e18);

        // Update price to 200e6
        uint256 newPrice = 200e6;
        uint256 additional = (AMOUNT - 5e18) * newPrice * DURATION / 1e18 - (AMOUNT - 5e18) * PRICE * DURATION / 1e18;

        paymentToken.mint(buyer, additional);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);

        // Second seller accepts remaining 5e18 at new price
        address seller2 = makeAddr("seller2");
        _setupSeller(seller2, 5e18);

        uint256 seller2BalanceBefore = paymentToken.balanceOf(seller2);

        vm.prank(seller2);
        marketplace.acceptOffer(offerId, 5e18);

        // seller2 gets paid at new price (minus fee)
        uint256 totalPayment = 5e18 * newPrice * DURATION / 1e18;
        uint256 fee = (totalPayment * 100) / 10000; // 1%
        assertEq(paymentToken.balanceOf(seller2), seller2BalanceBefore + totalPayment - fee);

        // Offer fully filled, no remaining escrow
        assertEq(marketplace.getOfferRemaining(offerId), 0);
    }
}
