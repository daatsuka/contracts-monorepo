// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {IVlSDT} from "src/interfaces/IVlSDT.sol";

contract SetPenaltyReceiver is Script {
    function run() public {
        IVlSDT vlsdt = IVlSDT(vm.envAddress("VLSDT"));
        address penaltyReceiver = vm.envAddress("PENALTY_RECEIVER");

        vm.startBroadcast();
        (address currentReceiver,,,) = vlsdt.penaltyConfig();
        require(currentReceiver != penaltyReceiver, "Penalty receiver already set");

        vlsdt.setPenaltyReceiver(penaltyReceiver);
        vm.stopBroadcast();

        (address newReceiver,,,) = vlsdt.penaltyConfig();
        require(newReceiver == penaltyReceiver, "Penalty receiver not set");
    }
}
