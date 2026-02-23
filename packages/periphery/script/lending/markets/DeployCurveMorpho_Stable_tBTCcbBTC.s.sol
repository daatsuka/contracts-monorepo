// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {OracleType} from "src/lending/interfaces/IOracle.sol";
import {CurveMorphoMarketDeployer} from "script/lending/markets/CurveMorphoMarketDeployer.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {Lending} from "@address-book/src/SDEthereum.sol";

contract DeployCurveMorpho_Stable_tBTCcbBTCScript is CurveMorphoMarketDeployer {
    function run() external override returns (address collateral, address oracle, bytes32 marketId) {
        Inputs memory inputs;

        // Base Inputs
        inputs.rewardVault = 0xc480dA14A6a2b928c4c05D26Faa5f6674603Faa1;
        inputs.curvePool = 0xAE6Ee608b297305AbF3EB609B81FEBbb8F6A0bb3; // tBTC/cbBTC

        // Oracle Inputs
        inputs.oracle = OracleInputs({
            quoteAsset: External.USDC,
            quoteAssetFeed: External.CHAINLINK_USDC_USD_PRICE_FEED,
            quoteAssetFeedHeartbeat: 1 days,
            token0ToUsdFeeds: new address[](1),
            token0ToUsdHeartbeats: new uint256[](1),
            oracleType: OracleType.STABLESWAP
        });
        inputs.oracle.token0ToUsdFeeds[0] = 0x8350b7De6a6a2C1368E7D4Bd968190e13E354297; // tBTC/USD
        inputs.oracle.token0ToUsdHeartbeats[0] = 1 days;

        // Market Inputs
        inputs.market = MarketInputs({
            lltv: vm.envOr("LLTV", uint256(915000000000000000)), // 91.5%
            initialSupply: vm.envOr("INITIAL_SUPPLY", uint256(1e6)), // 1 USDC
            irm: Lending.MORPHO_ADAPTIVE_CURVE_IRM
        });

        (collateral, oracle, marketId) = _run(inputs);
    }
}
