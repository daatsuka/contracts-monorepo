// SPDX-License-Identifier: UNLICENSED
pragma solidity >=0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {CurveStableswapOracleV2} from "src/lending/oracles/v2/CurveStableswapOracleV2.sol";
import {CurveStableswapOracle} from "src/lending/oracles/CurveStableswapOracle.sol";

contract OraclesRegressionTest is Test {
    uint256 internal constant SCALING_EXPONENT = 36;

    struct PoolConfig {
        string name;
        address curvePool;
        address loanAsset;
        address quoteAssetFeed;
        uint256 quoteAssetFeedHeartbeat;
        address[] denomToUsdFeeds;
        uint256[] denomToUsdHeartbeats;
    }

    address internal constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address internal constant USDC_USD_FEED = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6;
    address internal constant USDT_USD_FEED = 0x3E7d1eAB13ad0104d2750B8863b489D65364e32D;
    address internal constant ETH_USD_FEED = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    address internal constant CRV_USD_FEED = 0xCd627aA160A6fA45Eb793D19Ef54f5062F20f33f;
    address internal constant FRXUSD_USD_FEED = 0x9B4a96210bc8D9D55b1908B465D8B0de68B7fF83;
    address internal constant PYUSD_USD_FEED = 0x8f1dF6D7F2db73eECE86a18b4381F4707b918FB1;
    address internal constant TBTC_USD_FEED = 0x8350b7De6a6a2C1368E7D4Bd968190e13E354297;
    address internal constant MUSDUSD_FEED = 0xc90E3460424fb8ea79775089E9053113FEE34Ed0;
    address internal constant CBTC_USD_FEED = 0x2665701293fCbEB223D11A08D826563EDcCE423A;

    uint256 internal constant HEARTBEAT_1D = 1 days;
    uint256 internal constant HEARTBEAT_1H = 1 hours;

    function setUp() public {
        vm.createSelectFork("mainnet", 23_733_845); // Wed, 5 Nov 2025 14:59:23 +0000
    }

    function test_fork_allConfiguredMarkets() external {
        PoolConfig[] memory pools = _regressionPools();
        for (uint256 i; i < pools.length; i++) {
            _assertOracleParity(pools[i]);
        }
    }

    function _assertOracleParity(PoolConfig memory pool) internal {
        CurveStableswapOracle oracle = new CurveStableswapOracle(
            pool.curvePool,
            pool.loanAsset,
            pool.quoteAssetFeed,
            pool.quoteAssetFeedHeartbeat,
            pool.denomToUsdFeeds,
            pool.denomToUsdHeartbeats,
            SCALING_EXPONENT
        );

        CurveStableswapOracleV2 oracleV2 = new CurveStableswapOracleV2(
            pool.curvePool,
            pool.loanAsset,
            pool.quoteAssetFeed,
            pool.quoteAssetFeedHeartbeat,
            pool.denomToUsdFeeds,
            pool.denomToUsdHeartbeats,
            SCALING_EXPONENT,
            0
        );

        uint256 price = oracle.price();
        uint256 priceV2 = oracleV2.price();

        assertEq(price, priceV2, string.concat("price mismatch for ", pool.name));
        assertEq(
            uint256(oracle.decimals()), uint256(oracleV2.decimals()), string.concat("decimals mismatch for ", pool.name)
        );
    }

    function _regressionPools() internal pure returns (PoolConfig[] memory) {
        PoolConfig[] memory basePools = new PoolConfig[](13);
        uint256 idx;

        {
            (address[] memory feeds, uint256[] memory heartbeats) = _singleHop(FRXUSD_USD_FEED, HEARTBEAT_1D);
            basePools[idx++] = PoolConfig({
                name: "frxUSD/crvUSD",
                curvePool: 0x13e12BB0E6A2f1A3d6901a59a9d585e89A6243e1,
                loanAsset: USDC,
                quoteAssetFeed: USDC_USD_FEED,
                quoteAssetFeedHeartbeat: HEARTBEAT_1D,
                denomToUsdFeeds: feeds,
                denomToUsdHeartbeats: heartbeats
            });
        }

        {
            (address[] memory feeds, uint256[] memory heartbeats) = _singleHop(CRV_USD_FEED, HEARTBEAT_1D);
            basePools[idx++] = PoolConfig({
                name: "CRV/sdCRV",
                curvePool: 0xCA0253A98D16e9C1e3614caFDA19318EE69772D0,
                loanAsset: USDC,
                quoteAssetFeed: USDC_USD_FEED,
                quoteAssetFeedHeartbeat: HEARTBEAT_1D,
                denomToUsdFeeds: feeds,
                denomToUsdHeartbeats: heartbeats
            });
        }

        {
            (address[] memory feeds, uint256[] memory heartbeats) = _singleHop(ETH_USD_FEED, HEARTBEAT_1H);
            basePools[idx++] = PoolConfig({
                name: "ETH/stETH",
                curvePool: 0x21E27a5E5513D6e65C4f830167390997aA84843a,
                loanAsset: USDC,
                quoteAssetFeed: USDC_USD_FEED,
                quoteAssetFeedHeartbeat: HEARTBEAT_1D,
                denomToUsdFeeds: feeds,
                denomToUsdHeartbeats: heartbeats
            });
        }

        {
            (address[] memory feeds, uint256[] memory heartbeats) = _singleHop(USDT_USD_FEED, HEARTBEAT_1D);
            basePools[idx++] = PoolConfig({
                name: "USDT/crvUSD",
                curvePool: 0x390f3595bCa2Df7d23783dFd126427CCeb997BF4,
                loanAsset: USDC,
                quoteAssetFeed: USDC_USD_FEED,
                quoteAssetFeedHeartbeat: HEARTBEAT_1D,
                denomToUsdFeeds: feeds,
                denomToUsdHeartbeats: heartbeats
            });
        }

        {
            (address[] memory feeds, uint256[] memory heartbeats) = _singleHop(PYUSD_USD_FEED, HEARTBEAT_1D);
            basePools[idx++] = PoolConfig({
                name: "pyUSD/crvUSD",
                curvePool: 0x625E92624Bc2D88619ACCc1788365A69767f6200,
                loanAsset: USDC,
                quoteAssetFeed: USDC_USD_FEED,
                quoteAssetFeedHeartbeat: HEARTBEAT_1D,
                denomToUsdFeeds: feeds,
                denomToUsdHeartbeats: heartbeats
            });
        }

        {
            (address[] memory feeds, uint256[] memory heartbeats) = _singleHop(TBTC_USD_FEED, HEARTBEAT_1D);
            basePools[idx++] = PoolConfig({
                name: "tBTC/cbBTC",
                curvePool: 0xAE6Ee608b297305AbF3EB609B81FEBbb8F6A0bb3,
                loanAsset: USDC,
                quoteAssetFeed: USDC_USD_FEED,
                quoteAssetFeedHeartbeat: HEARTBEAT_1D,
                denomToUsdFeeds: feeds,
                denomToUsdHeartbeats: heartbeats
            });
        }

        {
            (address[] memory feeds, uint256[] memory heartbeats) = _singleHop(ETH_USD_FEED, HEARTBEAT_1H);
            basePools[idx++] = PoolConfig({
                name: "wETH/frxETH",
                curvePool: 0x9c3B46C0Ceb5B9e304FCd6D88Fc50f7DD24B31Bc,
                loanAsset: USDC,
                quoteAssetFeed: USDC_USD_FEED,
                quoteAssetFeedHeartbeat: HEARTBEAT_1D,
                denomToUsdFeeds: feeds,
                denomToUsdHeartbeats: heartbeats
            });
        }

        {
            (address[] memory feeds, uint256[] memory heartbeats) = _singleHop(MUSDUSD_FEED, HEARTBEAT_1D);
            basePools[idx++] = PoolConfig({
                name: "MUSD/USDC/USDT",
                curvePool: 0xB5571E76693ba60110B5811DD650FFefce1C955f,
                loanAsset: USDC,
                quoteAssetFeed: USDC_USD_FEED,
                quoteAssetFeedHeartbeat: HEARTBEAT_1D,
                denomToUsdFeeds: feeds,
                denomToUsdHeartbeats: heartbeats
            });
        }

        {
            (address[] memory feeds, uint256[] memory heartbeats) = _singleHop(MUSDUSD_FEED, HEARTBEAT_1D);
            basePools[idx++] = PoolConfig({
                name: "MUSD/USDe",
                curvePool: 0x765Cbd88947fcBc5df1F763d02E384B0a2DD285E,
                loanAsset: USDC,
                quoteAssetFeed: USDC_USD_FEED,
                quoteAssetFeedHeartbeat: HEARTBEAT_1D,
                denomToUsdFeeds: feeds,
                denomToUsdHeartbeats: heartbeats
            });
        }

        {
            (address[] memory feeds, uint256[] memory heartbeats) = _singleHop(CBTC_USD_FEED, HEARTBEAT_1D);
            basePools[idx++] = PoolConfig({
                name: "cbBTC/wBTC",
                curvePool: 0x839d6bDeDFF886404A6d7a788ef241e4e28F4802,
                loanAsset: USDC,
                quoteAssetFeed: USDC_USD_FEED,
                quoteAssetFeedHeartbeat: HEARTBEAT_1D,
                denomToUsdFeeds: feeds,
                denomToUsdHeartbeats: heartbeats
            });
        }

        //////////////////////////////////////////
        // Pools when coins0 is the quote asset
        //////////////////////////////////////////

        basePools[idx++] = PoolConfig({
            name: "USDC/USDT",
            curvePool: 0x4f493B7dE8aAC7d55F71853688b1F7C8F0243C85,
            loanAsset: USDC,
            quoteAssetFeed: address(0),
            quoteAssetFeedHeartbeat: 0,
            denomToUsdFeeds: new address[](0),
            denomToUsdHeartbeats: new uint256[](0)
        });

        basePools[idx++] = PoolConfig({
            name: "USDC/USDf",
            curvePool: 0x72310DAAed61321b02B08A547150c07522c6a976,
            loanAsset: USDC,
            quoteAssetFeed: address(0),
            quoteAssetFeedHeartbeat: 0,
            denomToUsdFeeds: new address[](0),
            denomToUsdHeartbeats: new uint256[](0)
        });

        basePools[idx++] = PoolConfig({
            name: "USDC/crvUSD",
            curvePool: 0x4DEcE678ceceb27446b35C672dC7d61F30bAD69E,
            loanAsset: USDC,
            quoteAssetFeed: address(0),
            quoteAssetFeedHeartbeat: 0,
            denomToUsdFeeds: new address[](0),
            denomToUsdHeartbeats: new uint256[](0)
        });

        return basePools;
    }

    function _singleHop(address feed, uint256 heartbeat)
        internal
        pure
        returns (address[] memory feeds, uint256[] memory heartbeats)
    {
        feeds = new address[](1);
        heartbeats = new uint256[](1);
        feeds[0] = feed;
        heartbeats[0] = heartbeat;
    }
}

contract OraclesDenominationTest is Test {
    uint256 internal constant SCALING_EXPONENT = 36;

    function setUp() public {
        vm.createSelectFork("mainnet", 23_733_845); // Wed, 5 Nov 2025 14:59:23 +0000
    }

    function test_fork_frxUSDcrvUSD() external {
        address curvePool = 0x13e12BB0E6A2f1A3d6901a59a9d585e89A6243e1; // frxUSD/crvUSD (frxUSD coins0)
        address loanAsset = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // USDC
        address loanAssetFeed = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6; // USDC/USD Chainlink feed
        uint256 loanAssetFeedHeartbeat = 23 hours;

        address[] memory token0ToUsdFeeds = new address[](1);
        token0ToUsdFeeds[0] = 0x9B4a96210bc8D9D55b1908B465D8B0de68B7fF83; // frxUSD/USD Chainlink feed
        uint256[] memory token0ToUsdHeartbeats = new uint256[](1);
        token0ToUsdHeartbeats[0] = 1 days;

        CurveStableswapOracle oracle = new CurveStableswapOracle(
            curvePool,
            loanAsset,
            loanAssetFeed,
            loanAssetFeedHeartbeat,
            token0ToUsdFeeds,
            token0ToUsdHeartbeats,
            SCALING_EXPONENT
        );

        address[] memory token0ToUsdFeedsN = new address[](1);
        token0ToUsdFeedsN[0] = 0xEEf0C605546958c1f899b6fB336C20671f9cD49F; // crvUSD/USD Chainlink feed
        uint256[] memory token0ToUsdHeartbeatsN = new uint256[](1);
        token0ToUsdHeartbeatsN[0] = 1 days;

        CurveStableswapOracleV2 oracleV2 = new CurveStableswapOracleV2(
            curvePool,
            loanAsset,
            loanAssetFeed,
            loanAssetFeedHeartbeat,
            token0ToUsdFeedsN,
            token0ToUsdHeartbeatsN,
            SCALING_EXPONENT,
            1
        );

        uint256 price = oracle.price();
        uint256 priceV2 = oracleV2.price();

        emit log_named_uint("price", price);
        emit log_named_uint("price decimals", oracle.decimals());
        emit log_named_uint("priceV2", priceV2);
        emit log_named_uint("priceV2 decimals", oracleV2.decimals());
        if (priceV2 > price) {
            uint256 diffPctTimes1e2 = ((priceV2 - price) * 100_000) / price; // percent with 2 decimals
            emit log_named_uint("priceV2 higher (%)", diffPctTimes1e2);
        } else {
            uint256 diffPctTimes1e2 = ((price - priceV2) * 100_000) / price; // percent with 2 decimals
            emit log_named_uint("priceV2 lower (%) -", diffPctTimes1e2);
        }

        /*
        Logs:
            price: 1002292374435208204612008
            price decimals: 24
            priceV2: 1001153599451574543830795
            priceV2 decimals: 24
            priceV2 lower (%) -: 113
        */
    }

    function test_fork_USDCUSDT() external {
        address curvePool = 0x4f493B7dE8aAC7d55F71853688b1F7C8F0243C85; // USDC/USDT (USDC coins0)
        address loanAsset = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // USDC

        CurveStableswapOracle oracle = new CurveStableswapOracle(
            curvePool, loanAsset, address(0), 0, new address[](0), new uint256[](0), SCALING_EXPONENT
        );

        address[] memory token0ToUsdFeeds = new address[](1);
        token0ToUsdFeeds[0] = 0x3E7d1eAB13ad0104d2750B8863b489D65364e32D; // USDT/USD Chainlink feed
        uint256[] memory token0ToUsdHeartbeats = new uint256[](1);
        token0ToUsdHeartbeats[0] = 1 days;

        address quoteAssetFeed = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6; // USDC/USD Chainlink feed
        uint256 quoteAssetFeedHeartbeat = 23 hours;

        CurveStableswapOracleV2 oracleV2 = new CurveStableswapOracleV2(
            curvePool,
            loanAsset,
            quoteAssetFeed,
            quoteAssetFeedHeartbeat,
            token0ToUsdFeeds,
            token0ToUsdHeartbeats,
            SCALING_EXPONENT,
            1
        );

        uint256 price = oracle.price();
        uint256 priceV2 = oracleV2.price();

        emit log_named_uint("price", price);
        emit log_named_uint("price decimals", oracle.decimals());
        emit log_named_uint("priceV2", priceV2);
        emit log_named_uint("priceV2 decimals", oracleV2.decimals());
        if (priceV2 > price) {
            uint256 diffPctTimes1e2 = ((priceV2 - price) * 100_000) / price; // percent with 2 decimals
            emit log_named_uint("priceV2 higher (%)", diffPctTimes1e2);
        }

        /*
            Logs:
                price: 1011952385654734648000000
                price decimals: 24
                priceV2: 1012040599174265548189938
                priceV2 decimals: 24
        */
    }

    function test_fork_cbBTCwBTC() external {
        address curvePool = 0x839d6bDeDFF886404A6d7a788ef241e4e28F4802; // cbBTC/wBTC (cbBTC coins0)
        address loanAsset = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // USDC

        address quoteAssetFeed = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6; // USDC/USD Chainlink feed
        uint256 quoteAssetFeedHeartbeat = 23 hours;

        address[] memory token0ToUsdFeeds = new address[](1);
        token0ToUsdFeeds[0] = 0x2665701293fCbEB223D11A08D826563EDcCE423A; // cbBTC/USD Chainlink feed
        uint256[] memory token0ToUsdHeartbeats = new uint256[](1);
        token0ToUsdHeartbeats[0] = 1 days;

        CurveStableswapOracle oracle = new CurveStableswapOracle(
            curvePool,
            loanAsset,
            quoteAssetFeed,
            quoteAssetFeedHeartbeat,
            token0ToUsdFeeds,
            token0ToUsdHeartbeats,
            SCALING_EXPONENT
        );

        address[] memory token0ToUsdFeedsN = new address[](2);
        token0ToUsdFeedsN[0] = 0xfdFD9C85aD200c506Cf9e21F1FD8dd01932FBB23; // wBTC/BTC Chainlink feed
        token0ToUsdFeedsN[1] = 0xF4030086522a5bEEa4988F8cA5B36dbC97BeE88c; // BTC/USD Chainlink feed
        uint256[] memory token0ToUsdHeartbeatsN = new uint256[](2);
        token0ToUsdHeartbeatsN[0] = 1 days;
        token0ToUsdHeartbeatsN[1] = 1 hours;

        CurveStableswapOracleV2 oracleV2 = new CurveStableswapOracleV2(
            curvePool,
            loanAsset,
            quoteAssetFeed,
            quoteAssetFeedHeartbeat,
            token0ToUsdFeedsN,
            token0ToUsdHeartbeatsN,
            SCALING_EXPONENT,
            1
        );

        uint256 price = oracle.price();
        uint256 priceV2 = oracleV2.price();

        emit log_named_uint("price", price);
        emit log_named_uint("price decimals", oracle.decimals());
        emit log_named_uint("priceV2", priceV2);
        emit log_named_uint("priceV2 decimals", oracleV2.decimals());
        if (priceV2 > price) {
            uint256 diffPctTimes1e2 = ((priceV2 - price) * 100_000) / price; // percent with 2 decimals
            emit log_named_uint("priceV2 higher (%)", diffPctTimes1e2);
        }
        /*
            Logs:
                price: 102396048154420489462357729753
                price decimals: 24
                priceV2: 103488722356369803474508839432
                priceV2 decimals: 24
        */
    }

    function test_fork_reUSDscrvUSD() external {
        address curvePool = 0xc522A6606BBA746d7960404F22a3DB936B6F4F50; // reUSD/scrvUSD (reUSD coins0)
        address loanAsset = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // USDC
        address quoteAssetFeed = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6; // USDC/USD Chainlink feed
        uint256 quoteAssetFeedHeartbeat = 23 hours;

        address[] memory token0ToUsdFeedsN = new address[](1);
        token0ToUsdFeedsN[0] = 0xEEf0C605546958c1f899b6fB336C20671f9cD49F; // crvUSD/USD Chainlink feed
        uint256[] memory token0ToUsdHeartbeatsN = new uint256[](1);
        token0ToUsdHeartbeatsN[0] = 1 days;

        CurveStableswapOracleV2 oracleV2 = new CurveStableswapOracleV2(
            curvePool,
            loanAsset,
            quoteAssetFeed,
            quoteAssetFeedHeartbeat,
            token0ToUsdFeedsN,
            token0ToUsdHeartbeatsN,
            SCALING_EXPONENT,
            1
        );

        uint256 priceV2 = oracleV2.price();
        emit log_named_uint("priceV2", priceV2);
        emit log_named_uint("priceV2 decimals", oracleV2.decimals());

        /*
        Logs:
            priceV2: 999612766804588347390973
            priceV2 decimals: 24
        */
    }
}
