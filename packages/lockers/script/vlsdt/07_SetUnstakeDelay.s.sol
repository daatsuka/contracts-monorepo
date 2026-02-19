// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {IVlSDT} from "src/interfaces/IVlSDT.sol";

contract SetUnstakeDelay is Script {
    function run() public {
        IVlSDT vlsdt = IVlSDT(vm.envAddress("VLSDT"));
        uint256 unstakeDelay = vm.envUint("UNSTAKE_DELAY");

        vm.startBroadcast();
        require(vlsdt.unstakeDelay() != unstakeDelay, "Unstake delay already set");

        vlsdt.setUnstakeDelay(unstakeDelay);
        vm.stopBroadcast();

        require(vlsdt.unstakeDelay() == unstakeDelay, "Unstake delay not set");
    }
}
