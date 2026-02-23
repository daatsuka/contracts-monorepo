// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

import {ExternalUniversal} from "./ExternalUniversal.sol";

/// @notice Generic third-party addresses not tied to any supported protocol. Excluded from generated outputs.
library External {
    address internal constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address internal constant USDT = 0xdAC17F958D2ee523a2206206994597C13D831ec7;
    address internal constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address internal constant WSTETH = 0x7f39C581F595B53c5cb19bD0b3f8dA6c935E2Ca0;
    address internal constant WBTC = 0x2260FAC5E5542a773Aa44fBCfeDf7C193bc2C599;
    address internal constant CBBTC = 0xcbB7C0000aB88B473b1f5aFd9ef808440eed33Bf;
    address internal constant TBTC = 0x18084fbA666a33d37592fA2633fD49a74DD93a88;
    address internal constant FRXUSD = 0xCAcd6fd266aF91b8AeD52aCCc382b4e165586E29;
    /// @notice WBTC18 is a wrapper around WBTC with 18 decimals (vs 8 for WBTC)
    /// @dev Required for gauge rewards to avoid precision loss with 8-decimal tokens
    address internal constant WBTC18 = 0xe065Bc161b90C9C4Bba2de7F1E194b70A3267c47;
    address internal constant ETH_ERC20_PLACEHOLDER = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    // DEPLOYER
    address internal constant CREATE2_FACTORY = ExternalUniversal.CREATE2_FACTORY;
    address internal constant CREATE3_FACTORY = ExternalUniversal.CREATEX_FACTORY;

    // SAFE
    address internal constant SAFE_PROXY_FACTORY = ExternalUniversal.SAFE_PROXY_FACTORY;
    address internal constant SAFE_SINGLETON = ExternalUniversal.SAFE_SINGLETON;
    address internal constant SAFE_L2_SINGLETON = ExternalUniversal.SAFE_L2_SINGLETON;
    address internal constant SAFE_FALLBACK_HANDLER = ExternalUniversal.SAFE_FALLBACK_HANDLER;

    // LayerZero
    address internal constant LAYERZERO_ENDPOINT = ExternalUniversal.LAYERZERO_ENDPOINT;

    // Chainlink
    address internal constant CHAINLINK_USDC_USD_PRICE_FEED = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6;
    address internal constant CHAINLINK_USDT_USD_PRICE_FEED = 0x3E7d1eAB13ad0104d2750B8863b489D65364e32D;
    address internal constant CHAINLINK_CRVUSD_USD_PRICE_FEED = 0xEEf0C605546958c1f899b6fB336C20671f9cD49F;
    address internal constant CHAINLINK_ETH_USD_PRICE_FEED = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    address internal constant CHAINLINK_CRV_USD_PRICE_FEED = 0xCd627aA160A6fA45Eb793D19Ef54f5062F20f33f;

    // Pyth
    address internal constant PYTH_CORE = 0x4305FB66699C3B2702D4d05CF36551390A4c69C6;
}
