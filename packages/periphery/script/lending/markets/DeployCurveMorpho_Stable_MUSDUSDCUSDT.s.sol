// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/lending/factories/CurveLendingMarketFactory.sol";
import {CurveMorphoMarketDeployer} from "script/lending/markets/CurveMorphoMarketDeployer.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

contract DeployCurveMorpho_Stable_MUSDUSDCUSDTScript is CurveMorphoMarketDeployer {
    function run() external override returns (address collateral, address oracle, bytes32 marketId) {
        Inputs memory inputs;

        // Base Inputs
        inputs.rewardVault = 0x912Ad922be2899c5160bF2cd1Ea62071F387F608;
        inputs.curvePool = 0xB5571E76693ba60110B5811DD650FFefce1C955f; // MUSD/USDC/USDT

        // Oracle Inputs
        inputs.oracle = OracleInputs({
            quoteAsset: Common.USDC,
            quoteAssetFeed: Common.CHAINLINK_USDC_USD_PRICE_FEED,
            quoteAssetFeedHeartbeat: 1 days,
            token0ToUsdFeeds: new address[](1),
            token0ToUsdHeartbeats: new uint256[](1),
            oracleType: CurveLendingMarketFactory.OracleType.STABLESWAP
        });
        inputs.oracle.token0ToUsdFeeds[0] = 0xc90E3460424fb8ea79775089E9053113FEE34Ed0; // MUSD/USD
        inputs.oracle.token0ToUsdHeartbeats[0] = 1 days;

        // Market Inputs
        inputs.market = MarketInputs({
            lltv: vm.envOr("LLTV", uint256(945000000000000000)), // 94.5%
            initialSupply: vm.envUint("INITIAL_SUPPLY"),
            irm: Common.MORPHO_ADAPTIVE_CURVE_IRM
        });

        (collateral, oracle, marketId) = _run(inputs);
    }
}
