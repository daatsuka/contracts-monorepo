// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, SellListing} from "src/interfaces/IBoostMarketplace.sol";

contract BoostMarketplace__CreateListing is BaseMarketplaceTest {
    uint256 constant AMOUNT = 10e18;
    uint256 constant PRICE = 100e6; // 100 USDC per vlSDT per week
    uint256 constant MAX_DURATION = 4;

    function test_RevertGiven_ZeroAmount() external {
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.ZERO_AMOUNT.selector);
        marketplace.createListing(0, PRICE, MAX_DURATION, address(paymentToken), 0);
    }

    function test_RevertGiven_BelowMinimum() external {
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.BELOW_MINIMUM.selector);
        marketplace.createListing(MIN_ORDER_AMOUNT - 1, PRICE, MAX_DURATION, address(paymentToken), 0);
    }

    function test_RevertGiven_ZeroPrice() external {
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.ZERO_PRICE.selector);
        marketplace.createListing(AMOUNT, 0, MAX_DURATION, address(paymentToken), 0);
    }

    function test_RevertGiven_ZeroDuration() external {
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.INVALID_DURATION.selector);
        marketplace.createListing(AMOUNT, PRICE, 0, address(paymentToken), 0);
    }

    function test_RevertGiven_DurationExceedsMax() external {
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.INVALID_DURATION.selector);
        marketplace.createListing(AMOUNT, PRICE, MAX_DURATION_WEEKS + 1, address(paymentToken), 0);
    }

    function test_RevertGiven_ZeroPaymentToken() external {
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.ZERO_ADDRESS.selector);
        marketplace.createListing(AMOUNT, PRICE, MAX_DURATION, address(0), 0);
    }

    function test_RevertGiven_TokenNotAllowed() external {
        _setupSeller(seller, AMOUNT);
        address disallowedToken = makeAddr("disallowed");
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.TOKEN_NOT_ALLOWED.selector);
        marketplace.createListing(AMOUNT, PRICE, MAX_DURATION, disallowedToken, 0);
    }

    function test_RevertGiven_ExpiryInPast() external {
        _setupSeller(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.INVALID_EXPIRY.selector);
        marketplace.createListing(AMOUNT, PRICE, MAX_DURATION, address(paymentToken), block.timestamp);
    }

    function test_RevertGiven_NotOperator() external {
        // No operator approval
        boostRegistry.setDelegableBalance(seller, AMOUNT);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.NOT_OPERATOR.selector);
        marketplace.createListing(AMOUNT, PRICE, MAX_DURATION, address(paymentToken), 0);
    }

    function test_RevertGiven_InsufficientBalance() external {
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);
        boostRegistry.setDelegableBalance(seller, AMOUNT - 1);
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.EXCEEDS_AVAILABLE_CAPACITY.selector);
        marketplace.createListing(AMOUNT, PRICE, MAX_DURATION, address(paymentToken), 0);
    }

    function test_CreatesListing() external {
        _setupSeller(seller, AMOUNT);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.ListingCreated(1, seller, AMOUNT, PRICE, MAX_DURATION, address(paymentToken));

        vm.prank(seller);
        uint256 listingId = marketplace.createListing(AMOUNT, PRICE, MAX_DURATION, address(paymentToken), 0);

        assertEq(listingId, 1);
        assertEq(marketplace.nextListingId(), 2);

        SellListing memory listing = marketplace.getListing(listingId);
        assertEq(listing.seller, seller);
        assertEq(listing.amount, AMOUNT);
        assertEq(listing.filled, 0);
        assertEq(listing.pricePerWeek, PRICE);
        assertEq(listing.maxDuration, MAX_DURATION);
        assertEq(listing.paymentToken, address(paymentToken));
        assertEq(listing.expiry, 0);
    }

    function test_CreatesListingWithExpiry() external {
        _setupSeller(seller, AMOUNT);
        uint256 expiry = block.timestamp + 1 days;

        vm.prank(seller);
        uint256 listingId = marketplace.createListing(AMOUNT, PRICE, MAX_DURATION, address(paymentToken), expiry);

        SellListing memory listing = marketplace.getListing(listingId);
        assertEq(listing.expiry, expiry);
    }

    function test_GetListingRemaining() external {
        uint256 listingId = _createListing(seller, AMOUNT, PRICE, MAX_DURATION);
        assertEq(marketplace.getListingRemaining(listingId), AMOUNT);
    }

    function test_CommittedBalanceIncrementsOnCreate() external {
        assertEq(marketplace.committedBalance(seller), 0);

        _createListing(seller, AMOUNT, PRICE, MAX_DURATION);
        assertEq(marketplace.committedBalance(seller), AMOUNT);

        _createListing(seller, 5e18, PRICE, MAX_DURATION);
        assertEq(marketplace.committedBalance(seller), AMOUNT + 5e18);
    }

    function test_RevertGiven_ExceedsAvailableCapacity() external {
        // First listing uses full balance
        _createListing(seller, AMOUNT, PRICE, MAX_DURATION);

        // Second listing should revert — no remaining capacity
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.EXCEEDS_AVAILABLE_CAPACITY.selector);
        marketplace.createListing(1e18, PRICE, MAX_DURATION, address(paymentToken), 0);
    }
}
