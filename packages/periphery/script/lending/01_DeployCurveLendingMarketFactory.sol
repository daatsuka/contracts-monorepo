// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveLendingMarketFactory} from "src/lending/factories/CurveLendingMarketFactory.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";

contract DeployCurveLendingMarketFactoryScript is Script {
    function run() external returns (CurveLendingMarketFactory curveLendingMarketFactory) {
        vm.startBroadcast();

        address protocolController = CurveStrategy.PROTOCOL_CONTROLLER;
        require(protocolController.code.length != 0, "ProtocolController not deployed");

        curveLendingMarketFactory = new CurveLendingMarketFactory(protocolController);

        vm.stopBroadcast();
    }
}
