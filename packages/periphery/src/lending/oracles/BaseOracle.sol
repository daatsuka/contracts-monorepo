// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IChainlinkFeed} from "src/lending/interfaces/IChainlinkFeed.sol";
import {ICurvePool} from "@strategies/src/interfaces/ICurvePool.sol";
import {IOracle} from "src/lending/interfaces/IOracle.sol";

/// @title BaseOracle
/// @author Stake DAO
/// @custom:github @stake-dao
/// @custom:contact contact@stakedao.org
abstract contract BaseOracle is IOracle {
    ///////////////////////////////////////////////////////////////
    // --- IMMUTABLES & STORAGE
    ///////////////////////////////////////////////////////////////

    /// @notice Address of the base asset this oracle prices.
    address public immutable BASE_ASSET;
    /// @notice Address of the quote asset the price is expressed in.
    address public immutable QUOTE_ASSET;
    /// @notice Price feed for the quote asset.
    IChainlinkFeed public immutable QUOTE_ASSET_FEED;
    /// @notice Exponent used to scale the price to match the protocol's expected precision.
    uint256 public immutable ORACLE_SCALING_EXPONENT;
    /// @notice Feeds that turn token0 into USD (ordered hops).
    IChainlinkFeed[] public token0ToUsdFeeds;
    /// @notice Heartbeats for each token0 to USD feed.
    uint256[] public token0ToUsdHeartbeats;

    /// @notice Lending protocols expect the price to be scaled to a specific precision
    ///         by `ORACLE_SCALING_EXPONENT` and adjusted for the difference in token decimals between
    ///         the quote asset (debt unit) and the collateral asset (wrapped Curve LP token).
    /// @dev    The scale factor calculation follows this exact approach:
    ///         SCALE_FACTOR = 1e(scalingExponent + quoteDecimals + quoteFeedDecimals - collateralDecimals)
    ///         Note: token0→USD hop price feed decimals do not appear here; they cancel out inside the
    ///     price() computation where each hop multiplies by the feed and immediately divides by 10^feedDecimals.
    uint256 internal immutable SCALE_FACTOR;
    /// @notice Decimals of the returned price.
    /// @dev Equals `ORACLE_SCALING_EXPONENT + decimals(quoteAsset) - 18` (Curve LPs have 18 decimals).
    uint8 internal immutable ORACLE_DECIMALS;
    /// @notice Decimals of the quote asset price feed.
    uint8 internal immutable QUOTE_ASSET_FEED_DECIMALS;
    /// @notice Heartbeat for the quote asset price feed.
    uint256 internal immutable QUOTE_ASSET_FEED_HEARTBEAT;

    ///////////////////////////////////////////////////////////////
    // --- ERRORS
    ///////////////////////////////////////////////////////////////

    error InvalidPrice();
    error InvalidDecimals();
    error ZeroAddress();
    error ZeroUint256();
    error ArrayLengthMismatch();
    error QuoteAssetFeedRequired();

    ///////////////////////////////////////////////////////////////
    // --- CONSTRUCTOR
    ///////////////////////////////////////////////////////////////

    /// @param _curvePool Address of the Crypto-swap pool. The LP token of the pool is the base asset of the oracle.
    /// @param _quoteAsset Address of the quote asset.
    /// @param _quoteAssetFeed Chainlink feed for the quote asset if needed (e.g., USDC/USD, crvUSD/USD, USDT/USD, etc.).
    /// @param _quoteAssetFeedHeartbeat Max seconds between two updates of the quote asset feed.
    /// @param _token0ToUsdFeeds Ordered feeds to convert token0 to USD.
    /// @param _token0ToUsdHeartbeats Max seconds between two updates of each feed.
    /// @param _scalingExponent The exponent used to scale the price. Protocol specific.
    /// @custom:reverts ZeroAddress if `_curvePool`, `_quoteAsset` is the zero address.
    /// @custom:reverts ZeroUint256 if `_quoteAssetFeedHeartbeat` is zero.
    /// @custom:reverts ArrayLengthMismatch if `_token0ToUsdFeeds` and `_token0ToUsdHeartbeats` have different lengths.
    /// @dev If `_quoteAssetFeed` is the zero address, it means that the quote asset is the coin0 of the pool.
    ///      In this case, there is no need to set up the quote asset feed data (_quoteAssetFeed, _quoteAssetFeedDecimals, _quoteAssetFeedHeartbeat).
    constructor(
        address _curvePool,
        address _quoteAsset,
        address _quoteAssetFeed,
        uint256 _quoteAssetFeedHeartbeat,
        address[] memory _token0ToUsdFeeds,
        uint256[] memory _token0ToUsdHeartbeats,
        uint256 _scalingExponent
    ) {
        require(_curvePool != address(0), ZeroAddress());
        require(_quoteAsset != address(0), ZeroAddress());
        require(_token0ToUsdFeeds.length == _token0ToUsdHeartbeats.length, ArrayLengthMismatch());

        BASE_ASSET = _curvePool;
        QUOTE_ASSET = _quoteAsset;

        // Set up the quote asset feed data if needed
        bool isCoin0QuoteAsset = (_quoteAssetFeed == address(0) && _quoteAssetFeedHeartbeat == 0);
        if (isCoin0QuoteAsset) {
            // Validate that coin0 actually equals quote asset. If so, we can avoid setting up the quote asset feed data
            require(ICurvePool(_curvePool).coins(0) == _quoteAsset, QuoteAssetFeedRequired());
        } else {
            // Set up feeds for conversion case
            require(_quoteAssetFeed != address(0), ZeroAddress());
            require(_quoteAssetFeedHeartbeat != 0, ZeroUint256());
            QUOTE_ASSET_FEED = IChainlinkFeed(_quoteAssetFeed);
            QUOTE_ASSET_FEED_DECIMALS = IChainlinkFeed(_quoteAssetFeed).decimals();
            QUOTE_ASSET_FEED_HEARTBEAT = _quoteAssetFeedHeartbeat;
        }

        uint256 quoteDecimals = IERC20Metadata(_quoteAsset).decimals();
        require(quoteDecimals > 0, InvalidDecimals());

        // Scale factor calculation following this exact approach:
        // SCALE_FACTOR = 1e(scalingExponent + dQ1 + fpQ1 + fpQ2 - dB1 - fpB1 - fpB2)
        //
        // In our case:
        // - dQ1 = quote asset decimals
        // - fpQ1 = quote asset feed decimals (only one quote feed)
        // - fpQ2 = 0 (no second quote feed)
        // - dB1 = collateral token decimals (always 18 for Curve LP tokens)
        // - fpB1, fpB2, etc. = token0ToUsdFeeds decimals (base feeds). These cancel within price().
        //
        // SCALE_FACTOR = 1e(scalingExponent + quoteDecimals + quoteFeedDecimals - collateralDecimals)
        uint256 collateralDecimals = 18;
        ORACLE_SCALING_EXPONENT = _scalingExponent;
        SCALE_FACTOR = 10 ** (_scalingExponent + quoteDecimals + QUOTE_ASSET_FEED_DECIMALS - collateralDecimals);
        ORACLE_DECIMALS = uint8(_scalingExponent + quoteDecimals - collateralDecimals);

        // Set the conversion feeds required to denominate token0 in quote asset (hop-by-hop) if needed
        for (uint256 i; i < _token0ToUsdFeeds.length; i++) {
            // Each hop must be a real Chainlink feed and have a non-zero heartbeat
            require(_token0ToUsdFeeds[i] != address(0), ZeroAddress());
            require(_token0ToUsdHeartbeats[i] != 0, ZeroUint256());

            token0ToUsdFeeds.push(IChainlinkFeed(_token0ToUsdFeeds[i]));
            token0ToUsdHeartbeats.push(_token0ToUsdHeartbeats[i]);
        }
    }

    /// @notice Price of 1 LP token in the quote asset.
    /// @dev Returned decimals = ORACLE_SCALING_EXPONENT + decimals(quoteAsset) − 18 (Curve LPs use 18 decimals).
    function price() external view returns (uint256) {
        uint256 lpInCoin0 = _getLpPriceInCoin0();
        //      (18 decimals)            └─ raw LP price in token0 terms

        // If there is no quote asset feed, it means token0 equals quote asset,
        // so we can scale the returned price directly
        if (QUOTE_ASSET_FEED == IChainlinkFeed(address(0))) {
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

        // Denominator: quote asset feed price (USD per quote asset)
        uint256 denominator = _fetchFeedPrice(QUOTE_ASSET_FEED, QUOTE_ASSET_FEED_HEARTBEAT);

        // Apply scale factor and cancel lpInCoin0's 1e18
        // lpInCoin0 is 18-decimal; SCALE_FACTOR already normalizes feed precisions to the
        // scalingExponent + quoteDecimals − collateralDecimals target. Divide by 1e18 to remove lpInCoin0's
        // extra 18-dec so the final result matches the expected scaling.
        return Math.mulDiv(numerator, SCALE_FACTOR, denominator) / 1e18;
    }

    /// @notice Decimals of the returned price.
    /// @dev Equals ORACLE_SCALING_EXPONENT + decimals(quoteAsset) − 18 (Curve LPs have 18 decimals).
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
dedicated `quoteAssetFeed` parameter.

IMPORTANT: The oracle uses Curve's `lp_price()` for conservative pricing.
When token0 = quote asset, no external feeds are required for optimal gas efficiency.

---------------------------------------------------------------------
1.  TriCrypto-USDC pool  → token0 = USDC
---------------------------------------------------------------------
• Pool assets: USDC, wBTC, WETH
• token0 = USDC (quote asset)
• No conversion needed: direct pricing

      token0ToUsdFeeds       = []                    // Empty array
      token0ToUsdHeartbeats  = []                    // Empty array
      quoteAssetFeed          = address(0)            // No feed needed

The oracle fetches the LP price directly from Curve's `lp_price()` and scales it.

---------------------------------------------------------------------
2.  TriCrypto-USDT pool  (USDT / wBTC / WETH)   → token0 = USDT
---------------------------------------------------------------------
• Pool assets: USDT, wBTC, WETH
• token0 = USDT (≠ quote asset USDC)
• Need to convert USDT → USD → USDC

      token0ToUsdFeeds       = [USDT/USD feed]
      token0ToUsdHeartbeats  = [1 days]
      quoteAssetFeed          = USDC/USD feed
      quoteAssetHeartbeat     = 1 days

The USDT/USD feed is mandatory so the oracle reacts to any USDT de-peg.

---------------------------------------------------------------------
3.  WETH / RSUP pool  → token0 = WETH
---------------------------------------------------------------------
• Pool assets: WETH, RSUP
• token0 = WETH (≠ quote asset USDC)
• WETH is a **1:1 non-rebasing wrapper** around ETH
• Need to convert WETH → ETH → USD → USDC

      token0ToUsdFeeds       = [ETH/USD feed]        // Skip WETH/ETH hop (1:1)
      token0ToUsdHeartbeats  = [1 days]
      quoteAssetFeed          = USDC/USD feed
      quoteAssetHeartbeat     = 1 days

Because WETH unwraps 1:1 into ETH, the single ETH/USD feed converts token0 to USD.

---------------------------------------------------------------------
4.  swETH / frxETH pool  → token0 = swETH
---------------------------------------------------------------------
• Pool assets: swETH, frxETH
• token0 = swETH (≠ quote asset USDC)
• swETH is a liquid staking derivative of ETH
• Need to convert swETH → ETH → USD → USDC (because there is no swETH/USD feed)

      token0ToUsdFeeds       = [swETH/ETH feed, ETH/USD feed]
      token0ToUsdHeartbeats  = [1 days, 1 days]
      quoteAssetFeed          = USDC/USD feed
      quoteAssetHeartbeat     = 1 days

The oracle converts swETH to USDC via the hop chain: swETH → ETH → USD → USDC.
This handles the case where liquid staking derivatives don't have direct USD feeds.

---------------------------------------------------------------------
5.  FRAX / USDC pool  → token0 = FRAX
---------------------------------------------------------------------
• Pool assets: FRAX, USDC
• token0 = FRAX (≠ quote asset USDC)
• Need to convert FRAX → USD → USDC

      token0ToUsdFeeds       = [FRAX/USD feed]
      token0ToUsdHeartbeats  = [1 days]
      quoteAssetFeed          = USDC/USD feed
      quoteAssetHeartbeat     = 1 days

The oracle converts FRAX to USDC to handle potential FRAX de-peg scenarios.
*/
