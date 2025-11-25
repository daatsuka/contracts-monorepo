// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/lending/factories/CurveLendingMarketFactory.sol";
import {CurveMorphoMarketDeployer} from "script/lending/markets/CurveMorphoMarketDeployer.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

contract DeployCurveMorpho_Stable_ETHstETHScript is CurveMorphoMarketDeployer {
    function run() external override returns (address collateral, address oracle, bytes32 marketId) {
        Inputs memory inputs;

        // Base Inputs
        inputs.rewardVault = 0x075e0F745c3518d26B5Ae93e2483Ecc80396db8f;
        inputs.curvePool = 0x21E27a5E5513D6e65C4f830167390997aA84843a; // ETH/stETH

        // Oracle Inputs
        inputs.oracle = OracleInputs({
            quoteAsset: Common.USDC,
            quoteAssetFeed: Common.CHAINLINK_USDC_USD_PRICE_FEED,
            quoteAssetFeedHeartbeat: 1 days,
            token0ToUsdFeeds: new address[](1),
            token0ToUsdHeartbeats: new uint256[](1),
            oracleType: CurveLendingMarketFactory.OracleType.STABLESWAP
        });
        inputs.oracle.token0ToUsdFeeds[0] = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419; // ETH/USD
        inputs.oracle.token0ToUsdHeartbeats[0] = 1 hours;

        // Market Inputs
        inputs.market = MarketInputs({
            lltv: vm.envOr("LLTV", uint256(945000000000000000)), // 94.5%
            initialSupply: vm.envUint("INITIAL_SUPPLY"),
            irm: Common.MORPHO_ADAPTIVE_CURVE_IRM
        });

        (collateral, oracle, marketId) = _run(inputs);
    }
}
