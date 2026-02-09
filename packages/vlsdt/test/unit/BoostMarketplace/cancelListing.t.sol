// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, SellListing} from "src/interfaces/IBoostMarketplace.sol";

contract BoostMarketplace__CancelListing is BaseMarketplaceTest {
    uint256 listingId;

    function setUp() public override {
        super.setUp();
        listingId = _createListing(seller, 10e18, 100e6, 4);
    }

    function test_RevertGiven_ListingNotFound() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.LISTING_NOT_FOUND.selector);
        marketplace.cancelListing(999);
    }

    function test_RevertGiven_NotOwner() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.NOT_OWNER.selector);
        marketplace.cancelListing(listingId);
    }

    function test_CancelsListing() external {
        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.ListingCancelled(listingId);

        vm.prank(seller);
        marketplace.cancelListing(listingId);

        SellListing memory listing = marketplace.getListing(listingId);
        assertEq(listing.seller, address(0)); // deleted
    }

    function test_CommittedBalanceDecrementsOnCancel() external {
        assertEq(marketplace.committedBalance(seller), 10e18);

        vm.prank(seller);
        marketplace.cancelListing(listingId);

        assertEq(marketplace.committedBalance(seller), 0);
    }
}
