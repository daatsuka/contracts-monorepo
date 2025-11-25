// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/lending/factories/CurveLendingMarketFactory.sol";
import {CurveMorphoMarketDeployer} from "script/lending/markets/CurveMorphoMarketDeployer.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

contract DeployCurveMorpho_Crypto_USDCwBTCETHScript is CurveMorphoMarketDeployer {
    function run() external override returns (address collateral, address oracle, bytes32 marketId) {
        Inputs memory inputs;

        // Base Inputs
        inputs.rewardVault = 0x78cf7De6355FbAd24e60D5d3Af98c98e93F019E6;
        inputs.curvePool = 0x7F86Bf177Dd4F3494b841a37e810A34dD56c829B; // USDC/wBTC/ETH

        // Oracle Inputs
        inputs.oracle = OracleInputs({
            quoteAsset: Common.USDC,
            quoteAssetFeed: address(0), // no need
            quoteAssetFeedHeartbeat: 0, // no need
            token0ToUsdFeeds: new address[](0), // no need
            token0ToUsdHeartbeats: new uint256[](0), // no need
            oracleType: CurveLendingMarketFactory.OracleType.CRYPTOSWAP
        });

        // Market Inputs
        inputs.market = MarketInputs({
            lltv: vm.envOr("LLTV", uint256(945000000000000000)), // 94.5%
            initialSupply: vm.envUint("INITIAL_SUPPLY"),
            irm: Common.MORPHO_ADAPTIVE_CURVE_IRM
        });

        (collateral, oracle, marketId) = _run(inputs);
    }
}
