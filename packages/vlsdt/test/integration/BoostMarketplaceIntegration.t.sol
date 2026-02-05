// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostRegistry} from "src/BoostRegistry.sol";
import {BoostMarketplace} from "src/BoostMarketplace.sol";
import {Delegation, IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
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

        // Step 5: Verify delegation was created in BoostRegistry
        Delegation memory d = boostRegistry.getDelegation(1);
        assertEq(d.delegator, seller, "delegator should be seller");
        assertEq(d.delegatee, buyer, "delegatee should be buyer");
        assertEq(d.amount, fillAmount, "amount should match fill amount");

        // Verify expiry is correct (rounded down to week boundary)
        uint256 expectedEndtime = ((block.timestamp / WEEK) * WEEK) + (fillDuration * WEEK);
        assertEq(d.expiry, expectedEndtime, "expiry should be week-aligned");

        // Step 6: Verify seller's delegable balance reduced
        uint256 delegableBalanceAfter = boostRegistry.delegableBalance(seller);
        assertEq(
            delegableBalanceAfter,
            SELLER_VOTING_POWER - fillAmount,
            "delegable balance should decrease by fill amount"
        );

        // Verify delegatedOut
        assertEq(boostRegistry.delegatedOut(seller), fillAmount);

        // Verify delegatedIn for buyer
        assertEq(boostRegistry.delegatedIn(buyer), fillAmount);
    }

    /// @notice Multiple fills create multiple delegations
    function test_MultipleFillsCreateMultipleDelegations() external {
        uint256 listingAmount = 200e18;
        uint256 pricePerWeek = 10e6;
        uint256 maxDuration = 4;

        // Setup seller
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);

        vm.prank(seller);
        uint256 listingId = marketplace.createListing(
            listingAmount,
            pricePerWeek,
            maxDuration,
            address(paymentToken),
            0
        );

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

        // Verify two delegations created
        Delegation memory d1 = boostRegistry.getDelegation(1);
        Delegation memory d2 = boostRegistry.getDelegation(2);

        assertEq(d1.delegator, seller);
        assertEq(d1.delegatee, buyer);
        assertEq(d1.amount, fillAmount1);

        assertEq(d2.delegator, seller);
        assertEq(d2.delegatee, buyer2);
        assertEq(d2.amount, fillAmount2);

        // Verify total delegated out
        assertEq(boostRegistry.delegatedOut(seller), fillAmount1 + fillAmount2);

        // Verify delegable balance
        assertEq(
            boostRegistry.delegableBalance(seller),
            SELLER_VOTING_POWER - fillAmount1 - fillAmount2
        );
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
        uint256 offerId = marketplace.createOffer(
            offerAmount,
            pricePerWeek,
            duration,
            address(paymentToken),
            block.timestamp + 7 days
        );

        // Setup seller
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);

        // Seller accepts offer
        uint256 fillAmount = 50e18;
        vm.prank(seller);
        marketplace.acceptOffer(offerId, fillAmount);

        // Verify delegation created
        Delegation memory d = boostRegistry.getDelegation(1);
        assertEq(d.delegator, seller);
        assertEq(d.delegatee, buyer);
        assertEq(d.amount, fillAmount);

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
        uint256 totalPayment = SELLER_VOTING_POWER * 10e6 * 2;
        paymentToken.mint(buyer, totalPayment);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.fillListing(listingId, SELLER_VOTING_POWER, 2);

        // Verify seller has no more delegable balance
        assertEq(boostRegistry.delegableBalance(seller), 0);

        // Try to create another listing - should fail
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSignature("INSUFFICIENT_AMOUNT()"));
        marketplace.createListing(
            1e18,
            10e6,
            4,
            address(paymentToken),
            0
        );
    }

    /// @notice Delegation expiry frees up delegable balance
    function test_ExpiredDelegationFreesBalance() external {
        uint256 fillAmount = 500e18;
        uint256 duration = 1; // 1 week

        // Setup seller
        vm.prank(seller);
        boostRegistry.setOperator(address(marketplace), true);

        vm.prank(seller);
        uint256 listingId = marketplace.createListing(
            fillAmount,
            10e6,
            4,
            address(paymentToken),
            0
        );

        // Setup buyer and fill
        uint256 totalPayment = fillAmount * 10e6 * duration;
        paymentToken.mint(buyer, totalPayment);
        vm.prank(buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);

        vm.prank(buyer);
        marketplace.fillListing(listingId, fillAmount, duration);

        // Verify reduced balance
        assertEq(boostRegistry.delegableBalance(seller), SELLER_VOTING_POWER - fillAmount);

        // Warp past expiry (duration weeks + some buffer)
        vm.warp(block.timestamp + (duration + 1) * WEEK);

        // Balance should be restored
        assertEq(boostRegistry.delegableBalance(seller), SELLER_VOTING_POWER);

        // Seller can now create another full listing
        vm.prank(seller);
        marketplace.createListing(
            SELLER_VOTING_POWER,
            10e6,
            4,
            address(paymentToken),
            0
        );
    }
}
