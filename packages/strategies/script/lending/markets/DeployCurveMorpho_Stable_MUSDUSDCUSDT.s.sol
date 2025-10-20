// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/integrations/curve/lending/CurveLendingMarketFactory.sol";
import {CurveMorphoMarketDeployer} from "script/lending/CurveMorphoMarketDeployer.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

contract DeployCurveMorpho_Stable_MUSDUSDCUSDTScript is
    CurveMorphoMarketDeployer
{
    function run() external override returns (bytes memory) {
        Inputs memory inputs;

        // Constants
        inputs.oracleType = CurveLendingMarketFactory.OracleType.STABLESWAP;

        // Environment variables
        inputs.factory = vm.envAddress("CURVE_LENDING_MARKET_FACTORY");
        inputs.lendingFactory = vm.envAddress("LENDING_FACTORY");
        inputs.initialSupply = vm.envUint("INITIAL_SUPPLY");
        inputs.lltv = vm.envOr("LLTV", uint256(915000000000000000)); // 91.5%

        // You need to deploy the Pyth Chainlink Adapter for MUSD/USD first before running this script
        address MUSDUSD_PYTH_CHAINLINK_ADAPTER = vm.envAddress(
            "MUSDUSD_PYTH_CHAINLINK_ADAPTER"
        );

        // Prefixed-variables
        inputs.rewardVault = 0x912Ad922be2899c5160bF2cd1Ea62071F387F608;
        inputs.curvePool = 0xB5571E76693ba60110B5811DD650FFefce1C955f; // USDT/crvUSD
        inputs.irm = Common.MORPHO_ADAPTIVE_CURVE_IRM;
        inputs.priceFeeds = new address[](1);
        inputs.priceFeeds[0] = MUSDUSD_PYTH_CHAINLINK_ADAPTER; // MUSD/USD
        inputs.priceFeedsHeartbeats = new uint256[](1);
        inputs.priceFeedsHeartbeats[0] = 1 days;
        inputs.loanAsset = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // USDC
        inputs.loanAssetFeed = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6; // USDC/USD
        inputs.loanAssetFeedHeartbeat = 1 days;

        return _run(inputs);
    }
}
