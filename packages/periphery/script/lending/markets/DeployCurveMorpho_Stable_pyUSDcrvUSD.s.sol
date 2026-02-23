// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {OracleType} from "src/lending/interfaces/IOracle.sol";
import {CurveMorphoMarketDeployer} from "script/lending/markets/CurveMorphoMarketDeployer.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {Lending} from "@address-book/src/SDEthereum.sol";

contract DeployCurveMorpho_Stable_pyUSDcrvUSDScript is CurveMorphoMarketDeployer {
    function run() external override returns (address collateral, address oracle, bytes32 marketId) {
        Inputs memory inputs;

        // Base Inputs
        inputs.rewardVault = 0x0F67C05A034fEC0183ad74d3be42c8Ba27F6c4c4;
        inputs.curvePool = 0x625E92624Bc2D88619ACCc1788365A69767f6200; // pyUSD/crvUSD

        // Oracle Inputs
        inputs.oracle = OracleInputs({
            quoteAsset: External.USDC,
            quoteAssetFeed: External.CHAINLINK_USDC_USD_PRICE_FEED,
            quoteAssetFeedHeartbeat: 1 days,
            token0ToUsdFeeds: new address[](1),
            token0ToUsdHeartbeats: new uint256[](1),
            oracleType: OracleType.STABLESWAP
        });
        inputs.oracle.token0ToUsdFeeds[0] = 0x8f1dF6D7F2db73eECE86a18b4381F4707b918FB1; // pyUSD/USD
        inputs.oracle.token0ToUsdHeartbeats[0] = 1 days;

        // Market Inputs
        inputs.market = MarketInputs({
            lltv: vm.envOr("LLTV", uint256(945000000000000000)), // 94.5%
            initialSupply: vm.envOr("INITIAL_SUPPLY", uint256(1e6)), // 1 USDC
            irm: Lending.MORPHO_ADAPTIVE_CURVE_IRM
        });

        (collateral, oracle, marketId) = _run(inputs);
    }
}
