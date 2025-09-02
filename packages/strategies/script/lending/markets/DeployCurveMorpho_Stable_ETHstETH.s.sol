// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/integrations/curve/lending/CurveLendingMarketFactory.sol";
import {CurveMorphoMarketDeployer} from "script/lending/CurveMorphoMarketDeployer.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

contract DeployCurveMorpho_Stable_ETHstETHScript is CurveMorphoMarketDeployer {
    function run() external override returns (bytes memory) {
        Inputs memory inputs;

        // Constants
        inputs.oracleType = CurveLendingMarketFactory.OracleType.STABLESWAP;

        // Environment variables
        inputs.factory = vm.envAddress("CURVE_LENDING_MARKET_FACTORY");
        inputs.lendingFactory = vm.envAddress("LENDING_FACTORY");
        inputs.initialSupply = vm.envUint("INITIAL_SUPPLY");
        inputs.lltv = vm.envOr("LLTV", uint256(915000000000000000)); // 91.5%

        // Prefixed-variables
        inputs.rewardVault = 0x075e0F745c3518d26B5Ae93e2483Ecc80396db8f;
        inputs.curvePool = 0x21E27a5E5513D6e65C4f830167390997aA84843a; // ETH/stETH
        inputs.irm = Common.MORPHO_ADAPTIVE_CURVE_IRM;
        inputs.priceFeeds = new address[](1);
        inputs.priceFeeds[0] = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419; // ETH/USD
        inputs.priceFeedsHeartbeats = new uint256[](1);
        inputs.priceFeedsHeartbeats[0] = 1 hours;
        inputs.loanAsset = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // USDC
        inputs.loanAssetFeed = 0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6; // USDC/USD
        inputs.loanAssetFeedHeartbeat = 1 days;

        return _run(inputs);
    }
}
