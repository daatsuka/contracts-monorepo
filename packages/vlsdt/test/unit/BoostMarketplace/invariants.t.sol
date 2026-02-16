// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostMarketplace} from "src/BoostMarketplace.sol";
import {IBoostMarketplace, SellListing, BuyOffer} from "src/interfaces/IBoostMarketplace.sol";
import {MockvlBoost} from "test/mocks/MockvlBoost.sol";
import {MockERC20} from "test/mocks/MockERC20.sol";

// ──────────────────────────────────────────────────────────────────
// Handler: wraps marketplace calls with bounded inputs so the
// invariant fuzzer never hits reverts from bad parameters.
// ──────────────────────────────────────────────────────────────────
contract MarketplaceHandler is Test {
    BoostMarketplace public marketplace;
    MockvlBoost public registry;
    MockERC20 public token;

    address public immutable SELLER;
    address public immutable BUYER;

    uint256 internal constant WEEK = 7 days;
    uint256 internal constant PRECISION = 1e18;

    // Ghost variables for invariant checks
    uint256[] public listingIds;
    uint256[] public offerIds;
    uint256 public totalEscrowDeposited;
    uint256 public totalEscrowPaidOut; // seller payments + fees
    uint256 public totalEscrowRefunded;

    constructor(
        BoostMarketplace _marketplace,
        MockvlBoost _registry,
        MockERC20 _token,
        address _seller,
        address _buyer
    ) {
        marketplace = _marketplace;
        registry = _registry;
        token = _token;
        SELLER = _seller;
        BUYER = _buyer;
    }

    function createListing(uint128 _amount, uint64 _price, uint8 _maxDuration) external {
        uint256 amount = bound(uint256(_amount), 1e18, 50e18);
        uint256 price = bound(uint256(_price), 1e6, 500e6);
        uint256 maxDuration = bound(uint256(_maxDuration), 1, 52);

        uint256 needed = marketplace.committedBalance(SELLER) + amount;
        registry.setDelegableBalance(SELLER, needed);

        vm.prank(SELLER);
        uint256 id = marketplace.createListing(amount, price, maxDuration, address(token), 0);
        listingIds.push(id);
    }

    function fillListing(uint8 _listingIdx, uint128 _fillAmount, uint8 _duration) external {
        if (listingIds.length == 0) return;
        uint256 idx = uint256(_listingIdx) % listingIds.length;
        uint256 listingId = listingIds[idx];

        SellListing memory listing = marketplace.getListing(listingId);
        if (listing.seller == address(0)) return;

        uint256 remaining = listing.amount - listing.filled;
        if (remaining < 0.1e18) return;

        uint256 fillAmount = bound(uint256(_fillAmount), 0.1e18, remaining);
        uint256 duration = bound(uint256(_duration), 1, listing.maxDuration);

        // Worst-case payment to ensure buyer has enough
        uint256 maxPayment = fillAmount * listing.pricePerWeek * (duration * WEEK + (WEEK - 1)) / WEEK / PRECISION;
        token.mint(BUYER, maxPayment);
        vm.prank(BUYER);
        token.approve(address(marketplace), maxPayment);

        // Ensure seller has delegable balance for the fill
        registry.setDelegableBalance(SELLER, fillAmount);

        vm.prank(BUYER);
        marketplace.fillListing(listingId, fillAmount, duration, type(uint256).max, address(0));
    }

    function cancelListing(uint8 _listingIdx) external {
        if (listingIds.length == 0) return;
        uint256 idx = uint256(_listingIdx) % listingIds.length;
        uint256 listingId = listingIds[idx];

        SellListing memory listing = marketplace.getListing(listingId);
        if (listing.seller == address(0)) return;

        vm.prank(SELLER);
        marketplace.cancelListing(listingId);
    }

    function createOffer(uint128 _amount, uint64 _price, uint8 _duration) external {
        uint256 amount = bound(uint256(_amount), 1e18, 50e18);
        uint256 price = bound(uint256(_price), 1e6, 500e6);
        uint256 duration = bound(uint256(_duration), 1, 52);

        uint256 escrow = amount * price * (duration * WEEK + (WEEK - 1)) / WEEK / PRECISION;
        token.mint(BUYER, escrow);
        vm.prank(BUYER);
        token.approve(address(marketplace), escrow);

        vm.prank(BUYER);
        uint256 id = marketplace.createOffer(amount, price, duration, address(token), block.timestamp + 30 days, address(0));
        offerIds.push(id);
        totalEscrowDeposited += escrow;
    }

    function acceptOffer(uint8 _offerIdx, uint128 _fillAmount) external {
        if (offerIds.length == 0) return;
        uint256 idx = uint256(_offerIdx) % offerIds.length;
        uint256 offerId = offerIds[idx];

        BuyOffer memory offer = marketplace.getOffer(offerId);
        if (offer.buyer == address(0)) return;
        if (offer.expiry <= block.timestamp) return;

        uint256 remaining = offer.amount - offer.filled;
        if (remaining < 0.1e18) return;

        uint256 fillAmount = bound(uint256(_fillAmount), 0.1e18, remaining);

        // Compute effective-duration payment
        uint256 target = block.timestamp + uint256(offer.duration) * WEEK;
        uint256 endtime = ((target + WEEK - 1) / WEEK) * WEEK;
        uint256 effectiveDuration = endtime - block.timestamp;
        uint256 payment = fillAmount * offer.pricePerWeek * effectiveDuration / WEEK / PRECISION;
        if (payment == 0) return; // skip zero-payment fills

        vm.prank(SELLER);
        registry.setOperator(address(marketplace), true);
        registry.setDelegableBalance(SELLER, fillAmount);

        uint256 escrowBefore = marketplace.getOffer(offerId).escrowRemaining;

        vm.prank(SELLER);
        marketplace.acceptOffer(offerId, fillAmount, 0);

        // Track actual escrow consumed (includes auto-refund on full fill)
        totalEscrowPaidOut += payment;
        // If offer was fully filled, auto-refund of leftover happened
        if (offer.filled + fillAmount == offer.amount && escrowBefore > payment) {
            totalEscrowRefunded += escrowBefore - payment;
        }
    }

    function cancelOffer(uint8 _offerIdx) external {
        if (offerIds.length == 0) return;
        uint256 idx = uint256(_offerIdx) % offerIds.length;
        uint256 offerId = offerIds[idx];

        BuyOffer memory offer = marketplace.getOffer(offerId);
        if (offer.buyer == address(0)) return;

        uint256 refund = offer.escrowRemaining;

        vm.prank(BUYER);
        marketplace.cancelOffer(offerId);

        totalEscrowRefunded += refund;
    }

    function updateOffer(uint8 _offerIdx, uint128 _newAmount, uint64 _newPrice) external {
        if (offerIds.length == 0) return;
        uint256 idx = uint256(_offerIdx) % offerIds.length;
        uint256 offerId = offerIds[idx];

        BuyOffer memory offer = marketplace.getOffer(offerId);
        if (offer.buyer == address(0)) return;

        uint256 newAmount = bound(uint256(_newAmount), offer.filled > 1e18 ? offer.filled : 1e18, 50e18);
        uint256 newPrice = bound(uint256(_newPrice), 1e6, 500e6);

        uint256 neededFunds = (newAmount - offer.filled) * newPrice * (uint256(offer.duration) * WEEK + (WEEK - 1)) / WEEK / PRECISION;
        if (newAmount > offer.filled && neededFunds == 0) return; // skip zero-payment updates

        if (neededFunds > offer.escrowRemaining) {
            uint256 additional = neededFunds - offer.escrowRemaining;
            token.mint(BUYER, additional);
            vm.prank(BUYER);
            token.approve(address(marketplace), additional);
            totalEscrowDeposited += additional;
        } else if (neededFunds < offer.escrowRemaining) {
            totalEscrowRefunded += offer.escrowRemaining - neededFunds;
        }

        vm.prank(BUYER);
        marketplace.updateOffer(offerId, newAmount, newPrice);
    }

    // ─── Getters for invariant assertions ───

    function getListingIdsLength() external view returns (uint256) {
        return listingIds.length;
    }

    function getOfferIdsLength() external view returns (uint256) {
        return offerIds.length;
    }
}

// ──────────────────────────────────────────────────────────────────
// Invariant test contract
// ──────────────────────────────────────────────────────────────────
contract BoostMarketplace__Invariants is Test {
    BoostMarketplace public marketplace;
    MockvlBoost public registry;
    MockERC20 public token;
    MarketplaceHandler public handler;

    address public seller = makeAddr("seller");
    address public buyer = makeAddr("buyer");
    address public governance = makeAddr("governance");
    address public feeCollector = makeAddr("feeCollector");

    function setUp() public {
        registry = new MockvlBoost();
        token = new MockERC20("USDC", "USDC", 6);

        marketplace = new BoostMarketplace(
            address(registry), governance, feeCollector, 1e18, 0.1e18, 52
        );

        vm.prank(governance);
        marketplace.setFee(100);

        // Setup seller operator approval once
        vm.prank(seller);
        registry.setOperator(address(marketplace), true);

        handler = new MarketplaceHandler(marketplace, registry, token, seller, buyer);

        // Only target the handler
        targetContract(address(handler));
    }

    /// @notice Marketplace token balance >= sum of all active offer escrowRemaining
    function invariant_MarketplaceBalanceCoversAllEscrow() public view {
        uint256 totalEscrow = 0;
        uint256 numOffers = handler.getOfferIdsLength();

        for (uint256 i = 0; i < numOffers; i++) {
            uint256 offerId = handler.offerIds(i);
            BuyOffer memory offer = marketplace.getOffer(offerId);
            if (offer.buyer != address(0)) {
                totalEscrow += offer.escrowRemaining;
            }
        }

        assertGe(
            token.balanceOf(address(marketplace)),
            totalEscrow,
            "marketplace balance must cover all offer escrows"
        );
    }

    /// @notice committedBalance[seller] == sum of remaining for all active listings
    function invariant_CommittedBalanceMatchesListings() public view {
        uint256 sumRemaining = 0;
        uint256 numListings = handler.getListingIdsLength();

        for (uint256 i = 0; i < numListings; i++) {
            uint256 listingId = handler.listingIds(i);
            SellListing memory listing = marketplace.getListing(listingId);
            if (listing.seller != address(0)) {
                sumRemaining += listing.amount - listing.filled;
            }
        }

        assertEq(
            marketplace.committedBalance(seller),
            sumRemaining,
            "committedBalance must equal sum of unfilled listing amounts"
        );
    }

    /// @notice Token conservation: deposits == payouts + refunds + remaining balance
    function invariant_EscrowTokenConservation() public view {
        uint256 deposited = handler.totalEscrowDeposited();
        uint256 paidOut = handler.totalEscrowPaidOut();
        uint256 refunded = handler.totalEscrowRefunded();
        uint256 remaining = token.balanceOf(address(marketplace));

        assertEq(
            deposited,
            paidOut + refunded + remaining,
            "token conservation: deposits == payouts + refunds + remaining"
        );
    }
}

// ──────────────────────────────────────────────────────────────────
// Targeted fuzz tests for specific invariants
// ──────────────────────────────────────────────────────────────────
contract BoostMarketplace__DurationCapInvariant is Test {
    BoostMarketplace public marketplace;
    MockvlBoost public registry;
    MockERC20 public token;

    address public governance = makeAddr("governance");
    address public seller = makeAddr("seller");
    address public buyer = makeAddr("buyer");

    function setUp() public {
        registry = new MockvlBoost();
        token = new MockERC20("USDC", "USDC", 6);
        marketplace = new BoostMarketplace(
            address(registry), governance, makeAddr("feeCollector"), 1e18, 0.1e18, 52
        );
    }

    /// @notice Governance cannot set maxDurationWeeks above registry cap
    function test_DurationCap_Fuzz(uint256 newMax) external {
        if (newMax > 52) {
            vm.prank(governance);
            vm.expectRevert(IBoostMarketplace.EXCEEDS_VL_BOOST_MAX_DURATION.selector);
            marketplace.setMaxDurationWeeks(newMax);
        } else {
            vm.prank(governance);
            marketplace.setMaxDurationWeeks(newMax);
            assertLe(marketplace.maxDurationWeeks(), 52);
        }
    }

    /// @notice Listing duration capped by marketplace maxDurationWeeks
    function test_ListingDurationCap_Fuzz(uint256 maxDur, uint256 listingDur) external {
        maxDur = bound(maxDur, 1, 52);
        vm.prank(governance);
        marketplace.setMaxDurationWeeks(maxDur);

        vm.prank(seller);
        registry.setOperator(address(marketplace), true);
        registry.setDelegableBalance(seller, 10e18);

        if (listingDur == 0 || listingDur > maxDur) {
            vm.prank(seller);
            vm.expectRevert(IBoostMarketplace.INVALID_DURATION.selector);
            marketplace.createListing(10e18, 100e6, listingDur, address(token), 0);
        } else {
            vm.prank(seller);
            marketplace.createListing(10e18, 100e6, listingDur, address(token), 0);
        }
    }

    /// @notice Offer duration capped by marketplace maxDurationWeeks
    function test_OfferDurationCap_Fuzz(uint256 maxDur, uint256 offerDur) external {
        maxDur = bound(maxDur, 1, 52);
        vm.prank(governance);
        marketplace.setMaxDurationWeeks(maxDur);

        uint256 amount = 10e18;
        uint256 price = 100e6;

        if (offerDur == 0 || offerDur > maxDur) {
            vm.prank(buyer);
            vm.expectRevert(IBoostMarketplace.INVALID_DURATION.selector);
            marketplace.createOffer(amount, price, offerDur, address(token), block.timestamp + 7 days, address(0));
        } else {
            uint256 escrow = amount * price * (offerDur * 7 days + (7 days - 1)) / 7 days / 1e18;
            token.mint(buyer, escrow);
            vm.prank(buyer);
            token.approve(address(marketplace), escrow);

            vm.prank(buyer);
            marketplace.createOffer(amount, price, offerDur, address(token), block.timestamp + 7 days, address(0));
        }
    }
}
