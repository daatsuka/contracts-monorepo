// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {console2} from "forge-std/src/console2.sol";
import {StrategyWrapperLeverageRouter} from "src/lending/StrategyWrapperLeverageRouter.sol";

contract DeployLeverageRouter is Script {
    address constant MORPHO = 0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb;
    address constant ENSO = 0xF75584eF6673aD213a685a1B58Cc0330B8eA22Cf;

    function run() external {
        vm.startBroadcast();
        StrategyWrapperLeverageRouter router = new StrategyWrapperLeverageRouter(MORPHO, ENSO);
        console2.log("StrategyWrapperLeverageRouter deployed at:", address(router));
        vm.stopBroadcast();
    }
}
