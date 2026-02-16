// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostMarketplace} from "src/BoostMarketplace.sol";
import {IBoostMarketplace, SellListing, BuyOffer} from "src/interfaces/IBoostMarketplace.sol";
import {MockvlBoost} from "test/mocks/MockvlBoost.sol";
import {MockERC20} from "test/mocks/MockERC20.sol";

abstract contract BaseMarketplaceTest is Test {
    BoostMarketplace public marketplace;
    MockvlBoost public boostRegistry;
    MockERC20 public paymentToken;

    address public governance = makeAddr("governance");
    address public feeCollector = makeAddr("feeCollector");
    address public seller = makeAddr("seller");
    address public buyer = makeAddr("buyer");

    uint256 public constant MIN_ORDER_AMOUNT = 1e18;
    uint256 public constant MIN_FILL_AMOUNT = 0.1e18;
    uint256 public constant MAX_DURATION_WEEKS = 52;
    uint256 public constant WEEK = 7 days;

    function setUp() public virtual {
        // Deploy mocks
        boostRegistry = new MockvlBoost();
        paymentToken = new MockERC20("USDC", "USDC", 6);

        // Deploy marketplace
        marketplace = new BoostMarketplace(
            address(boostRegistry),
            governance,
            feeCollector,
            MIN_ORDER_AMOUNT,
            MIN_FILL_AMOUNT,
            MAX_DURATION_WEEKS
        );

        // Setup: set fee (1% = 100 bps)
        vm.prank(governance);
        marketplace.setFee(100);

        // Label addresses
        vm.label(address(marketplace), "Marketplace");
        vm.label(address(boostRegistry), "vlBoost");
        vm.label(address(paymentToken), "PaymentToken");
    }

    // Helper: Setup seller with operator approval and balance
    function _setupSeller(address _seller, uint256 balance) internal {
        vm.prank(_seller);
        boostRegistry.setOperator(address(marketplace), true);
        boostRegistry.setDelegableBalance(_seller, balance);
    }

    // Helper: Setup buyer with payment tokens
    function _setupBuyer(address _buyer, uint256 amount) internal {
        paymentToken.mint(_buyer, amount);
        vm.prank(_buyer);
        paymentToken.approve(address(marketplace), type(uint256).max);
    }

    // Helper: Create a standard listing
    function _createListing(
        address _seller,
        uint256 amount,
        uint256 pricePerWeek,
        uint256 maxDuration
    ) internal returns (uint256 listingId) {
        // Set balance to cover all committed + new amount
        uint256 needed = marketplace.committedBalance(_seller) + amount;
        _setupSeller(_seller, needed);
        vm.prank(_seller);
        listingId = marketplace.createListing(
            amount,
            pricePerWeek,
            maxDuration,
            address(paymentToken),
            0 // no expiry
        );
    }

    // Helper: Create a standard offer
    function _createOffer(
        address _buyer,
        uint256 amount,
        uint256 pricePerWeek,
        uint256 duration
    ) internal returns (uint256 offerId) {
        uint256 totalEscrow = _worstCaseEscrow(amount, pricePerWeek, duration);
        _setupBuyer(_buyer, totalEscrow);
        vm.prank(_buyer);
        offerId = marketplace.createOffer(
            amount,
            pricePerWeek,
            duration,
            address(paymentToken),
            block.timestamp + 7 days,
            address(0)
        );
    }

    // Helper: Compute effective duration in seconds for a given durationWeeks.
    function _effectiveDuration(uint256 durationWeeks) internal view returns (uint256) {
        uint256 target = block.timestamp + durationWeeks * WEEK;
        uint256 endtime = ((target + WEEK - 1) / WEEK) * WEEK;
        return endtime - block.timestamp;
    }

    // Helper: Compute payment based on effective (actual delivered) duration.
    function _payment(uint256 amount, uint256 pricePerWeek, uint256 durationWeeks) internal view returns (uint256) {
        return amount * pricePerWeek * _effectiveDuration(durationWeeks) / WEEK / 1e18;
    }

    // Helper: Compute worst-case escrow for an offer (max possible effective duration).
    function _worstCaseEscrow(uint256 amount, uint256 pricePerWeek, uint256 durationWeeks)
        internal
        pure
        returns (uint256)
    {
        uint256 maxEffDur = durationWeeks * WEEK + (WEEK - 1);
        return amount * pricePerWeek * maxEffDur / WEEK / 1e18;
    }
}
