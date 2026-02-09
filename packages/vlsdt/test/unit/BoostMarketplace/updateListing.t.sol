// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, SellListing} from "src/interfaces/IBoostMarketplace.sol";

contract BoostMarketplace__UpdateListing is BaseMarketplaceTest {
    uint256 listingId;
    uint256 constant AMOUNT = 10e18;
    uint256 constant PRICE = 100e6;

    function setUp() public override {
        super.setUp();
        listingId = _createListing(seller, AMOUNT, PRICE, 4);
    }

    function test_RevertGiven_ListingNotFound() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.LISTING_NOT_FOUND.selector);
        marketplace.updateListing(999, AMOUNT, PRICE);
    }

    function test_RevertGiven_NotOwner() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.NOT_OWNER.selector);
        marketplace.updateListing(listingId, AMOUNT, PRICE);
    }

    function test_RevertGiven_NewAmountBelowFilled() external {
        // First partially fill the listing
        uint256 fillAmount = 5e18;
        uint256 duration = 1;
        uint256 totalPayment = fillAmount * PRICE * duration;
        _setupBuyer(buyer, totalPayment);
        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, duration, type(uint256).max);

        // Try to set amount below filled
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.INSUFFICIENT_AMOUNT.selector);
        marketplace.updateListing(listingId, 4e18, PRICE);
    }

    function test_RevertGiven_ZeroPrice() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.ZERO_PRICE.selector);
        marketplace.updateListing(listingId, AMOUNT, 0);
    }

    function test_UpdatesListing() external {
        uint256 newAmount = 20e18;
        uint256 newPrice = 200e6;

        // Increase delegable balance to cover the increase
        boostRegistry.setDelegableBalance(seller, newAmount);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.ListingUpdated(listingId, newAmount, newPrice);

        vm.prank(seller);
        marketplace.updateListing(listingId, newAmount, newPrice);

        SellListing memory listing = marketplace.getListing(listingId);
        assertEq(listing.amount, newAmount);
        assertEq(listing.pricePerWeek, newPrice);
    }

    function test_RevertGiven_UpdateExceedsAvailableCapacity() external {
        // Seller has 10e18 delegable, 10e18 committed from setUp listing
        // Try to increase to 20e18 — delta of 10e18 but no spare capacity
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.EXCEEDS_AVAILABLE_CAPACITY.selector);
        marketplace.updateListing(listingId, 20e18, PRICE);
    }

    function test_CommittedBalanceAdjustsOnUpdate() external {
        assertEq(marketplace.committedBalance(seller), AMOUNT);

        // Increase: set delegable to cover
        boostRegistry.setDelegableBalance(seller, 20e18);
        vm.prank(seller);
        marketplace.updateListing(listingId, 15e18, PRICE);
        assertEq(marketplace.committedBalance(seller), 15e18);

        // Decrease
        vm.prank(seller);
        marketplace.updateListing(listingId, 8e18, PRICE);
        assertEq(marketplace.committedBalance(seller), 8e18);
    }
}
