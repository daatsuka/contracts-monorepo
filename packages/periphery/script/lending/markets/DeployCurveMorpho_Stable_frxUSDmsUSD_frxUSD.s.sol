// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {OracleType} from "src/lending/interfaces/IOracle.sol";
import {CurveMorphoMarketDeployer} from "script/lending/markets/CurveMorphoMarketDeployer.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {Lending} from "@address-book/src/SDEthereum.sol";

contract DeployCurveMorpho_Stable_frxUSDmsUSDfrxUSDScript is CurveMorphoMarketDeployer {
    function run() external override returns (address collateral, address oracle, bytes32 marketId) {
        Inputs memory inputs;

        // Base Inputs
        inputs.rewardVault = 0x4fdb3cb3DBD6D24B64276645c1ADCb85cbB39dC6;
        inputs.curvePool = 0x9A9e2e70919c75D80aAaA1D483c46CdBb8ac4d1b; // frxUSD/msUSD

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
