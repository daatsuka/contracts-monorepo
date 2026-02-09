// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, BuyOffer} from "src/interfaces/IBoostMarketplace.sol";

contract BoostMarketplace__CreateOffer is BaseMarketplaceTest {
    uint256 constant AMOUNT = 10e18;
    uint256 constant PRICE = 100e6;
    uint256 constant DURATION = 4;

    function test_RevertGiven_ZeroAmount() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_AMOUNT.selector);
        marketplace.createOffer(0, PRICE, DURATION, address(paymentToken), block.timestamp + 7 days);
    }

    function test_RevertGiven_BelowMinimum() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.BELOW_MINIMUM.selector);
        marketplace.createOffer(MIN_ORDER_AMOUNT - 1, PRICE, DURATION, address(paymentToken), block.timestamp + 7 days);
    }

    function test_RevertGiven_ZeroPrice() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_PRICE.selector);
        marketplace.createOffer(AMOUNT, 0, DURATION, address(paymentToken), block.timestamp + 7 days);
    }

    function test_RevertGiven_ZeroDuration() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.INVALID_DURATION.selector);
        marketplace.createOffer(AMOUNT, PRICE, 0, address(paymentToken), block.timestamp + 7 days);
    }

    function test_RevertGiven_DurationExceedsMax() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.INVALID_DURATION.selector);
        marketplace.createOffer(AMOUNT, PRICE, MAX_DURATION_WEEKS + 1, address(paymentToken), block.timestamp + 7 days);
    }

    function test_RevertGiven_ZeroPaymentToken() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_ADDRESS.selector);
        marketplace.createOffer(AMOUNT, PRICE, DURATION, address(0), block.timestamp + 7 days);
    }

    function test_RevertGiven_TokenNotAllowed() external {
        address disallowedToken = makeAddr("disallowed");
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.TOKEN_NOT_ALLOWED.selector);
        marketplace.createOffer(AMOUNT, PRICE, DURATION, disallowedToken, block.timestamp + 7 days);
    }

    function test_RevertGiven_ExpiryInPast() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.INVALID_EXPIRY.selector);
        marketplace.createOffer(AMOUNT, PRICE, DURATION, address(paymentToken), block.timestamp);
    }

    function test_CreatesOfferAndEscrowsFunds() external {
        uint256 totalEscrow = AMOUNT * PRICE * DURATION / 1e18;
        _setupBuyer(buyer, totalEscrow);
        uint256 expiry = block.timestamp + 7 days;

        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferCreated(1, buyer, AMOUNT, PRICE, DURATION, address(paymentToken));

        vm.prank(buyer);
        uint256 offerId = marketplace.createOffer(AMOUNT, PRICE, DURATION, address(paymentToken), expiry);

        assertEq(offerId, 1);
        assertEq(marketplace.nextOfferId(), 2);

        // Check escrow transfer
        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore - totalEscrow);
        assertEq(paymentToken.balanceOf(address(marketplace)), totalEscrow);

        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.buyer, buyer);
        assertEq(offer.amount, AMOUNT);
        assertEq(offer.filled, 0);
        assertEq(offer.pricePerWeek, PRICE);
        assertEq(offer.duration, DURATION);
        assertEq(offer.paymentToken, address(paymentToken));
        assertEq(offer.expiry, expiry);
        assertEq(offer.escrowed, totalEscrow);
        assertEq(offer.escrowRemaining, totalEscrow);
    }

    function test_GetOfferRemaining() external {
        uint256 offerId = _createOffer(buyer, AMOUNT, PRICE, DURATION);
        assertEq(marketplace.getOfferRemaining(offerId), AMOUNT);
    }
}
