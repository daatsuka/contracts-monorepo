// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {OracleType} from "src/lending/interfaces/IOracle.sol";
import {CurveMorphoMarketDeployer} from "script/lending/markets/CurveMorphoMarketDeployer.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

contract DeployCurveMorpho_Stable_frxUSDavUSD_frxUSDScript is CurveMorphoMarketDeployer {
    function run() external override returns (address collateral, address oracle, bytes32 marketId) {
        Inputs memory inputs;

        // Base Inputs
        inputs.rewardVault = 0x814fe989C3b894413c245bf466B3e4208Ab86B2a;
        inputs.curvePool = 0xf76329c6dc10FdfbEe6CA520d0BF4d474E95E46E; // frxUSD/avUSD

        // Oracle Inputs
        inputs.oracle = OracleInputs({
            quoteAsset: Common.FRXUSD,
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
            irm: Common.MORPHO_ADAPTIVE_CURVE_IRM
        });

        (collateral, oracle, marketId) = _run(inputs);
    }
}
