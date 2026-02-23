// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {OracleType} from "src/lending/interfaces/IOracle.sol";
import {CurveMorphoMarketDeployer} from "script/lending/markets/CurveMorphoMarketDeployer.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {Lending} from "@address-book/src/SDEthereum.sol";

contract DeployCurveMorpho_Stable_frxUSDoUSD_frxUSDScript is CurveMorphoMarketDeployer {
    function run() external override returns (address collateral, address oracle, bytes32 marketId) {
        Inputs memory inputs;

        // Base Inputs
        inputs.rewardVault = 0x715AAAc9b7c35b88299376147eE7B0c09A0F1B22;
        inputs.curvePool = 0x68d03Ed49800e92D7Aa8aB171424007e55Fd1F49; // frxUSD/oUSD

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
