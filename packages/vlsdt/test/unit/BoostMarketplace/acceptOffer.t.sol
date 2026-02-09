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
        marketplace.acceptOffer(999, 1e18, 0);
    }

    function test_RevertGiven_OfferExpired() external {
        // Warp past expiry
        vm.warp(block.timestamp + 8 days);

        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.OFFER_EXPIRED.selector);
        marketplace.acceptOffer(offerId, 1e18, 0);
    }

    function test_RevertGiven_BelowMinFillAmount() external {
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.BELOW_MINIMUM.selector);
        marketplace.acceptOffer(offerId, MIN_FILL_AMOUNT - 1, 0);
    }

    function test_RevertGiven_InsufficientOfferAmount() external {
        _setupSeller(seller, AMOUNT * 2);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.INSUFFICIENT_AMOUNT.selector);
        marketplace.acceptOffer(offerId, AMOUNT + 1, 0);
    }

    function test_RevertGiven_SellerNotOperator() external {
        boostRegistry.setDelegableBalance(seller, AMOUNT);
        // No operator approval
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.NOT_OPERATOR.selector);
        marketplace.acceptOffer(offerId, 1e18, 0);
    }

    function test_RevertGiven_SellerInsufficientBalance() external {
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);
        boostRegistry.setDelegableBalance(seller, 0);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.INSUFFICIENT_AMOUNT.selector);
        marketplace.acceptOffer(offerId, 1e18, 0);
    }

    function test_AcceptsOfferCorrectly() external {
        uint256 fillAmount = 5e18;
        uint256 totalPayment = fillAmount * PRICE * DURATION / 1e18;
        uint256 fee = (totalPayment * 100) / 10000; // 1%
        uint256 sellerPayment = totalPayment - fee;

        _setupSeller(seller, AMOUNT);

        uint256 sellerBalanceBefore = paymentToken.balanceOf(seller);
        uint256 feeCollectorBalanceBefore = paymentToken.balanceOf(feeCollector);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferAccepted(offerId, seller, fillAmount, totalPayment);

        vm.prank(seller);
        marketplace.acceptOffer(offerId, fillAmount, 0);

        // Check offer updated
        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.filled, fillAmount);
        assertEq(marketplace.getOfferRemaining(offerId), AMOUNT - fillAmount);

        // Check payments from escrow
        assertEq(paymentToken.balanceOf(seller), sellerBalanceBefore + sellerPayment);
        assertEq(paymentToken.balanceOf(feeCollector), feeCollectorBalanceBefore + fee);

        // Check boost was called with correct delegator
        assertEq(boostRegistry.getBoostCallCount(), 1);
        MockBoostRegistry.BoostCall memory boostCall = boostRegistry.getLastBoostCall();
        assertEq(boostCall.delegator, seller);
        assertEq(boostCall.amount, fillAmount);
        assertEq(boostCall.recipient, buyer);
    }

    function test_MultipleSellersAcceptSameOffer() external {
        uint256 firstFill = 4e18;
        uint256 secondFill = 6e18;

        // First seller
        _setupSeller(seller, firstFill);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, firstFill, 0);

        assertEq(marketplace.getOfferRemaining(offerId), AMOUNT - firstFill);

        // Second seller
        address seller2 = makeAddr("seller2");
        _setupSeller(seller2, secondFill);
        vm.prank(seller2);
        marketplace.acceptOffer(offerId, secondFill, 0);

        assertEq(marketplace.getOfferRemaining(offerId), 0);
        assertEq(boostRegistry.getBoostCallCount(), 2);
    }

    function test_RevertGiven_OverfillAfterPartialAccept() external {
        // First seller accepts 4e18 of 10e18
        uint256 firstFill = 4e18;
        _setupSeller(seller, firstFill);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, firstFill, 0);

        // Remaining is 6e18, try to accept 8e18
        uint256 overFill = 8e18;
        address seller2 = makeAddr("seller2");
        _setupSeller(seller2, overFill);

        vm.prank(seller2);
        vm.expectRevert(IBoostMarketplace.INSUFFICIENT_AMOUNT.selector);
        marketplace.acceptOffer(offerId, overFill, 0);
    }

    function test_EmitsFeeCollectedEvent() external {
        uint256 fillAmount = 5e18;
        uint256 totalPayment = fillAmount * PRICE * DURATION / 1e18;
        uint256 fee = (totalPayment * 100) / 10000; // 1%

        _setupSeller(seller, AMOUNT);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.FeeCollected(address(paymentToken), fee);

        vm.prank(seller);
        marketplace.acceptOffer(offerId, fillAmount, 0);
    }

    function test_NoFeeTransferWhen_FeeCollectorIsZero() external {
        // Set feeCollector to address(0) - no fee should be deducted
        vm.prank(governance);
        marketplace.setFeeCollector(address(0));

        uint256 fillAmount = 5e18;
        uint256 totalPayment = fillAmount * PRICE * DURATION / 1e18;
        uint256 totalEscrow = AMOUNT * PRICE * DURATION / 1e18;

        _setupSeller(seller, AMOUNT);

        uint256 sellerBalanceBefore = paymentToken.balanceOf(seller);

        vm.prank(seller);
        marketplace.acceptOffer(offerId, fillAmount, 0);

        // Seller receives full payment (no fee deducted)
        assertEq(paymentToken.balanceOf(seller), sellerBalanceBefore + totalPayment);

        // Remaining escrow in contract = totalEscrow - totalPayment
        assertEq(paymentToken.balanceOf(address(marketplace)), totalEscrow - totalPayment);
    }

    function test_RevertGiven_MinPaymentNotMet() external {
        uint256 fillAmount = 5e18;
        uint256 totalPayment = fillAmount * PRICE * DURATION / 1e18;

        _setupSeller(seller, AMOUNT);

        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.MIN_PAYMENT_NOT_MET.selector);
        marketplace.acceptOffer(offerId, fillAmount, totalPayment + 1);
    }

    function test_AcceptsOfferWithExactMinPayment() external {
        uint256 fillAmount = 5e18;
        uint256 totalPayment = fillAmount * PRICE * DURATION / 1e18;

        _setupSeller(seller, AMOUNT);

        vm.prank(seller);
        marketplace.acceptOffer(offerId, fillAmount, totalPayment);

        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.filled, fillAmount);
    }
}
