// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {console2} from "forge-std/src/console2.sol";
import {MorphoLeverageRouter} from "src/lending/MorphoLeverageRouter.sol";

contract DeployLeverageRouter is Script {
    address constant MORPHO = 0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb;

    function run() external {
        vm.startBroadcast();
        MorphoLeverageRouter router = new MorphoLeverageRouter(MORPHO);
        console2.log("MorphoLeverageRouter deployed at:", address(router));
        vm.stopBroadcast();
    }
}
