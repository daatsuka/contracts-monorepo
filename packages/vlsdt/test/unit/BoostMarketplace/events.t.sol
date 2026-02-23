// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, BuyOffer, CommittedBalanceCause} from "src/interfaces/IBoostMarketplace.sol";

contract BoostMarketplace__Events is BaseMarketplaceTest {
    uint256 constant AMOUNT = 10e18;
    uint256 constant PRICE = 100e6;
    uint256 constant DURATION = 4;

    // ─── CommittedBalanceUpdated ───

    function test_EmitsCommittedBalanceUpdated_OnCreateListing() external {
        _setupSeller(seller, AMOUNT);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.CommittedBalanceUpdated(seller, 0, AMOUNT, CommittedBalanceCause.ListingCreated);

        vm.prank(seller);
        marketplace.createListing(AMOUNT, PRICE, 4, address(paymentToken), 0);
    }

    function test_EmitsCommittedBalanceUpdated_OnCancelListing() external {
        uint256 listingId = _createListing(seller, AMOUNT, PRICE, 4);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.CommittedBalanceUpdated(seller, AMOUNT, 0, CommittedBalanceCause.ListingCancelled);

        vm.prank(seller);
        marketplace.cancelListing(listingId);
    }

    function test_EmitsCommittedBalanceUpdated_OnUpdateListing() external {
        uint256 listingId = _createListing(seller, AMOUNT, PRICE, 4);

        uint256 newAmount = 15e18;
        // Need to increase delegable balance for the new amount
        boostRegistry.setDelegableBalance(seller, newAmount);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.CommittedBalanceUpdated(seller, AMOUNT, newAmount, CommittedBalanceCause.ListingUpdated);

        vm.prank(seller);
        marketplace.updateListing(listingId, newAmount, PRICE);
    }

    function test_EmitsCommittedBalanceUpdated_OnFillListing() external {
        uint256 listingId = _createListing(seller, AMOUNT, PRICE, 4);

        uint256 fillAmount = 5e18;
        uint256 totalPayment = _payment(fillAmount, PRICE, 2);
        _setupBuyer(buyer, totalPayment);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.CommittedBalanceUpdated(
            seller, AMOUNT, AMOUNT - fillAmount, CommittedBalanceCause.ListingFilled
        );

        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, 2, type(uint256).max, address(0));
    }

    // ─── OfferEscrowUpdated ───

    function test_EmitsOfferEscrowUpdated_OnCreateOffer() external {
        uint256 totalEscrow = _worstCaseEscrow(AMOUNT, PRICE, DURATION);
        _setupBuyer(buyer, totalEscrow);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferEscrowUpdated(1, 0, totalEscrow);

        vm.prank(buyer);
        marketplace.createOffer(AMOUNT, PRICE, DURATION, address(paymentToken), block.timestamp + 7 days, address(0));
    }

    function test_EmitsOfferEscrowUpdated_OnCancelOffer() external {
        uint256 offerId = _createOffer(buyer, AMOUNT, PRICE, DURATION);
        uint256 totalEscrow = _worstCaseEscrow(AMOUNT, PRICE, DURATION);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferEscrowUpdated(offerId, totalEscrow, 0);

        vm.prank(buyer);
        marketplace.cancelOffer(offerId);
    }

    function test_EmitsOfferEscrowUpdated_OnAcceptOffer() external {
        uint256 offerId = _createOffer(buyer, AMOUNT, PRICE, DURATION);
        uint256 totalEscrow = _worstCaseEscrow(AMOUNT, PRICE, DURATION);

        uint256 fillAmount = 5e18;
        uint256 fillPayment = _payment(fillAmount, PRICE, DURATION);

        _setupSeller(seller, AMOUNT);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferEscrowUpdated(offerId, totalEscrow, totalEscrow - fillPayment);

        vm.prank(seller);
        marketplace.acceptOffer(offerId, fillAmount, 0);
    }

    function test_EmitsOfferEscrowUpdated_OnUpdateOffer() external {
        uint256 offerId = _createOffer(buyer, AMOUNT, PRICE, DURATION);
        uint256 oldEscrow = _worstCaseEscrow(AMOUNT, PRICE, DURATION);

        uint256 newPrice = 200e6;
        uint256 newEscrow = _worstCaseEscrow(AMOUNT, newPrice, DURATION);
        uint256 additional = newEscrow - oldEscrow;

        paymentToken.mint(buyer, additional);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), additional);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferEscrowUpdated(offerId, oldEscrow, newEscrow);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);
    }
}
