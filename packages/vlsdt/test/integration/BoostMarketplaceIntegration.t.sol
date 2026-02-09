// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {BoostMarketplace} from "src/BoostMarketplace.sol";
import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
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
        uint256 totalPayment = fillAmount * pricePerWeek * fillDuration / 1e18;
        paymentToken.mint(buyer, totalPayment);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        // Record delegable balance before fill
        uint256 delegableBalanceBefore = boostRegistry.delegableBalance(seller);
        assertEq(delegableBalanceBefore, SELLER_VOTING_POWER);

        // Step 4: Buyer fills listing
        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, fillDuration, type(uint256).max);

        // Flat model: exact amount, no precision loss
        // Step 5: Verify delegation amounts in BoostRegistry
        assertEq(boostRegistry.delegatedOut(seller), fillAmount, "seller delegatedOut should match fill amount");
        assertEq(boostRegistry.delegatedIn(buyer), fillAmount, "buyer delegatedIn should match fill amount");

        // Step 6: Verify seller's delegable balance reduced
        uint256 delegableBalanceAfter = boostRegistry.delegableBalance(seller);
        assertEq(
            delegableBalanceAfter,
            SELLER_VOTING_POWER - fillAmount,
            "delegable balance should decrease by fill amount"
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
        uint256 totalPayment1 = fillAmount1 * pricePerWeek * 2 / 1e18;
        paymentToken.mint(buyer, totalPayment1);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount1, 2, type(uint256).max);

        // Second fill by buyer2
        uint256 fillAmount2 = 75e18;
        uint256 totalPayment2 = fillAmount2 * pricePerWeek * 3 / 1e18;
        paymentToken.mint(buyer2, totalPayment2);
        vm.prank(buyer2);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer2);
        marketplace.fillListing(listingId, fillAmount2, 3, type(uint256).max);

        // Flat model: exact amounts, no precision loss
        // Verify total delegated out (aggregated)
        assertEq(boostRegistry.delegatedOut(seller), fillAmount1 + fillAmount2);

        // Verify delegated in for each buyer
        assertEq(boostRegistry.delegatedIn(buyer), fillAmount1);
        assertEq(boostRegistry.delegatedIn(buyer2), fillAmount2);

        // Verify delegable balance
        assertEq(boostRegistry.delegableBalance(seller), SELLER_VOTING_POWER - fillAmount1 - fillAmount2);
    }

    /// @notice Accept offer creates delegation
    function test_AcceptOfferCreatesDelegation() external {
        uint256 offerAmount = 100e18;
        uint256 pricePerWeek = 10e6;
        uint256 duration = 3;

        // Setup buyer with escrow
        uint256 totalEscrow = offerAmount * pricePerWeek * duration / 1e18;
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

        // Flat model: exact amount, no precision loss
        // Verify delegated amounts
        assertEq(boostRegistry.delegatedOut(seller), fillAmount);
        assertEq(boostRegistry.delegatedIn(buyer), fillAmount);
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
        uint256 totalPayment = SELLER_VOTING_POWER * 10e6 * 2 / 1e18;
        paymentToken.mint(buyer, totalPayment);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.fillListing(listingId, SELLER_VOTING_POWER, 2, type(uint256).max);

        // Flat model: exact amount delegated, zero delegable balance
        assertEq(boostRegistry.delegableBalance(seller), 0);

        // Try to create another listing - should fail
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSignature("EXCEEDS_AVAILABLE_CAPACITY()"));
        marketplace.createListing(1e18, 10e6, 4, address(paymentToken), 0);
    }

    /// @notice Delegation expiry frees up delegable balance
    function test_DelegationExpiryFreesBalance() external {
        uint256 fillAmount = 500e18;
        uint256 durationWeeks = 2; // 2 weeks

        // Setup seller
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);

        vm.prank(seller);
        uint256 listingId = marketplace.createListing(fillAmount, 10e6, 4, address(paymentToken), 0);

        // Setup buyer and fill
        uint256 totalPayment = fillAmount * 10e6 * durationWeeks / 1e18;
        paymentToken.mint(buyer, totalPayment);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, durationWeeks, type(uint256).max);

        // Calculate expiry
        uint256 nextWeek = ((block.timestamp + WEEK - 1) / WEEK) * WEEK;
        uint256 endtime = nextWeek + (durationWeeks * WEEK);
        endtime = (endtime / WEEK) * WEEK;

        // Flat model: exact amount deducted initially
        assertEq(boostRegistry.delegableBalance(seller), SELLER_VOTING_POWER - fillAmount);

        // Warp to halfway point - balance stays same (no decay in flat model)
        vm.warp(block.timestamp + (endtime - block.timestamp) / 2);
        assertEq(boostRegistry.delegableBalance(seller), SELLER_VOTING_POWER - fillAmount);

        // Warp to expiry - balance is fully restored
        vm.warp(endtime);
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
        uint256 totalPayment = fillAmount * 10e6 * fillDuration / 1e18;
        paymentToken.mint(buyer, totalPayment);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        // Calculate expected event parameters (flat model: exact amount, expiry)
        uint256 nextWeek = ((block.timestamp + WEEK - 1) / WEEK) * WEEK;
        uint256 expectedEndtime = nextWeek + (fillDuration * WEEK);
        expectedEndtime = (expectedEndtime / WEEK) * WEEK;

        // Expect Boost event from BoostRegistry with flat model signature (amount, expiry)
        vm.expectEmit(true, true, true, true, address(boostRegistry));
        emit IBoostRegistry.Boost(seller, buyer, fillAmount, expectedEndtime);

        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, fillDuration, type(uint256).max);
    }
}
