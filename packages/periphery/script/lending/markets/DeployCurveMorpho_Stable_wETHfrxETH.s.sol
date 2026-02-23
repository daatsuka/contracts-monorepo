// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {OracleType} from "src/lending/interfaces/IOracle.sol";
import {CurveMorphoMarketDeployer} from "script/lending/markets/CurveMorphoMarketDeployer.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {Lending} from "@address-book/src/SDEthereum.sol";

contract DeployCurveMorpho_Stable_wETHfrxETHScript is CurveMorphoMarketDeployer {
    function run() external override returns (address collateral, address oracle, bytes32 marketId) {
        Inputs memory inputs;

        // Base Inputs
        inputs.rewardVault = 0x17b2f67056074b50052C3caa23fBFD5382e51ead;
        inputs.curvePool = 0x9c3B46C0Ceb5B9e304FCd6D88Fc50f7DD24B31Bc; // wETH/frxETH

        // Oracle Inputs
        inputs.oracle = OracleInputs({
            quoteAsset: External.USDC,
            quoteAssetFeed: External.CHAINLINK_USDC_USD_PRICE_FEED,
            quoteAssetFeedHeartbeat: 1 days,
            token0ToUsdFeeds: new address[](1),
            token0ToUsdHeartbeats: new uint256[](1),
            oracleType: OracleType.STABLESWAP
        });
        inputs.oracle.token0ToUsdFeeds[0] = External.CHAINLINK_ETH_USD_PRICE_FEED;
        inputs.oracle.token0ToUsdHeartbeats[0] = 1 hours;

        // Market Inputs
        inputs.market = MarketInputs({
            lltv: vm.envOr("LLTV", uint256(945000000000000000)), // 94.5%
            initialSupply: vm.envOr("INITIAL_SUPPLY", uint256(1e6)), // 1 USDC
            irm: Lending.MORPHO_ADAPTIVE_CURVE_IRM
        });

        (collateral, oracle, marketId) = _run(inputs);
    }
}
