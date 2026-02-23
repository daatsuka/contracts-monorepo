// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/lending/factories/CurveLendingMarketFactory.sol";
import {MonolithicCurveMorphoMarketFactory} from "src/lending/factories/MonolithicCurveMorphoMarketFactory.sol";
import {MorphoMarketFactory} from "src/lending/factories/MorphoMarketFactory.sol";
import {Core, Lending} from "@address-book/src/SDEthereum.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";

contract DeployMonolithicLendingFactoryScript is Script {
    function run() external returns (MonolithicCurveMorphoMarketFactory factory) {
        address protocolController = CurveStrategy.PROTOCOL_CONTROLLER;
        require(protocolController.code.length != 0, "ProtocolController not deployed");

        address morphoBlue = Lending.MORPHO_BLUE;
        require(morphoBlue.code.length != 0, "MorphoBlue not deployed");

        vm.startBroadcast();

        // 1. Deploy the Curve Lending factory
        CurveLendingMarketFactory curveLendingMarketFactory = new CurveLendingMarketFactory(protocolController);
        // 2. Deploy the Morpho market factory
        MorphoMarketFactory morphoMarketFactory = new MorphoMarketFactory(morphoBlue);
        // 3. Deploy the Monolithic Curve Morpho market factory
        factory = new MonolithicCurveMorphoMarketFactory(
            address(curveLendingMarketFactory), address(morphoMarketFactory), Core.GOVERNANCE
        );
        // 4. Set the Monolithic Curve Morpho market factory as the admin of the Curve Lending Market Factory
        curveLendingMarketFactory.transferOwnership(address(factory));

        vm.stopBroadcast();
    }
}
