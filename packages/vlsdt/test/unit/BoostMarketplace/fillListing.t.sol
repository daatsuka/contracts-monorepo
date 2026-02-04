// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, SellListing} from "src/interfaces/IBoostMarketplace.sol";
import {MockBoostRegistry} from "test/mocks/MockBoostRegistry.sol";

contract BoostMarketplace__FillListing is BaseMarketplaceTest {
    uint256 listingId;
    uint256 constant AMOUNT = 10e18;
    uint256 constant PRICE = 100e6; // 100 USDC per vlSDT per week
    uint256 constant MAX_DURATION = 4;

    function setUp() public override {
        super.setUp();
        listingId = _createListing(seller, AMOUNT, PRICE, MAX_DURATION);
    }

    function test_RevertGiven_ListingNotFound() external {
        _setupBuyer(buyer, 1000e6);
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.LISTING_NOT_FOUND.selector);
        marketplace.fillListing(999, 1e18, 1);
    }

    function test_RevertGiven_ListingExpired() external {
        // Create listing with expiry
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        uint256 expiringListingId = marketplace.createListing(
            AMOUNT, PRICE, MAX_DURATION, address(paymentToken), block.timestamp + 1 hours
        );

        // Warp past expiry
        vm.warp(block.timestamp + 2 hours);

        _setupBuyer(buyer, 1000e6);
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.LISTING_EXPIRED.selector);
        marketplace.fillListing(expiringListingId, 1e18, 1);
    }

    function test_RevertGiven_BelowMinFillAmount() external {
        _setupBuyer(buyer, 1000e6);
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.BELOW_MINIMUM.selector);
        marketplace.fillListing(listingId, MIN_FILL_AMOUNT - 1, 1);
    }

    function test_RevertGiven_ZeroDuration() external {
        _setupBuyer(buyer, 1000e6);
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.INVALID_DURATION.selector);
        marketplace.fillListing(listingId, 1e18, 0);
    }

    function test_RevertGiven_DurationExceedsListingMax() external {
        _setupBuyer(buyer, 1000e6);
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.INVALID_DURATION.selector);
        marketplace.fillListing(listingId, 1e18, MAX_DURATION + 1);
    }

    function test_RevertGiven_InsufficientListingAmount() external {
        uint256 totalPayment = (AMOUNT + 1) * PRICE * 1;
        _setupBuyer(buyer, totalPayment);
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.INSUFFICIENT_AMOUNT.selector);
        marketplace.fillListing(listingId, AMOUNT + 1, 1);
    }

    function test_RevertGiven_SellerNoLongerOperator() external {
        // Remove operator approval
        boostRegistry.setOperator(seller, address(marketplace), false);

        uint256 totalPayment = 1e18 * PRICE * 1;
        _setupBuyer(buyer, totalPayment);
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.NOT_OPERATOR.selector);
        marketplace.fillListing(listingId, 1e18, 1);
    }

    function test_RevertGiven_SellerInsufficientBalance() external {
        // Reduce seller's delegable balance
        boostRegistry.setDelegableBalance(seller, 0);

        uint256 totalPayment = 1e18 * PRICE * 1;
        _setupBuyer(buyer, totalPayment);
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.INSUFFICIENT_AMOUNT.selector);
        marketplace.fillListing(listingId, 1e18, 1);
    }

    function test_FillsListingCorrectly() external {
        uint256 fillAmount = 5e18;
        uint256 duration = 2;
        uint256 totalPayment = fillAmount * PRICE * duration;
        uint256 fee = (totalPayment * 100) / 10000; // 1% = 10e6
        uint256 sellerPayment = totalPayment - fee;

        _setupBuyer(buyer, totalPayment);

        uint256 sellerBalanceBefore = paymentToken.balanceOf(seller);
        uint256 feeCollectorBalanceBefore = paymentToken.balanceOf(feeCollector);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.ListingFilled(listingId, buyer, fillAmount, duration, totalPayment);

        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, duration);

        // Check listing updated
        SellListing memory listing = marketplace.getListing(listingId);
        assertEq(listing.filled, fillAmount);
        assertEq(marketplace.getListingRemaining(listingId), AMOUNT - fillAmount);

        // Check payments
        assertEq(paymentToken.balanceOf(seller), sellerBalanceBefore + sellerPayment);
        assertEq(paymentToken.balanceOf(feeCollector), feeCollectorBalanceBefore + fee);
        assertEq(paymentToken.balanceOf(buyer), 0);

        // Check boost was called
        assertEq(boostRegistry.getBoostCallCount(), 1);
        MockBoostRegistry.BoostCall memory boostCall = boostRegistry.getLastBoostCall();
        assertEq(boostCall.amount, fillAmount);
        assertEq(boostCall.recipient, buyer);
    }

    function test_FillsListingWithNoFee() external {
        // Set fee to 0
        vm.prank(governance);
        marketplace.setFee(0);

        uint256 fillAmount = 5e18;
        uint256 duration = 2;
        uint256 totalPayment = fillAmount * PRICE * duration;

        _setupBuyer(buyer, totalPayment);
        uint256 sellerBalanceBefore = paymentToken.balanceOf(seller);

        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, duration);

        // Seller gets full payment
        assertEq(paymentToken.balanceOf(seller), sellerBalanceBefore + totalPayment);
    }

    function test_PartialFillsThenCompleteFill() external {
        uint256 firstFill = 4e18;
        uint256 secondFill = 6e18;
        uint256 duration = 1;

        // First fill
        _setupBuyer(buyer, firstFill * PRICE * duration);
        vm.prank(buyer);
        marketplace.fillListing(listingId, firstFill, duration);

        assertEq(marketplace.getListingRemaining(listingId), AMOUNT - firstFill);

        // Second fill (complete)
        address buyer2 = makeAddr("buyer2");
        _setupBuyer(buyer2, secondFill * PRICE * duration);
        vm.prank(buyer2);
        marketplace.fillListing(listingId, secondFill, duration);

        assertEq(marketplace.getListingRemaining(listingId), 0);
    }
}
