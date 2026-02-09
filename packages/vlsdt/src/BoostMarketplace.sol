// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {SellListing, BuyOffer, IBoostMarketplace} from "src/interfaces/IBoostMarketplace.sol";

/// @title BoostMarketplace
/// @notice On-chain order book for vlSDT boost delegation trading.
/// @dev WARNING: payment tokens are assumed to be standard ERC20s with exact transfer semantics.
///      Fee-on-transfer, rebasing, or other exotic token mechanics can break escrow accounting.
/// @custom:contact contact@stakedao.org
contract BoostMarketplace is IBoostMarketplace, ReentrancyGuard {
    using SafeERC20 for IERC20;

    ////////////////////////////////////////////////////////////////
    /// --- CONSTANTS
    ///////////////////////////////////////////////////////////////

    /// @notice Seconds in a week.
    uint256 public constant WEEK = 7 days;

    /// @notice vlSDT precision (18 decimals).
    uint256 public constant PRECISION = 1e18;

    /// @notice Boost registry for creating delegations.
    IBoostRegistry public immutable BOOST_REGISTRY;

    ////////////////////////////////////////////////////////////////
    /// --- STORAGE
    ///////////////////////////////////////////////////////////////

    /// @notice Governance address.
    address public governance;

    /// @notice Future governance for 2-step transfer.
    address public futureGovernance;

    /// @notice Fee collector address.
    address public feeCollector;

    /// @notice Fee in basis points (10000 = 100%).
    uint256 public feeBps;

    /// @notice Minimum order size in vlSDT.
    uint256 public minOrderAmount;

    /// @notice Minimum fill size in vlSDT.
    uint256 public minFillAmount;

    /// @notice Maximum duration in weeks.
    uint256 public maxDurationWeeks;

    /// @notice Sell listings by ID.
    mapping(uint256 => SellListing) internal _listings;

    /// @notice Buy offers by ID.
    mapping(uint256 => BuyOffer) internal _offers;

    /// @notice Next listing ID.
    uint256 public nextListingId;

    /// @notice Next offer ID.
    uint256 public nextOfferId;

    /// @notice Committed (listed but unfilled) vlSDT per seller.
    mapping(address => uint256) public committedBalance;

    ////////////////////////////////////////////////////////////////
    /// --- MODIFIERS
    ///////////////////////////////////////////////////////////////

    modifier onlyGovernance() {
        require(msg.sender == governance, AUTH_GOVERNANCE_ONLY());
        _;
    }

    ////////////////////////////////////////////////////////////////
    /// --- CONSTRUCTOR
    ///////////////////////////////////////////////////////////////

    constructor(
        address _boostRegistry,
        address _governance,
        address _feeCollector,
        uint256 _minOrderAmount,
        uint256 _minFillAmount,
        uint256 _maxDurationWeeks
    ) {
        require(_boostRegistry != address(0), ZERO_ADDRESS());
        require(_governance != address(0), ZERO_ADDRESS());

        BOOST_REGISTRY = IBoostRegistry(_boostRegistry);
        require(_maxDurationWeeks <= BOOST_REGISTRY.MAX_DURATION_WEEKS(), EXCEEDS_REGISTRY_MAX_DURATION());
        governance = _governance;
        feeCollector = _feeCollector;
        minOrderAmount = _minOrderAmount;
        minFillAmount = _minFillAmount;
        maxDurationWeeks = _maxDurationWeeks;

        // Start IDs at 1 so 0 means "not found"
        nextListingId = 1;
        nextOfferId = 1;
    }

    ////////////////////////////////////////////////////////////////
    /// --- GOVERNANCE
    ///////////////////////////////////////////////////////////////

    /// @notice Transfer governance (2-step).
    function transferGovernance(address _futureGovernance) external onlyGovernance {
        futureGovernance = _futureGovernance;
    }

    /// @notice Accept governance transfer.
    function acceptGovernance() external {
        require(msg.sender == futureGovernance, AUTH_GOVERNANCE_ONLY());
        address oldGovernance = governance;
        governance = futureGovernance;
        futureGovernance = address(0);
        emit GovernanceTransferred(oldGovernance, governance);
    }

    /// @notice Set fee in basis points (max 10000).
    function setFee(uint256 _feeBps) external onlyGovernance {
        require(_feeBps <= 10000, INVALID_FEE());
        emit FeeUpdated(feeBps, _feeBps);
        feeBps = _feeBps;
    }

    /// @notice Set fee collector.
    function setFeeCollector(address _feeCollector) external onlyGovernance {
        emit FeeCollectorUpdated(feeCollector, _feeCollector);
        feeCollector = _feeCollector;
    }

    /// @notice Set minimum order amount.
    function setMinOrderAmount(uint256 _minOrderAmount) external onlyGovernance {
        emit MinOrderAmountUpdated(minOrderAmount, _minOrderAmount);
        minOrderAmount = _minOrderAmount;
    }

    /// @notice Set minimum fill amount.
    function setMinFillAmount(uint256 _minFillAmount) external onlyGovernance {
        emit MinFillAmountUpdated(minFillAmount, _minFillAmount);
        minFillAmount = _minFillAmount;
    }

    /// @notice Set maximum duration in weeks.
    /// @dev Capped at the registry's MAX_DURATION_WEEKS to prevent creating orders
    ///      that the registry would reject.
    function setMaxDurationWeeks(uint256 _maxDurationWeeks) external onlyGovernance {
        require(_maxDurationWeeks <= BOOST_REGISTRY.MAX_DURATION_WEEKS(), EXCEEDS_REGISTRY_MAX_DURATION());
        emit MaxDurationWeeksUpdated(maxDurationWeeks, _maxDurationWeeks);
        maxDurationWeeks = _maxDurationWeeks;
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Get a sell listing by ID.
    /// @param listingId The listing ID.
    /// @return The sell listing struct.
    function getListing(uint256 listingId) external view returns (SellListing memory) {
        return _listings[listingId];
    }

    /// @notice Get a buy offer by ID.
    /// @param offerId The offer ID.
    /// @return The buy offer struct.
    function getOffer(uint256 offerId) external view returns (BuyOffer memory) {
        return _offers[offerId];
    }

    /// @notice Get remaining unfilled amount for a listing.
    /// @param listingId The listing ID.
    /// @return Remaining amount available to fill.
    function getListingRemaining(uint256 listingId) external view returns (uint256) {
        SellListing storage listing = _listings[listingId];
        return listing.amount - listing.filled;
    }

    /// @notice Get remaining unfilled amount for an offer.
    /// @param offerId The offer ID.
    /// @return Remaining amount available to fill.
    function getOfferRemaining(uint256 offerId) external view returns (uint256) {
        BuyOffer storage offer = _offers[offerId];
        return offer.amount - offer.filled;
    }

    ////////////////////////////////////////////////////////////////
    /// --- SELL LISTINGS
    ///////////////////////////////////////////////////////////////

    /// @notice Create a sell listing.
    /// @dev Payment token should be a standard ERC20. Exotic token mechanics are unsupported.
    /// @param amount vlSDT boost amount to sell.
    /// @param pricePerWeek Price per vlSDT per week.
    /// @param maxDuration Maximum weeks buyer can purchase.
    /// @param paymentToken Token to receive payment in.
    /// @param expiry Expiry timestamp (0 for no expiry).
    /// @return listingId The ID of the created listing.
    function createListing(
        uint256 amount,
        uint256 pricePerWeek,
        uint256 maxDuration,
        address paymentToken,
        uint256 expiry
    ) external nonReentrant returns (uint256 listingId) {
        // 1. Validate listing parameters.
        require(amount != 0, ZERO_AMOUNT());
        require(amount >= minOrderAmount, BELOW_MINIMUM());
        require(pricePerWeek != 0, ZERO_PRICE());
        require(maxDuration != 0 && maxDuration <= maxDurationWeeks, INVALID_DURATION());
        require(paymentToken != address(0), ZERO_ADDRESS());
        require(expiry == 0 || expiry > block.timestamp, INVALID_EXPIRY());
        require(amount <= type(uint128).max, VALUE_TOO_LARGE());
        require(pricePerWeek <= type(uint128).max, VALUE_TOO_LARGE());
        require(maxDuration <= type(uint32).max, VALUE_TOO_LARGE());
        require(expiry <= type(uint64).max, VALUE_TOO_LARGE());

        // 2. Verify marketplace authorization and seller delegation capacity.
        (bool approved, uint256 available) = BOOST_REGISTRY.operatorAndDelegableBalance(msg.sender, address(this));
        require(approved, NOT_OPERATOR());
        require(available >= committedBalance[msg.sender] + amount, EXCEEDS_AVAILABLE_CAPACITY());

        // 3. Reserve seller capacity so it cannot be over-listed.
        uint256 oldCommitted = committedBalance[msg.sender];
        committedBalance[msg.sender] = oldCommitted + amount;
        emit CommittedBalanceUpdated(msg.sender, oldCommitted, oldCommitted + amount, "listing_created");

        // 4. Allocate a new listing ID and persist listing data.
        listingId = nextListingId++;

        _listings[listingId] = SellListing({
            seller: msg.sender,
            paymentToken: paymentToken,
            amount: uint128(amount),
            filled: 0,
            pricePerWeek: uint128(pricePerWeek),
            maxDuration: uint32(maxDuration),
            expiry: uint64(expiry)
        });

        // 5. Emit the listing creation event.
        emit ListingCreated(listingId, msg.sender, amount, pricePerWeek, maxDuration, paymentToken);
    }

    /// @notice Cancel a sell listing.
    /// @param listingId The listing to cancel.
    function cancelListing(uint256 listingId) external nonReentrant {
        SellListing storage listing = _listings[listingId];

        // 1. Validate ownership and existing listing.
        require(listing.seller != address(0), LISTING_NOT_FOUND());
        require(listing.seller == msg.sender, NOT_OWNER());

        // 2. Release only the unfilled committed capacity.
        uint256 remaining = listing.amount - listing.filled;
        uint256 oldCommitted = committedBalance[listing.seller];
        committedBalance[listing.seller] = oldCommitted - remaining;
        emit CommittedBalanceUpdated(listing.seller, oldCommitted, oldCommitted - remaining, "listing_cancelled");

        // 3. Remove listing from storage and emit cancellation.
        delete _listings[listingId];
        emit ListingCancelled(listingId);
    }

    /// @notice Update a sell listing (unfilled portion only).
    /// @param listingId The listing to update.
    /// @param newAmount New total amount (must be >= filled).
    /// @param newPricePerWeek New price per week.
    function updateListing(
        uint256 listingId,
        uint256 newAmount,
        uint256 newPricePerWeek
    ) external nonReentrant {
        SellListing storage listing = _listings[listingId];

        // 1. Validate ownership and new listing parameters.
        require(listing.seller != address(0), LISTING_NOT_FOUND());
        require(listing.seller == msg.sender, NOT_OWNER());
        require(newAmount >= listing.filled, INSUFFICIENT_AMOUNT());
        require(newAmount >= minOrderAmount, BELOW_MINIMUM());
        require(newPricePerWeek != 0, ZERO_PRICE());
        require(newAmount <= type(uint128).max, VALUE_TOO_LARGE());
        require(newPricePerWeek <= type(uint128).max, VALUE_TOO_LARGE());

        uint256 oldRemaining = listing.amount - listing.filled;
        uint256 newRemaining = newAmount - listing.filled;

        // 2. If increasing remaining amount, re-check available delegation capacity.
        if (newRemaining > oldRemaining) {
            uint256 delta = newRemaining - oldRemaining;
            uint256 available = BOOST_REGISTRY.delegableBalance(msg.sender);
            require(available >= committedBalance[msg.sender] + delta, EXCEEDS_AVAILABLE_CAPACITY());
        }

        // 3. Recompute and persist committed capacity for seller.
        uint256 oldCommitted = committedBalance[msg.sender];
        uint256 newCommitted = oldCommitted - oldRemaining + newRemaining;
        committedBalance[msg.sender] = newCommitted;
        emit CommittedBalanceUpdated(msg.sender, oldCommitted, newCommitted, "listing_updated");

        // 4. Persist updated listing price/amount and emit update.
        listing.amount = uint128(newAmount);
        listing.pricePerWeek = uint128(newPricePerWeek);
        emit ListingUpdated(listingId, newAmount, newPricePerWeek);
    }

    ////////////////////////////////////////////////////////////////
    /// --- BUY OFFERS
    ///////////////////////////////////////////////////////////////

    /// @notice Create a buy offer with escrowed funds.
    /// @dev Assumes payment token transfers exact amounts (standard ERC20 behavior).
    /// @param amount vlSDT boost amount wanted.
    /// @param pricePerWeek Price per vlSDT per week willing to pay.
    /// @param duration Weeks of boost wanted.
    /// @param paymentToken Token to pay with.
    /// @param expiry Expiry timestamp (required).
    /// @return offerId The ID of the created offer.
    function createOffer(
        uint256 amount,
        uint256 pricePerWeek,
        uint256 duration,
        address paymentToken,
        uint256 expiry
    ) external nonReentrant returns (uint256 offerId) {
        // 1. Validate offer parameters.
        require(amount != 0, ZERO_AMOUNT());
        require(amount >= minOrderAmount, BELOW_MINIMUM());
        require(pricePerWeek != 0, ZERO_PRICE());
        require(duration != 0 && duration <= maxDurationWeeks, INVALID_DURATION());
        require(paymentToken != address(0), ZERO_ADDRESS());
        require(expiry > block.timestamp, INVALID_EXPIRY());
        require(amount <= type(uint128).max, VALUE_TOO_LARGE());
        require(pricePerWeek <= type(uint128).max, VALUE_TOO_LARGE());
        require(duration <= type(uint32).max, VALUE_TOO_LARGE());
        require(expiry <= type(uint64).max, VALUE_TOO_LARGE());

        // 2. Compute required escrow for full order.
        uint256 totalEscrow = amount * pricePerWeek * duration / PRECISION;
        require(totalEscrow != 0, ZERO_PAYMENT());

        // 3. Transfer escrow funds from buyer into marketplace custody.
        IERC20(paymentToken).safeTransferFrom(msg.sender, address(this), totalEscrow);

        // 4. Allocate offer ID and persist offer with explicit escrow accounting.
        offerId = nextOfferId++;

        _offers[offerId] = BuyOffer({
            buyer: msg.sender,
            paymentToken: paymentToken,
            amount: uint128(amount),
            filled: 0,
            pricePerWeek: uint128(pricePerWeek),
            duration: uint32(duration),
            expiry: uint64(expiry),
            escrowed: totalEscrow,
            escrowRemaining: totalEscrow
        });

        // 5. Emit creation and escrow snapshot events.
        emit OfferCreated(offerId, msg.sender, amount, pricePerWeek, duration, paymentToken);
        emit OfferEscrowUpdated(offerId, 0, totalEscrow);
    }

    /// @notice Cancel a buy offer and reclaim escrowed funds.
    /// @param offerId The offer to cancel.
    function cancelOffer(uint256 offerId) external nonReentrant {
        BuyOffer storage offer = _offers[offerId];

        // 1. Validate ownership and existing offer.
        require(offer.buyer != address(0), OFFER_NOT_FOUND());
        require(offer.buyer == msg.sender, NOT_OWNER());

        // 2. Snapshot remaining escrow to refund exactly what is still unspent.
        uint256 refund = offer.escrowRemaining;
        address paymentToken = offer.paymentToken;

        emit OfferEscrowUpdated(offerId, refund, 0);

        // 3. Remove offer state before external token transfer.
        delete _offers[offerId];

        // 4. Refund remaining escrow, then emit cancellation.
        if (refund > 0) {
            IERC20(paymentToken).safeTransfer(msg.sender, refund);
        }

        emit OfferCancelled(offerId, refund);
    }

    /// @notice Update a buy offer (unfilled portion only).
    /// @dev Adjusts escrow: collects additional deposit or refunds excess.
    /// @param offerId The offer to update.
    /// @param newAmount New total amount (must be >= filled).
    /// @param newPricePerWeek New price per week.
    function updateOffer(
        uint256 offerId,
        uint256 newAmount,
        uint256 newPricePerWeek
    ) external nonReentrant {
        BuyOffer storage offer = _offers[offerId];

        // 1. Validate ownership and new offer parameters.
        require(offer.buyer != address(0), OFFER_NOT_FOUND());
        require(offer.buyer == msg.sender, NOT_OWNER());
        require(newAmount >= offer.filled, INSUFFICIENT_AMOUNT());
        require(newAmount >= minOrderAmount, BELOW_MINIMUM());
        require(newPricePerWeek != 0, ZERO_PRICE());
        require(newAmount <= type(uint128).max, VALUE_TOO_LARGE());
        require(newPricePerWeek <= type(uint128).max, VALUE_TOO_LARGE());

        // 2. Recompute escrow needed for remaining fillable amount at new price.
        uint256 neededFunds = (newAmount - offer.filled) * newPricePerWeek * offer.duration / PRECISION;
        require(newAmount == offer.filled || neededFunds != 0, ZERO_PAYMENT());

        address paymentToken = offer.paymentToken;

        // 3. Adjust escrow: collect additional funds or refund excess.
        if (neededFunds > offer.escrowRemaining) {
            IERC20(paymentToken).safeTransferFrom(msg.sender, address(this), neededFunds - offer.escrowRemaining);
        } else if (neededFunds < offer.escrowRemaining) {
            IERC20(paymentToken).safeTransfer(msg.sender, offer.escrowRemaining - neededFunds);
        }

        // 4. Persist the new offer terms and escrow balances.
        uint256 oldEscrowRemaining = offer.escrowRemaining;

        offer.amount = uint128(newAmount);
        offer.pricePerWeek = uint128(newPricePerWeek);
        offer.escrowed = newAmount * newPricePerWeek * offer.duration / PRECISION;
        offer.escrowRemaining = neededFunds;

        // 5. Emit escrow delta and offer update events.
        emit OfferEscrowUpdated(offerId, oldEscrowRemaining, neededFunds);
        emit OfferUpdated(offerId, newAmount, newPricePerWeek);
    }

    ////////////////////////////////////////////////////////////////
    /// --- ORDER MATCHING
    ///////////////////////////////////////////////////////////////

    /// @notice Fill a sell listing (buyer action).
    /// @param listingId The listing to fill.
    /// @param fillAmount Amount of vlSDT boost to buy.
    /// @param duration Weeks of boost to purchase.
    /// @param maxTotalPayment Maximum total payment the buyer is willing to make (slippage protection).
    function fillListing(
        uint256 listingId,
        uint256 fillAmount,
        uint256 duration,
        uint256 maxTotalPayment
    ) external nonReentrant {
        SellListing storage listing = _listings[listingId];

        // 1. Validate listing state and requested fill parameters.
        require(listing.seller != address(0), LISTING_NOT_FOUND());
        require(listing.expiry == 0 || listing.expiry > block.timestamp, LISTING_EXPIRED());
        require(fillAmount >= minFillAmount, BELOW_MINIMUM());
        require(duration != 0 && duration <= listing.maxDuration, INVALID_DURATION());

        uint256 remaining = listing.amount - listing.filled;
        require(fillAmount <= remaining, INSUFFICIENT_AMOUNT());

        // 2. Re-validate seller authorization and current delegation capacity.
        (bool approved, uint256 available) =
            BOOST_REGISTRY.operatorAndDelegableBalance(listing.seller, address(this));
        require(approved, NOT_OPERATOR());
        require(available >= fillAmount, INSUFFICIENT_AMOUNT());

        // 3. Compute payment and fee with buyer slippage protection.
        uint256 totalPayment = fillAmount * listing.pricePerWeek * duration / PRECISION;
        require(totalPayment != 0, ZERO_PAYMENT());
        require(totalPayment <= maxTotalPayment, MAX_PAYMENT_EXCEEDED());
        uint256 fee = feeCollector != address(0) ? (totalPayment * feeBps) / 10000 : 0;
        uint256 sellerPayment = totalPayment - fee;

        // 4. Mark listing fill and release equivalent committed seller capacity.
        listing.filled = uint128(uint256(listing.filled) + fillAmount);
        uint256 oldCommitted = committedBalance[listing.seller];
        committedBalance[listing.seller] = oldCommitted - fillAmount;
        emit CommittedBalanceUpdated(listing.seller, oldCommitted, oldCommitted - fillAmount, "listing_filled");

        // 5. Transfer seller proceeds directly from buyer.
        IERC20(listing.paymentToken).safeTransferFrom(msg.sender, listing.seller, sellerPayment);

        // 6. Transfer protocol fee directly from buyer, if enabled.
        if (fee > 0) {
            IERC20(listing.paymentToken).safeTransferFrom(msg.sender, feeCollector, fee);
            emit FeeCollected(listing.paymentToken, fee);
        }

        // 7. Create the boost delegation from seller to buyer for chosen duration.
        uint256 endtime = _calculateEndtime(duration);
        BOOST_REGISTRY.boost(listing.seller, fillAmount, endtime, msg.sender);

        // 8. Emit trade execution event.
        emit ListingFilled(listingId, msg.sender, fillAmount, duration, totalPayment);
    }

    /// @notice Accept a buy offer (seller action).
    /// @param offerId The offer to accept.
    /// @param fillAmount Amount of vlSDT boost to sell.
    /// @param minTotalPayment Minimum total payment the seller is willing to accept (slippage protection).
    function acceptOffer(uint256 offerId, uint256 fillAmount, uint256 minTotalPayment) external nonReentrant {
        BuyOffer storage offer = _offers[offerId];

        // 1. Validate offer state and requested fill amount.
        require(offer.buyer != address(0), OFFER_NOT_FOUND());
        require(offer.expiry > block.timestamp, OFFER_EXPIRED());
        require(fillAmount >= minFillAmount, BELOW_MINIMUM());

        uint256 remaining = offer.amount - offer.filled;
        require(fillAmount <= remaining, INSUFFICIENT_AMOUNT());

        // 2. Verify seller authorization and delegation capacity.
        (bool approved, uint256 available) = BOOST_REGISTRY.operatorAndDelegableBalance(msg.sender, address(this));
        require(approved, NOT_OPERATOR());
        require(available >= fillAmount, INSUFFICIENT_AMOUNT());

        // 3. Compute gross payment/fee from escrow with seller slippage protection.
        uint256 totalPayment = fillAmount * offer.pricePerWeek * offer.duration / PRECISION;
        require(totalPayment != 0, ZERO_PAYMENT());
        require(totalPayment >= minTotalPayment, MIN_PAYMENT_NOT_MET());
        uint256 fee = feeCollector != address(0) ? (totalPayment * feeBps) / 10000 : 0;
        uint256 sellerPayment = totalPayment - fee;

        // 4. Update fill counters and decrement escrow by exact paid amount.
        uint256 oldEscrowRemaining = offer.escrowRemaining;
        offer.filled = uint128(uint256(offer.filled) + fillAmount);
        offer.escrowRemaining = oldEscrowRemaining - totalPayment;
        emit OfferEscrowUpdated(offerId, oldEscrowRemaining, offer.escrowRemaining);

        // 5. Pay seller from escrowed funds.
        IERC20(offer.paymentToken).safeTransfer(msg.sender, sellerPayment);

        // 6. Transfer fee from escrow, if enabled.
        if (fee > 0) {
            IERC20(offer.paymentToken).safeTransfer(feeCollector, fee);
            emit FeeCollected(offer.paymentToken, fee);
        }

        // 7. Create delegation from seller to buyer for offer duration.
        uint256 endtime = _calculateEndtime(offer.duration);
        BOOST_REGISTRY.boost(msg.sender, fillAmount, endtime, offer.buyer);

        // 8. Emit offer acceptance event.
        emit OfferAccepted(offerId, msg.sender, fillAmount, totalPayment);
    }

    ////////////////////////////////////////////////////////////////
    /// --- INTERNAL FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Calculate week-aligned endtime for delegation.
    /// @param durationWeeks Number of weeks.
    /// @return endtime Week-aligned end timestamp.
    function _calculateEndtime(uint256 durationWeeks) internal view returns (uint256 endtime) {
        // 1. Round current timestamp up to the next week boundary.
        uint256 nextWeek = ((block.timestamp + WEEK - 1) / WEEK) * WEEK;
        // 2. Add requested duration (in weeks) to derive delegation endtime.
        endtime = nextWeek + (durationWeeks * WEEK);
    }
}
