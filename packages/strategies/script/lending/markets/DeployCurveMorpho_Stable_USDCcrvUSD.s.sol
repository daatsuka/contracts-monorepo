// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/integrations/curve/lending/CurveLendingMarketFactory.sol";
import {CurveMorphoMarketDeployer} from "script/lending/CurveMorphoMarketDeployer.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

contract DeployCurveMorpho_Stable_USDCcrvUSDScript is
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

        // Prefixed-variables
        inputs.rewardVault = address(0); // TODO: TO BE SET
        inputs.curvePool = 0x4DEcE678ceceb27446b35C672dC7d61F30bAD69E; // USDC/crvUSD
        inputs.irm = Common.MORPHO_ADAPTIVE_CURVE_IRM;
        inputs.loanAsset = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // USDC

        require(inputs.rewardVault != address(0), "RewardVault not set");

        return _run(inputs);
    }
}
