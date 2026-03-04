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

    function test_RevertGiven_NotOwner() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.NOT_OWNER.selector);
        marketplace.updateOffer(offerId, AMOUNT, PRICE);
    }

    function test_RevertGiven_NewAmountBelowFilled() external {
        // Partially fill the offer
        _setupSeller(seller, 5e18);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, 5e18, 0);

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

    function test_UpdatesOfferPrice() external {
        uint256 newPrice = 200e6;

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferUpdated(offerId, AMOUNT, newPrice);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);

        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.pricePerWeek, newPrice);
        assertEq(offer.amount, AMOUNT);
    }

    function test_UpdatesOfferAmount() external {
        uint256 newAmount = 20e18;

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferUpdated(offerId, newAmount, PRICE);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, newAmount, PRICE);

        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.amount, newAmount);
        assertEq(offer.pricePerWeek, PRICE);
    }

    function test_UpdateAfterPartialFill_AcceptAtNewPrice() external {
        // Fill 5e18 at original price (100e6)
        _setupSeller(seller, 5e18);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, 5e18, 0);

        // Update price to 200e6
        uint256 newPrice = 200e6;

        // Fund buyer for the higher price on remaining amount
        uint256 worstCase = _worstCaseEscrow(AMOUNT - 5e18, newPrice, DURATION);
        paymentToken.mint(buyer, worstCase);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);

        // Second seller accepts remaining 5e18 at new price
        address seller2 = makeAddr("seller2");
        _setupSeller(seller2, 5e18);

        uint256 seller2BalanceBefore = paymentToken.balanceOf(seller2);

        vm.prank(seller2);
        marketplace.acceptOffer(offerId, 5e18, 0);

        // seller2 gets paid at new price (minus fee)
        uint256 totalPayment = _payment(5e18, newPrice, DURATION);
        uint256 fee = (totalPayment * 100) / 10000; // 1%
        assertEq(paymentToken.balanceOf(seller2), seller2BalanceBefore + totalPayment - fee);

        // Offer fully filled, no remaining amount
        assertEq(marketplace.getOfferRemaining(offerId), 0);
    }
}
