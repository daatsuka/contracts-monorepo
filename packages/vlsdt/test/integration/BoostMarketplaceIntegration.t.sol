// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {BoostMarketplace} from "src/BoostMarketplace.sol";
import {IBoostRegistry, Point} from "src/interfaces/IBoostRegistry.sol";
import {MockVotingPower} from "test/mocks/MockVotingPower.sol";
import {MockERC20} from "test/mocks/MockERC20.sol";

/// @title Integration Test: BoostMarketplace with Real BoostRegistry
/// @notice Tests the full flow of marketplace operations with actual BoostRegistry
contract BoostMarketplaceIntegration is Test {
    BoostRegistry public boostRegistry;
    BoostMarketplace public marketplace;
    MockVotingPower public votingPower;
    MockERC20 public paymentToken;

    address public governance = makeAddr("governance");
    address public feeCollector = makeAddr("feeCollector");
    address public seller = makeAddr("seller");
    address public buyer = makeAddr("buyer");

    uint256 public constant WEEK = 7 days;
    uint256 public constant MIN_ORDER_AMOUNT = 1e18;
    uint256 public constant MIN_FILL_AMOUNT = 0.1e18;
    uint256 public constant MAX_DURATION_WEEKS = 52;
    uint256 public constant SELLER_VOTING_POWER = 1000e18;

    function setUp() public {
        // Warp to a reasonable timestamp (week-aligned)
        vm.warp(100 * WEEK);

        // Deploy MockVotingPower
        votingPower = new MockVotingPower();

        // Deploy real BoostRegistry
        boostRegistry = new BoostRegistry(governance, address(votingPower));

        // Deploy payment token
        paymentToken = new MockERC20("USDC", "USDC", 6);

        // Deploy BoostMarketplace with real BoostRegistry
        marketplace = new BoostMarketplace(
            address(boostRegistry),
            governance,
            feeCollector,
            MIN_ORDER_AMOUNT,
            MIN_FILL_AMOUNT,
            MAX_DURATION_WEEKS
        );

        // Setup: whitelist payment token
        vm.prank(governance);
        marketplace.setAllowedToken(address(paymentToken), true);

        // Setup: set fee (1% = 100 bps)
        vm.prank(governance);
        marketplace.setFee(100);

        // Setup: give seller voting power
        votingPower.setVotingPower(seller, SELLER_VOTING_POWER);

        // Label addresses
        vm.label(address(marketplace), "Marketplace");
        vm.label(address(boostRegistry), "BoostRegistry");
        vm.label(address(paymentToken), "PaymentToken");
        vm.label(address(votingPower), "VotingPower");
    }

    // Helper to calculate expected bias
    function _expectedBias(uint256 amount, uint256 duration) internal pure returns (uint256) {
        uint256 slope = amount / duration;
        return slope * duration;
    }

    /// @notice Full flow: seller lists, buyer fills, delegation created
    function test_FullFlow_ListingFillCreatesDelegation() external {
        uint256 listingAmount = 100e18;
        uint256 pricePerWeek = 10e6; // 10 USDC per week
        uint256 maxDuration = 4; // weeks
        uint256 fillAmount = 50e18;
        uint256 fillDuration = 2; // weeks

        // Step 1: Seller approves marketplace as operator on BoostRegistry
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);

        // Verify operator approval
        assertTrue(boostRegistry.isOperator(seller, address(marketplace)));

        // Step 2: Seller creates listing on marketplace
        vm.prank(seller);
        uint256 listingId = marketplace.createListing(
            listingAmount,
            pricePerWeek,
            maxDuration,
            address(paymentToken),
            0 // no expiry
        );

        assertEq(listingId, 1);

        // Step 3: Setup buyer with payment tokens
        uint256 totalPayment = fillAmount * pricePerWeek * fillDuration;
        paymentToken.mint(buyer, totalPayment);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        // Record delegable balance before fill
        uint256 delegableBalanceBefore = boostRegistry.delegableBalance(seller);
        assertEq(delegableBalanceBefore, SELLER_VOTING_POWER);

        // Step 4: Buyer fills listing
        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, fillDuration);

        // Calculate expected values based on linear decay model
        uint256 nextWeek = ((block.timestamp + WEEK - 1) / WEEK) * WEEK;
        uint256 expectedEndtime = nextWeek + (fillDuration * WEEK);
        expectedEndtime = (expectedEndtime / WEEK) * WEEK;
        uint256 duration = expectedEndtime - block.timestamp;
        uint256 expectedBias = _expectedBias(fillAmount, duration);

        // Step 5: Verify delegation amounts in BoostRegistry (linear decay model)
        assertEq(boostRegistry.delegatedOut(seller), expectedBias, "seller delegatedOut should match expected bias");
        assertEq(boostRegistry.delegatedIn(buyer), expectedBias, "buyer delegatedIn should match expected bias");

        // Step 6: Verify seller's delegable balance reduced
        uint256 delegableBalanceAfter = boostRegistry.delegableBalance(seller);
        assertEq(
            delegableBalanceAfter,
            SELLER_VOTING_POWER - expectedBias,
            "delegable balance should decrease by bias"
        );
    }

    /// @notice Multiple fills aggregate in the registry
    function test_MultipleFillsAggregateInRegistry() external {
        uint256 listingAmount = 200e18;
        uint256 pricePerWeek = 10e6;
        uint256 maxDuration = 4;

        // Setup seller
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);

        vm.prank(seller);
        uint256 listingId = marketplace.createListing(listingAmount, pricePerWeek, maxDuration, address(paymentToken), 0);

        // First fill by buyer
        address buyer2 = makeAddr("buyer2");

        uint256 fillAmount1 = 50e18;
        uint256 totalPayment1 = fillAmount1 * pricePerWeek * 2;
        paymentToken.mint(buyer, totalPayment1);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount1, 2);

        // Second fill by buyer2
        uint256 fillAmount2 = 75e18;
        uint256 totalPayment2 = fillAmount2 * pricePerWeek * 3;
        paymentToken.mint(buyer2, totalPayment2);
        vm.prank(buyer2);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer2);
        marketplace.fillListing(listingId, fillAmount2, 3);

        // Calculate expected values
        uint256 nextWeek = ((block.timestamp + WEEK - 1) / WEEK) * WEEK;
        uint256 endtime1 = nextWeek + (2 * WEEK);
        uint256 endtime2 = nextWeek + (3 * WEEK);
        endtime1 = (endtime1 / WEEK) * WEEK;
        endtime2 = (endtime2 / WEEK) * WEEK;
        uint256 duration1 = endtime1 - block.timestamp;
        uint256 duration2 = endtime2 - block.timestamp;
        uint256 bias1 = _expectedBias(fillAmount1, duration1);
        uint256 bias2 = _expectedBias(fillAmount2, duration2);

        // Verify total delegated out (aggregated)
        assertEq(boostRegistry.delegatedOut(seller), bias1 + bias2);

        // Verify delegated in for each buyer
        assertEq(boostRegistry.delegatedIn(buyer), bias1);
        assertEq(boostRegistry.delegatedIn(buyer2), bias2);

        // Verify delegable balance
        assertEq(boostRegistry.delegableBalance(seller), SELLER_VOTING_POWER - bias1 - bias2);
    }

    /// @notice Accept offer creates delegation
    function test_AcceptOfferCreatesDelegation() external {
        uint256 offerAmount = 100e18;
        uint256 pricePerWeek = 10e6;
        uint256 duration = 3;

        // Setup buyer with escrow
        uint256 totalEscrow = offerAmount * pricePerWeek * duration;
        paymentToken.mint(buyer, totalEscrow);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        // Buyer creates offer
        vm.prank(buyer);
        uint256 offerId =
            marketplace.createOffer(offerAmount, pricePerWeek, duration, address(paymentToken), block.timestamp + 7 days);

        // Setup seller
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);

        // Seller accepts offer
        uint256 fillAmount = 50e18;
        vm.prank(seller);
        marketplace.acceptOffer(offerId, fillAmount);

        // Calculate expected values
        uint256 nextWeek = ((block.timestamp + WEEK - 1) / WEEK) * WEEK;
        uint256 endtime = nextWeek + (duration * WEEK);
        endtime = (endtime / WEEK) * WEEK;
        uint256 durationSeconds = endtime - block.timestamp;
        uint256 expectedBias = _expectedBias(fillAmount, durationSeconds);

        // Verify delegated amounts
        assertEq(boostRegistry.delegatedOut(seller), expectedBias);
        assertEq(boostRegistry.delegatedIn(buyer), expectedBias);
    }

    /// @notice Listing fails if seller has insufficient delegable balance (due to existing delegations)
    function test_RevertWhen_SellerInsufficientBalanceDueToPriorDelegation() external {
        // Setup seller with operator approval
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);

        // Create first listing and fill it completely
        vm.prank(seller);
        uint256 listingId = marketplace.createListing(
            SELLER_VOTING_POWER, // list all voting power
            10e6,
            4,
            address(paymentToken),
            0
        );

        // Fill the listing completely
        uint256 totalPayment = SELLER_VOTING_POWER * 10e6 * 2;
        paymentToken.mint(buyer, totalPayment);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.fillListing(listingId, SELLER_VOTING_POWER, 2);

        // Verify seller has very little delegable balance (due to rounding)
        assertLt(boostRegistry.delegableBalance(seller), 1e18);

        // Try to create another listing - should fail
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSignature("INSUFFICIENT_AMOUNT()"));
        marketplace.createListing(1e18, 10e6, 4, address(paymentToken), 0);
    }

    /// @notice Delegation decay frees up delegable balance over time
    function test_DelegationDecayFreesBalance() external {
        uint256 fillAmount = 500e18;
        uint256 durationWeeks = 2; // 2 weeks

        // Setup seller
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);

        vm.prank(seller);
        uint256 listingId = marketplace.createListing(fillAmount, 10e6, 4, address(paymentToken), 0);

        // Setup buyer and fill
        uint256 totalPayment = fillAmount * 10e6 * durationWeeks;
        paymentToken.mint(buyer, totalPayment);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, durationWeeks);

        // Calculate expected values
        uint256 nextWeek = ((block.timestamp + WEEK - 1) / WEEK) * WEEK;
        uint256 endtime = nextWeek + (durationWeeks * WEEK);
        endtime = (endtime / WEEK) * WEEK;
        uint256 duration = endtime - block.timestamp;
        uint256 expectedBias = _expectedBias(fillAmount, duration);

        // Verify reduced balance initially
        assertEq(boostRegistry.delegableBalance(seller), SELLER_VOTING_POWER - expectedBias);

        // Warp to halfway point - balance should be partially restored
        vm.warp(block.timestamp + duration / 2);
        uint256 halfwayBalance = boostRegistry.delegableBalance(seller);
        assertGt(halfwayBalance, SELLER_VOTING_POWER - expectedBias);
        assertLt(halfwayBalance, SELLER_VOTING_POWER);

        // Warp past full expiry - balance should be fully restored
        vm.warp(endtime + WEEK);
        assertEq(boostRegistry.delegableBalance(seller), SELLER_VOTING_POWER);

        // Seller can now create another full listing
        vm.prank(seller);
        marketplace.createListing(SELLER_VOTING_POWER, 10e6, 4, address(paymentToken), 0);
    }

    /// @notice Verify Boost event is emitted when delegation is created
    function test_BoostEventEmittedOnFill() external {
        uint256 fillAmount = 50e18;
        uint256 fillDuration = 2;

        // Setup seller
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);

        vm.prank(seller);
        uint256 listingId = marketplace.createListing(100e18, 10e6, 4, address(paymentToken), 0);

        // Setup buyer
        uint256 totalPayment = fillAmount * 10e6 * fillDuration;
        paymentToken.mint(buyer, totalPayment);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        // Calculate expected event parameters
        uint256 nextWeek = ((block.timestamp + WEEK - 1) / WEEK) * WEEK;
        uint256 expectedEndtime = nextWeek + (fillDuration * WEEK);
        expectedEndtime = (expectedEndtime / WEEK) * WEEK;
        uint256 duration = expectedEndtime - block.timestamp;
        uint256 expectedSlope = fillAmount / duration;
        uint256 expectedBias = expectedSlope * duration;

        // Expect Boost event from BoostRegistry with new signature (bias, slope, start)
        vm.expectEmit(true, true, true, true, address(boostRegistry));
        emit IBoostRegistry.Boost(seller, buyer, expectedBias, expectedSlope, block.timestamp);

        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, fillDuration);
    }
}
