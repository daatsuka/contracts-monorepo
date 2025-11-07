// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {MonolithicCurveMorphoMarketFactory} from "src/lending/factories/MonolithicCurveMorphoMarketFactory.sol";
import {DAO} from "@address-book/src/DaoEthereum.sol";

contract DeployMonolithicLendingFactoryScript is Script {
    /// @dev: After running this script, you must have to set the MonolithicCurveMorphoMarketFactory
    ///       contract as the admin of the Curve Lending Market Factory provided.
    function run() external returns (MonolithicCurveMorphoMarketFactory factory) {
        address curveLendingMarketFactory = vm.envAddress("CURVE_LENDING_MARKET_FACTORY");
        address morphoMarketFactory = vm.envAddress("MORPHO_MARKET_FACTORY");
        require(curveLendingMarketFactory.code.length != 0, "CurveLendingMarketFactory not deployed");
        require(morphoMarketFactory.code.length != 0, "MorphoMarketFactory not deployed");

        vm.startBroadcast();
        factory = new MonolithicCurveMorphoMarketFactory(curveLendingMarketFactory, morphoMarketFactory, DAO.GOVERNANCE);
        vm.stopBroadcast();
    }
}
