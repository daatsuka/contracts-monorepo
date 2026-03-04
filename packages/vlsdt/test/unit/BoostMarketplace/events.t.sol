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

}
