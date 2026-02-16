// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {BaseMarketplaceTest} from "test/Base.t.sol";
import {IBoostMarketplace, BuyOffer} from "src/interfaces/IBoostMarketplace.sol";

contract BoostMarketplace__UpdateOffer__EscrowConservation is BaseMarketplaceTest {
    /// @notice Non-divisible partial fills + repricing + cancel: no residual escrow
    function test_EscrowConservation_PartialFillsRepriceThenCancel() external {
        // Use non-divisible values to stress rounding
        uint256 amount = 7e18;
        uint256 price = 33e6; // 33 USDC per vlSDT/week — not evenly divisible
        uint256 duration = 3;
        uint256 offerId = _createOffer(buyer, amount, price, duration);

        uint256 initialEscrow = _worstCaseEscrow(amount, price, duration);
        assertEq(paymentToken.balanceOf(address(marketplace)), initialEscrow);

        // Partial fill 1: 3e18
        _setupSeller(seller, amount);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, 3e18, 0);

        uint256 fill1Payment = _payment(3e18, price, duration);

        // Reprice: change to 41e6
        uint256 newPrice = 41e6;
        uint256 neededForRemaining = _worstCaseEscrow(amount - 3e18, newPrice, duration);
        uint256 escrowAfterFill1 = initialEscrow - fill1Payment;

        if (neededForRemaining > escrowAfterFill1) {
            uint256 additional = neededForRemaining - escrowAfterFill1;
            paymentToken.mint(buyer, additional);
            vm.prank(buyer);
            paymentToken.approve(address(marketplace), additional);
        }

        vm.prank(buyer);
        marketplace.updateOffer(offerId, amount, newPrice);

        // Partial fill 2: 2e18 at new price
        address seller2 = makeAddr("seller2");
        _setupSeller(seller2, 2e18);
        vm.prank(seller2);
        marketplace.acceptOffer(offerId, 2e18, 0);

        // Cancel remaining (2e18 unfilled)
        uint256 buyerBefore = paymentToken.balanceOf(buyer);
        vm.prank(buyer);
        marketplace.cancelOffer(offerId);
        uint256 refund = paymentToken.balanceOf(buyer) - buyerBefore;

        // Conservation: marketplace should hold exactly zero for this offer
        assertEq(paymentToken.balanceOf(address(marketplace)), 0, "no residual escrow after cancel");

        // Verify refund = neededForRemaining - fill2Payment
        uint256 fill2Payment = _payment(2e18, newPrice, duration);
        uint256 expectedRefund = neededForRemaining - fill2Payment;
        assertEq(refund, expectedRefund, "refund matches remaining escrow after fill2");
    }

    /// @notice Fuzz: token conservation across partial fill + cancel
    function test_EscrowConservation_Fuzz(
        uint128 _amount,
        uint64 _price,
        uint8 _duration,
        uint128 _fillAmount
    ) external {
        uint256 amount = bound(uint256(_amount), 1e18, 100e18);
        uint256 price = bound(uint256(_price), 1e6, 1000e6);
        uint256 duration = bound(uint256(_duration), 1, 52);
        uint256 fillAmount = bound(uint256(_fillAmount), 0.1e18, amount);

        uint256 totalEscrow = _worstCaseEscrow(amount, price, duration);
        if (totalEscrow == 0) return; // skip degenerate case

        _setupBuyer(buyer, totalEscrow);
        vm.prank(buyer);
        uint256 offerId = marketplace.createOffer(
            amount, price, duration, address(paymentToken), block.timestamp + 7 days, address(0)
        );

        // Seller accepts partial fill
        _setupSeller(seller, fillAmount);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, fillAmount, 0);

        uint256 fillPayment = _payment(fillAmount, price, duration);
        uint256 fee = (fillPayment * 100) / 10000;
        uint256 sellerPaid = fillPayment - fee;

        // Cancel remainder
        uint256 buyerBefore = paymentToken.balanceOf(buyer);
        vm.prank(buyer);
        marketplace.cancelOffer(offerId);
        uint256 refund = paymentToken.balanceOf(buyer) - buyerBefore;

        // Conservation invariant: total deposited = seller payment + fee + refund
        assertEq(
            totalEscrow,
            sellerPaid + fee + refund,
            "token conservation: deposits == payouts + fees + refund"
        );

        // Marketplace holds nothing
        assertEq(paymentToken.balanceOf(address(marketplace)), 0, "no dust in marketplace");
    }
}

contract BoostMarketplace__UpdateOffer is BaseMarketplaceTest {
    uint256 offerId;
    uint256 constant AMOUNT = 10e18;
    uint256 constant PRICE = 100e6;
    uint256 constant DURATION = 4;

    function setUp() public override {
        super.setUp();
        offerId = _createOffer(buyer, AMOUNT, PRICE, DURATION);
    }

    function test_RevertGiven_NotOwner() external {
        vm.prank(seller);
        vm.expectRevert(IBoostMarketplace.NOT_OWNER.selector);
        marketplace.updateOffer(offerId, AMOUNT, PRICE);
    }

    function test_RevertGiven_NewAmountBelowFilled() external {
        // Partially fill the offer
        _setupSeller(seller, 5e18);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, 5e18, 0);

        // Try to set amount below filled
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.INSUFFICIENT_AMOUNT.selector);
        marketplace.updateOffer(offerId, 4e18, PRICE);
    }

    function test_RevertGiven_ZeroPrice() external {
        vm.prank(buyer);
        vm.expectRevert(IBoostMarketplace.ZERO_PRICE.selector);
        marketplace.updateOffer(offerId, AMOUNT, 0);
    }

    function test_UpdatesOfferSameEscrow() external {
        // Update amount and price such that worst-case escrow stays the same
        // Original: _worstCaseEscrow(10e18, 100e6, 4)
        // New: _worstCaseEscrow(20e18, 50e6, 4) — same since amount*price is unchanged
        uint256 newAmount = 20e18;
        uint256 newPrice = 50e6;

        // Give buyer approval for potential additional escrow
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.expectEmit(true, true, true, true);
        emit IBoostMarketplace.OfferUpdated(offerId, newAmount, newPrice);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, newAmount, newPrice);

        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.amount, newAmount);
        assertEq(offer.pricePerWeek, newPrice);
        // No transfer since escrow unchanged
        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore);
    }

    function test_UpdatesOfferCollectsAdditionalEscrow() external {
        uint256 newPrice = 200e6; // double the price
        uint256 oldEscrow = _worstCaseEscrow(AMOUNT, PRICE, DURATION);
        uint256 newEscrow = _worstCaseEscrow(AMOUNT, newPrice, DURATION);
        uint256 additional = newEscrow - oldEscrow;

        // Give buyer tokens and approval for additional escrow
        paymentToken.mint(buyer, additional);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);

        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.pricePerWeek, newPrice);
        // Buyer paid additional
        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore - additional);
    }

    function test_UpdatesOfferRefundsExcessEscrow() external {
        uint256 newPrice = 50e6; // half the price
        uint256 oldEscrow = _worstCaseEscrow(AMOUNT, PRICE, DURATION);
        uint256 newEscrow = _worstCaseEscrow(AMOUNT, newPrice, DURATION);
        uint256 refund = oldEscrow - newEscrow;

        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);

        BuyOffer memory offer = marketplace.getOffer(offerId);
        assertEq(offer.pricePerWeek, newPrice);
        // Buyer got refund
        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore + refund);
    }

    function test_UpdateAfterPartialFill_EscrowCorrect() external {
        // Fill 5e18 at original price
        _setupSeller(seller, 5e18);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, 5e18, 0);

        // Update price to 200e6 for remaining 5e18
        uint256 newPrice = 200e6;

        uint256 fill1Payment = _payment(5e18, PRICE, DURATION);
        uint256 initialEscrow = _worstCaseEscrow(AMOUNT, PRICE, DURATION);
        uint256 escrowAfterFill = initialEscrow - fill1Payment;
        uint256 neededForRemaining = _worstCaseEscrow(AMOUNT - 5e18, newPrice, DURATION);

        if (neededForRemaining > escrowAfterFill) {
            uint256 additional = neededForRemaining - escrowAfterFill;
            paymentToken.mint(buyer, additional);
            vm.prank(buyer);
            paymentToken.approve(address(marketplace), type(uint256).max);
        }

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);

        // Now cancel and verify refund matches remaining escrow
        uint256 buyerBalanceBefore = paymentToken.balanceOf(buyer);

        vm.prank(buyer);
        marketplace.cancelOffer(offerId);

        // Refund should be the neededForRemaining (what was set as escrowRemaining in updateOffer)
        assertEq(paymentToken.balanceOf(buyer), buyerBalanceBefore + neededForRemaining);
    }

    function test_UpdateAfterPartialFill_AcceptAtNewPrice() external {
        // Fill 5e18 at original price (100e6)
        _setupSeller(seller, 5e18);
        vm.prank(seller);
        marketplace.acceptOffer(offerId, 5e18, 0);

        // Update price to 200e6
        uint256 newPrice = 200e6;
        uint256 fill1Payment = _payment(5e18, PRICE, DURATION);
        uint256 initialEscrow = _worstCaseEscrow(AMOUNT, PRICE, DURATION);
        uint256 escrowAfterFill = initialEscrow - fill1Payment;
        uint256 neededForRemaining = _worstCaseEscrow(AMOUNT - 5e18, newPrice, DURATION);

        if (neededForRemaining > escrowAfterFill) {
            uint256 additional = neededForRemaining - escrowAfterFill;
            paymentToken.mint(buyer, additional);
            vm.prank(buyer);
            paymentToken.approve(address(marketplace), type(uint256).max);
        }

        vm.prank(buyer);
        marketplace.updateOffer(offerId, AMOUNT, newPrice);

        // Second seller accepts remaining 5e18 at new price
        address seller2 = makeAddr("seller2");
        _setupSeller(seller2, 5e18);

        uint256 seller2BalanceBefore = paymentToken.balanceOf(seller2);

        vm.prank(seller2);
        marketplace.acceptOffer(offerId, 5e18, 0);

        // seller2 gets paid at new price (minus fee)
        uint256 totalPayment = _payment(5e18, newPrice, DURATION);
        uint256 fee = (totalPayment * 100) / 10000; // 1%
        assertEq(paymentToken.balanceOf(seller2), seller2BalanceBefore + totalPayment - fee);

        // Offer fully filled, no remaining amount
        assertEq(marketplace.getOfferRemaining(offerId), 0);
    }
}
