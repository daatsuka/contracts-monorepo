// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/integrations/curve/lending/CurveLendingMarketFactory.sol";
import {CurveMorphoMarketDeployer} from "script/lending/CurveMorphoMarketDeployer.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

contract DeployCurveMorpho_Crypto_USDTwBTCwETHScript is
    CurveMorphoMarketDeployer
{
    function run() external override returns (bytes memory) {
        Inputs memory inputs;

        // Constants
        inputs.oracleType = CurveLendingMarketFactory.OracleType.CRYPTOSWAP;

        // Environment variables
        inputs.factory = vm.envAddress("CURVE_LENDING_MARKET_FACTORY");
        inputs.lendingFactory = vm.envAddress("LENDING_FACTORY");
        inputs.initialSupply = vm.envUint("INITIAL_SUPPLY");
        inputs.lltv = vm.envOr("LLTV", uint256(915000000000000000)); // 91.5%

        // Prefixed-variables
        inputs.rewardVault = address(0); // TODO: TO BE SET
        inputs.curvePool = 0xf5f5B97624542D72A9E06f04804Bf81baA15e2B4; // USDT/wBTC/ETH
        inputs.irm = Common.MORPHO_ADAPTIVE_CURVE_IRM;
        inputs.priceFeeds = new address[](1);
        inputs.priceFeeds[0] = 0x3E7d1eAB13ad0104d2750B8863b489D65364e32D; // USDT/USD
        inputs.priceFeedsHeartbeats = new uint256[](1);
        inputs.priceFeedsHeartbeats[0] = 1 days;
        inputs.loanAsset = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // USDC
        inputs.loanAssetFeed = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6; // USDC/USD
        inputs.loanAssetFeedHeartbeat = 1 days;

        require(inputs.rewardVault != address(0), "RewardVault not set");

        return _run(inputs);
    }
}
