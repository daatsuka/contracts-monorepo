// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/lending/factories/CurveLendingMarketFactory.sol";
import {CurveMorphoMarketDeployer} from "script/lending/CurveMorphoMarketDeployer.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

contract DeployCurveMorpho_Stable_pyUSDcrvUSDScript is CurveMorphoMarketDeployer {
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
        inputs.rewardVault = 0x0F67C05A034fEC0183ad74d3be42c8Ba27F6c4c4;
        inputs.curvePool = 0x625E92624Bc2D88619ACCc1788365A69767f6200; // pyUSD/crvUSD
        inputs.irm = Common.MORPHO_ADAPTIVE_CURVE_IRM;
        inputs.token0ToUsdFeeds = new address[](1);
        inputs.token0ToUsdFeeds[0] = 0x8f1dF6D7F2db73eECE86a18b4381F4707b918FB1; // pyUSD/USD
        inputs.token0ToUsdHeartbeats = new uint256[](1);
        inputs.token0ToUsdHeartbeats[0] = 1 days;
        inputs.quoteAsset = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // USDC
        inputs.quoteAssetFeed = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6; // USDC/USD
        inputs.quoteAssetFeedHeartbeat = 1 days;

        return _run(inputs);
    }
}
