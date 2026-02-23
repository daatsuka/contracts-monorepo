// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {OracleType} from "src/lending/interfaces/IOracle.sol";
import {CurveMorphoMarketDeployer} from "script/lending/markets/CurveMorphoMarketDeployer.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {Lending} from "@address-book/src/SDEthereum.sol";

contract DeployCurveMorpho_Stable_frxUSDcrvUSD_frxUSDScript is CurveMorphoMarketDeployer {
    function run() external override returns (address collateral, address oracle, bytes32 marketId) {
        Inputs memory inputs;

        // Base Inputs
        inputs.rewardVault = 0xCA137e3853Eab95541290B372223e7F2ee4c0cFa;
        inputs.curvePool = 0x13e12BB0E6A2f1A3d6901a59a9d585e89A6243e1; // frxUSD/crvUSD

        // Oracle Inputs
        inputs.oracle = OracleInputs({
            quoteAsset: External.FRXUSD,
            quoteAssetFeed: address(0), // not needed
            quoteAssetFeedHeartbeat: 0, // not needed
            token0ToUsdFeeds: new address[](0), // not needed
            token0ToUsdHeartbeats: new uint256[](0), // not needed
            oracleType: OracleType.STABLESWAP
        });

        // Market Inputs
        inputs.market = MarketInputs({
            lltv: vm.envOr("LLTV", uint256(945000000000000000)), // 94.5%
            initialSupply: vm.envOr("INITIAL_SUPPLY", uint256(1e18)), // 1 frxUSD
            irm: Lending.MORPHO_ADAPTIVE_CURVE_IRM
        });

        (collateral, oracle, marketId) = _run(inputs);
    }
}
