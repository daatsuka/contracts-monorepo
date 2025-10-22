// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IChainlinkFeed} from "src/interfaces/IChainlinkFeed.sol";
import {ICurvePool} from "src/interfaces/ICurvePool.sol";
import {IOracle} from "src/interfaces/IOracle.sol";

/// @title BaseOracle
/// @author Stake DAO
/// @custom:github @stake-dao
/// @custom:contact contact@stakedao.org
abstract contract BaseOracle is IOracle {
    ///////////////////////////////////////////////////////////////
    // --- IMMUTABLES & STORAGE
    ///////////////////////////////////////////////////////////////

    /// @notice Address of the Curve pool the LP token belongs to
    address public immutable CURVE_POOL;

    /// @notice Loan asset of the lending market (e.g., USDC, crvUSD).
    IERC20Metadata public immutable LOAN_ASSET;
    /// @notice Price feed for the loan asset.
    IChainlinkFeed public immutable LOAN_ASSET_FEED;
    /// @notice Decimals of the loan asset price feed.
    uint8 public immutable LOAN_ASSET_FEED_DECIMALS;
    /// @notice Heartbeat for the loan asset price feed.
    uint256 public immutable LOAN_ASSET_FEED_HEARTBEAT;

    /// @notice Lending protocols expect the price to be scaled to a specific precision
    ///         by `ORACLE_BASE_EXPONENT` and adjusted for the difference in token decimals between
    ///         the loan asset (debt unit) and the collateral asset (wrapped Curve LP token).
    /// @dev    The scale factor calculation follows this exact approach:
    ///         SCALE_FACTOR = 1e(baseExponent + loanDecimals + loanFeedDecimals - collateralDecimals)
    ///         Note: token0→USD hop price feed decimals do not appear here; they cancel out inside the
    ///     price() computation where each hop multiplies by the feed and immediately divides by 10^feedDecimals.
    uint256 internal immutable SCALE_FACTOR;
    /// @notice Decimals of the returned price.
    /// @dev Equals `ORACLE_BASE_EXPONENT + decimals(loanAsset) - 18` (Curve LPs have 18 decimals).
    uint8 internal immutable ORACLE_DECIMALS;
    /// @notice Base exponent used to scale the price. Protocol specific.
    uint256 public immutable ORACLE_BASE_EXPONENT;

    /// @notice Feeds that turn token0 into USD (ordered hops).
    IChainlinkFeed[] public token0ToUsdFeeds;
    /// @notice Heartbeats for each token0 to USD feed.
    uint256[] public token0ToUsdHeartbeats;

    ///////////////////////////////////////////////////////////////
    // --- ERRORS
    ///////////////////////////////////////////////////////////////

    error InvalidPrice();
    error InvalidDecimals();
    error ZeroAddress();
    error ZeroUint256();
    error ArrayLengthMismatch();
    error LoanAssetFeedRequired();

    ///////////////////////////////////////////////////////////////
    // --- CONSTRUCTOR
    ///////////////////////////////////////////////////////////////

    /// @param _curvePool Address of the Crypto-swap pool. The LP token of the pool is the base asset of the oracle.
    /// @param _loanAsset Address of the loan asset. This is the quote asset of the oracle.
    /// @param _loanAssetFeed Chainlink feed for the loan asset if needed (e.g., USDC/USD, crvUSD/USD, USDT/USD, etc.).
    /// @param _loanAssetFeedHeartbeat Max seconds between two updates of the loan asset feed.
    /// @param _token0ToUsdFeeds Ordered feeds to convert token0 to USD.
    /// @param _token0ToUsdHeartbeats Max seconds between two updates of each feed.
    /// @param _baseExponent Base exponent used to scale the price. Protocol specific.
    /// @custom:reverts ZeroAddress if `_curvePool`, `_loanAsset` is the zero address.
    /// @custom:reverts ZeroUint256 if `_loanAssetFeedHeartbeat` is zero.
    /// @custom:reverts ArrayLengthMismatch if `_token0ToUsdFeeds` and `_token0ToUsdHeartbeats` have different lengths.
    /// @dev If `_loanAssetFeed` is the zero address, it means that the loan asset is the coin0 of the pool.
    ///      In this case, there is no need to set up the loan asset feed data (_loanAssetFeed, _loanAssetFeedDecimals, _loanAssetFeedHeartbeat).
    constructor(
        address _curvePool,
        address _loanAsset,
        address _loanAssetFeed,
        uint256 _loanAssetFeedHeartbeat,
        address[] memory _token0ToUsdFeeds,
        uint256[] memory _token0ToUsdHeartbeats,
        uint256 _baseExponent
    ) {
        require(_curvePool != address(0), ZeroAddress());
        require(_loanAsset != address(0), ZeroAddress());
        require(_token0ToUsdFeeds.length == _token0ToUsdHeartbeats.length, ArrayLengthMismatch());

        CURVE_POOL = _curvePool;
        LOAN_ASSET = IERC20Metadata(_loanAsset);

        // Set up the loan asset feed data if needed
        bool isCoin0LoanAsset = (_loanAssetFeed == address(0) && _loanAssetFeedHeartbeat == 0);
        if (isCoin0LoanAsset) {
            // Validate that coin0 actually equals loan asset. If so, we can avoid setting up the loan asset feed data
            require(ICurvePool(_curvePool).coins(0) == _loanAsset, LoanAssetFeedRequired());
        } else {
            // Set up feeds for conversion case
            require(_loanAssetFeed != address(0), ZeroAddress());
            require(_loanAssetFeedHeartbeat != 0, ZeroUint256());
            LOAN_ASSET_FEED = IChainlinkFeed(_loanAssetFeed);
            LOAN_ASSET_FEED_DECIMALS = IChainlinkFeed(_loanAssetFeed).decimals();
            LOAN_ASSET_FEED_HEARTBEAT = _loanAssetFeedHeartbeat;
        }

        uint256 loanDecimals = IERC20Metadata(_loanAsset).decimals();
        require(loanDecimals > 0, InvalidDecimals());

        // Scale factor calculation following this exact approach:
        // SCALE_FACTOR = 1e(baseExponent + dQ1 + fpQ1 + fpQ2 - dB1 - fpB1 - fpB2)
        //
        // In our case:
        // - dQ1 = loan asset decimals
        // - fpQ1 = loan asset feed decimals (only one quote feed)
        // - fpQ2 = 0 (no second quote feed)
        // - dB1 = collateral token decimals (always 18 for Curve LP tokens)
        // - fpB1, fpB2, etc. = token0ToUsdFeeds decimals (base feeds). These cancel within price().
        //
        // SCALE_FACTOR = 1e(baseExponent + loanDecimals + loanFeedDecimals - collateralDecimals)
        uint256 collateralDecimals = 18;
        ORACLE_BASE_EXPONENT = _baseExponent;
        SCALE_FACTOR = 10 ** (_baseExponent + loanDecimals + LOAN_ASSET_FEED_DECIMALS - collateralDecimals);
        ORACLE_DECIMALS = uint8(_baseExponent + loanDecimals - collateralDecimals);

        // Set the conversion feeds required to denominate token0 in loan asset (hop-by-hop) if needed
        for (uint256 i; i < _token0ToUsdFeeds.length; i++) {
            // Each hop must be a real Chainlink feed and have a non-zero heartbeat
            require(_token0ToUsdFeeds[i] != address(0), ZeroAddress());
            require(_token0ToUsdHeartbeats[i] != 0, ZeroUint256());

            token0ToUsdFeeds.push(IChainlinkFeed(_token0ToUsdFeeds[i]));
            token0ToUsdHeartbeats.push(_token0ToUsdHeartbeats[i]);
        }
    }

    /// @notice Price of 1 LP token in the loan asset.
    /// @dev Returned decimals = ORACLE_BASE_EXPONENT + decimals(loanAsset) − 18 (Curve LPs use 18 decimals).
    function price() external view returns (uint256) {
        uint256 lpInCoin0 = _getLpPriceInCoin0();
        //      (18 decimals)            └─ raw LP price in token0 terms

        // If there is no loan asset feed, it means token0 equals loan asset,
        // so we can scale the returned price directly
        if (LOAN_ASSET_FEED == IChainlinkFeed(address(0))) {
            return Math.mulDiv(lpInCoin0, SCALE_FACTOR, 1e18);
        }

        // Numerator: LP price in token0 × all token0→USD feeds (keep raw feed decimals)
        uint256 numerator = lpInCoin0;
        uint256 length = token0ToUsdFeeds.length;
        for (uint256 i; i < length; i++) {
            uint256 feedPrice = _fetchFeedPrice(token0ToUsdFeeds[i], token0ToUsdHeartbeats[i]);
            uint256 feedDecimals = token0ToUsdFeeds[i].decimals();
            numerator = Math.mulDiv(numerator, feedPrice, 10 ** feedDecimals);
        }

        // Denominator: loan asset feed price (USD per loan asset)
        uint256 denominator = _fetchFeedPrice(LOAN_ASSET_FEED, LOAN_ASSET_FEED_HEARTBEAT);

        // Apply scale factor and cancel lpInCoin0's 1e18
        // lpInCoin0 is 18-decimal; SCALE_FACTOR already normalizes feed precisions to the
        // baseExponent + loanDecimals − collateralDecimals target. Divide by 1e18 to remove lpInCoin0's
        // extra 18-dec so the final result matches the expected scaling.
        return Math.mulDiv(numerator, SCALE_FACTOR, denominator) / 1e18;
    }

    /// @notice Decimals of the returned price.
    /// @dev Equals ORACLE_BASE_EXPONENT + decimals(loanAsset) − 18 (Curve LPs have 18 decimals).
    function decimals() external view returns (uint8) {
        return ORACLE_DECIMALS;
    }

    /// @notice Fetches the price from a Chainlink feed
    /// @param feed The Chainlink feed to fetch the price from.
    /// @param maxStale The maximum number of seconds since the last update of the feed.
    /// @return price The raw price returned by the feed (native feed decimals).
    /// @custom:reverts InvalidPrice if the price fetched from the Chainlink feeds are invalid (not positive) or stale.
    function _fetchFeedPrice(IChainlinkFeed feed, uint256 maxStale) internal view returns (uint256) {
        (, int256 latestPrice,, uint256 updatedAt,) = feed.latestRoundData();
        require(latestPrice > 0 && updatedAt > block.timestamp - maxStale, InvalidPrice());
        return uint256(latestPrice);
    }

    ///////////////////////////////////////////////////////////////
    // --- VIRTUAL FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Gets the LP token price in token0 terms
    /// @return lpPrice The LP token price in token0 terms (18 decimals)
    function _getLpPriceInCoin0() internal view virtual returns (uint256);
}

/*
──────────────────────────────────────────────────────────────────────────────
EXAMPLES – how to build the **token0 → USD** feed chain
──────────────────────────────────────────────────────────────────────────────
The critical constructor inputs are the two *parallel* arrays:

    address[]  token0ToUsdFeeds
    uint256[]  token0ToUsdHeartbeats

Each element `feeds[i]` converts the *output* of the previous hop into the
*input* of the next hop, until the value is finally expressed in **USD**. For
lending markets that borrow **USDC**, you then pass the USDC/USD feed via the
dedicated `loanAssetFeed` parameter.

IMPORTANT: The oracle uses Curve's `lp_price()` for conservative pricing.
When token0 = loan asset, no external feeds are required for optimal gas efficiency.

---------------------------------------------------------------------
1.  TriCrypto-USDC pool  → token0 = USDC
---------------------------------------------------------------------
• Pool assets: USDC, wBTC, WETH
• token0 = USDC (loan asset)
• No conversion needed: direct pricing

      token0ToUsdFeeds       = []                    // Empty array
      token0ToUsdHeartbeats  = []                    // Empty array
      loanAssetFeed          = address(0)            // No feed needed

The oracle fetches the LP price directly from Curve's `lp_price()` and scales it.

---------------------------------------------------------------------
2.  TriCrypto-USDT pool  (USDT / wBTC / WETH)   → token0 = USDT
---------------------------------------------------------------------
• Pool assets: USDT, wBTC, WETH
• token0 = USDT (≠ loan asset USDC)
• Need to convert USDT → USD → USDC

      token0ToUsdFeeds       = [USDT/USD feed]
      token0ToUsdHeartbeats  = [1 days]
      loanAssetFeed          = USDC/USD feed
      loanAssetHeartbeat     = 1 days

The USDT/USD feed is mandatory so the oracle reacts to any USDT de-peg.

---------------------------------------------------------------------
3.  WETH / RSUP pool  → token0 = WETH
---------------------------------------------------------------------
• Pool assets: WETH, RSUP
• token0 = WETH (≠ loan asset USDC)
• WETH is a **1:1 non-rebasing wrapper** around ETH
• Need to convert WETH → ETH → USD → USDC

      token0ToUsdFeeds       = [ETH/USD feed]        // Skip WETH/ETH hop (1:1)
      token0ToUsdHeartbeats  = [1 days]
      loanAssetFeed          = USDC/USD feed
      loanAssetHeartbeat     = 1 days

Because WETH unwraps 1:1 into ETH, the single ETH/USD feed converts token0 to USD.

---------------------------------------------------------------------
4.  swETH / frxETH pool  → token0 = swETH
---------------------------------------------------------------------
• Pool assets: swETH, frxETH
• token0 = swETH (≠ loan asset USDC)
• swETH is a liquid staking derivative of ETH
• Need to convert swETH → ETH → USD → USDC (because there is no swETH/USD feed)

      token0ToUsdFeeds       = [swETH/ETH feed, ETH/USD feed]
      token0ToUsdHeartbeats  = [1 days, 1 days]
      loanAssetFeed          = USDC/USD feed
      loanAssetHeartbeat     = 1 days

The oracle converts swETH to USDC via the hop chain: swETH → ETH → USD → USDC.
This handles the case where liquid staking derivatives don't have direct USD feeds.

---------------------------------------------------------------------
5.  FRAX / USDC pool  → token0 = FRAX
---------------------------------------------------------------------
• Pool assets: FRAX, USDC
• token0 = FRAX (≠ loan asset USDC)
• Need to convert FRAX → USD → USDC

      token0ToUsdFeeds       = [FRAX/USD feed]
      token0ToUsdHeartbeats  = [1 days]
      loanAssetFeed          = USDC/USD feed
      loanAssetHeartbeat     = 1 days

The oracle converts FRAX to USDC to handle potential FRAX de-peg scenarios.
*/
