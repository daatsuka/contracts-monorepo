// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {IVlSDT} from "src/interfaces/IVlSDT.sol";

contract ApplyMaxPenaltyUpdate is Script {
    function run() public {
        IVlSDT vlsdt = IVlSDT(vm.envAddress("VLSDT"));

        vm.startBroadcast();
        (,, uint24 pendingMaxPenaltyBps, uint48 effectiveTimestamp) = vlsdt.penaltyConfig();
        require(effectiveTimestamp > 0, "No pending update");
        require(block.timestamp >= uint256(effectiveTimestamp), "Update not effective yet");

        vlsdt.applyMaxPenaltyUpdate();
        vm.stopBroadcast();

        (, uint24 maxPenaltyBps, uint24 newPendingBps, uint48 newEffectiveTs) = vlsdt.penaltyConfig();
        require(uint256(maxPenaltyBps) == uint256(pendingMaxPenaltyBps), "Max penalty not applied");
        require(newPendingBps == 0, "Pending penalty not cleared");
        require(newEffectiveTs == 0, "Effective timestamp not cleared");
    }
}
