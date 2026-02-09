// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, BuyOffer} from "src/interfaces/IBoostMarketplace.sol";

contract BoostMarketplace__CancelOffer is BaseMarketplaceTest {
    uint256 offerId;
    uint256 constant AMOUNT = 10e18;
    uint256 constant PRICE = 100e6;
    uint256 constant DURATION = 4;
    uint256 totalEscrow;

    function setUp() public override {
        super.setUp();
        totalEscrow = AMOUNT * PRICE * DURATION / 1e18;
        offerId = _createOffer(buyer, AMOUNT, PRICE, DURATION);
    }

    function test_RevertGiven_OfferNotFound() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.OFFER_NOT_FOUND.selector);
        marketplace.cancelOffer(999);
    }

    function test_RevertGiven_NotOwner() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.NOT_OWNER.selector);
        marketplace.cancelOffer(offerId);
    }

    function test_CancelsOfferAndRefunds() external {
        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferCancelled(offerId, totalEscrow);

        vm.prank(buyer);
        marketplace.cancelOffer(offerId);

        // Check refund
        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore + totalEscrow);
        assertEq(paymentToken.balanceOf(address(marketplace)), 0);

        // Check offer deleted
        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.buyer, address(0));
    }

    function test_PartialRefundAfterPartialFill() external {
        // Setup seller and partially fill
        _setupSeller(seller, AMOUNT);
        uint256 fillAmount = 5e18;

        vm.prank(seller);
        marketplace.acceptOffer(offerId, fillAmount, 0);

        uint256 usedEscrow = fillAmount * PRICE * DURATION / 1e18;
        uint256 expectedRefund = totalEscrow - usedEscrow;

        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferCancelled(offerId, expectedRefund);

        vm.prank(buyer);
        marketplace.cancelOffer(offerId);

        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore + expectedRefund);
    }
}
