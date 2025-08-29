// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {console} from "forge-std/src/console.sol";
import {DAO} from "@address-book/src/DaoEthereum.sol";
import {CurveLendingMarketFactory} from "src/integrations/curve/lending/CurveLendingMarketFactory.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";

contract DeployCurveLendingMarketFactoryScript is Script {
    function run()
        external
        returns (CurveLendingMarketFactory curveLendingMarketFactory)
    {
        // optional override for the governance address
        address governance = vm.envOr("OVERRIDE_GOVERNANCE", DAO.GOVERNANCE);
        require(governance != address(0), "Invalid governance address");

        address protocolController = CurveStrategy.PROTOCOL_CONTROLLER;
        require(
            protocolController.code.length != 0,
            "ProtocolController not deployed"
        );

        vm.startBroadcast();

        curveLendingMarketFactory = new CurveLendingMarketFactory(
            protocolController
        );
        curveLendingMarketFactory.transferOwnership(governance);

        vm.stopBroadcast();

        console.log(
            "--> Don't forget to accept the governance with: %s",
            governance
        );
    }
}
