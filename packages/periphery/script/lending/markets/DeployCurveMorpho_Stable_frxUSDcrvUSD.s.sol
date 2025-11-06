// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/lending/factories/CurveLendingMarketFactory.sol";
import {CurveMorphoMarketDeployer} from "script/lending/CurveMorphoMarketDeployer.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

contract DeployCurveMorpho_Stable_frxUSDcrvUSDScript is CurveMorphoMarketDeployer {
    function run() external override returns (bytes memory) {
        Inputs memory inputs;

        // Constants
        inputs.oracleType = CurveLendingMarketFactory.OracleType.STABLESWAP;

        // Environment variables
        inputs.factory = vm.envAddress("CURVE_LENDING_MARKET_FACTORY");
        inputs.lendingFactory = vm.envAddress("LENDING_FACTORY");
        inputs.initialSupply = vm.envUint("INITIAL_SUPPLY");
        inputs.lltv = vm.envOr("LLTV", uint256(945000000000000000)); // 94.5%

        // Prefixed-variables
        inputs.rewardVault = 0xCA137e3853Eab95541290B372223e7F2ee4c0cFa;
        inputs.curvePool = 0x13e12BB0E6A2f1A3d6901a59a9d585e89A6243e1; // frxUSD/crvUSD
        inputs.irm = Common.MORPHO_ADAPTIVE_CURVE_IRM;
        inputs.token0ToUsdFeeds = new address[](1);
        inputs.token0ToUsdFeeds[0] = 0x9B4a96210bc8D9D55b1908B465D8B0de68B7fF83; // frxUSD/USD
        inputs.token0ToUsdHeartbeats = new uint256[](1);
        inputs.token0ToUsdHeartbeats[0] = 1 days;
        inputs.quoteAsset = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // USDC
        inputs.quoteAssetFeed = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6; // USDC/USD
        inputs.quoteAssetFeedHeartbeat = 1 days;

        return _run(inputs);
    }
}
