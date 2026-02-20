// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {IVlSDT} from "src/interfaces/IVlSDT.sol";

contract ScheduleMaxPenaltyUpdate is Script {
    function run() public {
        IVlSDT vlsdt = IVlSDT(vm.envAddress("VLSDT"));
        uint256 newMaxPenaltyBps = vm.envUint("NEW_MAX_PENALTY_BPS");

        vm.startBroadcast();
        vlsdt.scheduleMaxPenaltyUpdate(newMaxPenaltyBps);
        vm.stopBroadcast();

        (,, uint24 pendingMaxPenaltyBps, uint48 effectiveTimestamp) = vlsdt.penaltyConfig();
        require(uint256(pendingMaxPenaltyBps) == newMaxPenaltyBps, "Pending penalty not scheduled");
        require(effectiveTimestamp > 0, "Effective timestamp not set");
    }
}
