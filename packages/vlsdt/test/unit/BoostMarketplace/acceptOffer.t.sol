// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, BuyOffer} from "src/interfaces/IBoostMarketplace.sol";
import {MockBoostRegistry} from "test/mocks/MockBoostRegistry.sol";

contract BoostMarketplace__AcceptOffer is BaseMarketplaceTest {
    uint256 offerId;
    uint256 constant AMOUNT = 10e18;
    uint256 constant PRICE = 100e6;
    uint256 constant DURATION = 4;

    function setUp() public override {
        super.setUp();
        offerId = _createOffer(buyer, AMOUNT, PRICE, DURATION);
    }

    function test_RevertGiven_OfferNotFound() external {
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.OFFER_NOT_FOUND.selector);
        marketplace.acceptOffer(999, 1e18);
    }

    function test_RevertGiven_OfferExpired() external {
        // Warp past expiry
        vm.warp(block.timestamp + 8 days);

        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.OFFER_EXPIRED.selector);
        marketplace.acceptOffer(offerId, 1e18);
    }

    function test_RevertGiven_BelowMinFillAmount() external {
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.BELOW_MINIMUM.selector);
        marketplace.acceptOffer(offerId, MIN_FILL_AMOUNT - 1);
    }

    function test_RevertGiven_InsufficientOfferAmount() external {
        _setupSeller(seller, AMOUNT * 2);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.INSUFFICIENT_AMOUNT.selector);
        marketplace.acceptOffer(offerId, AMOUNT + 1);
    }

    function test_RevertGiven_SellerNotOperator() external {
        boostRegistry.setDelegableBalance(seller, AMOUNT);
        // No operator approval
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.NOT_OPERATOR.selector);
        marketplace.acceptOffer(offerId, 1e18);
    }

    function test_RevertGiven_SellerInsufficientBalance() external {
        boostRegistry.setOperator(seller, address(marketplace), true);
        boostRegistry.setDelegableBalance(seller, 0);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.INSUFFICIENT_AMOUNT.selector);
        marketplace.acceptOffer(offerId, 1e18);
    }

    function test_AcceptsOfferCorrectly() external {
        uint256 fillAmount = 5e18;
        uint256 totalPayment = fillAmount * PRICE * DURATION;
        uint256 fee = (totalPayment * 100) / 10000; // 1%
        uint256 sellerPayment = totalPayment - fee;

        _setupSeller(seller, AMOUNT);

        uint256 sellerBalanceBefore = paymentToken.balanceOf(seller);
        uint256 feeCollectorBalanceBefore = paymentToken.balanceOf(feeCollector);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferAccepted(offerId, seller, fillAmount, totalPayment);

        vm.prank(seller);
        marketplace.acceptOffer(offerId, fillAmount);

        // Check offer updated
        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.filled, fillAmount);
        assertEq(marketplace.getOfferRemaining(offerId), AMOUNT - fillAmount);

        // Check payments from escrow
        assertEq(paymentToken.balanceOf(seller), sellerBalanceBefore + sellerPayment);
        assertEq(paymentToken.balanceOf(feeCollector), feeCollectorBalanceBefore + fee);

        // Check boost was called
        assertEq(boostRegistry.getBoostCallCount(), 1);
        MockBoostRegistry.BoostCall memory boostCall = boostRegistry.getLastBoostCall();
        assertEq(boostCall.amount, fillAmount);
        assertEq(boostCall.recipient, buyer);
    }

    function test_MultipleSellersAcceptSameOffer() external {
        uint256 firstFill = 4e18;
        uint256 secondFill = 6e18;

        // First seller
        _setupSeller(seller, firstFill);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, firstFill);

        assertEq(marketplace.getOfferRemaining(offerId), AMOUNT - firstFill);

        // Second seller
        address seller2 = makeAddr("seller2");
        _setupSeller(seller2, secondFill);
        vm.prank(seller2);
        marketplace.acceptOffer(offerId, secondFill);

        assertEq(marketplace.getOfferRemaining(offerId), 0);
        assertEq(boostRegistry.getBoostCallCount(), 2);
    }
}
