// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {FeeDistributor} from "src/vlSDT/FeeDistributor.sol";

contract SetEmergencyAddress is Script {
    function run() public {
        address[] memory feeDistributors = vm.envAddress("FEE_DISTRIBUTORS", ",");
        address emergencyAddress = vm.envAddress("EMERGENCY_ADDRESS");

        vm.startBroadcast();
        for (uint256 i; i < feeDistributors.length; i++) {
            FeeDistributor feeDistributor = FeeDistributor(feeDistributors[i]);
            require(feeDistributor.emergencyAddress() != emergencyAddress, "Emergency address already set");

            feeDistributor.setEmergencyAddress(emergencyAddress);
        }
        vm.stopBroadcast();

        for (uint256 i; i < feeDistributors.length; i++) {
            FeeDistributor feeDistributor = FeeDistributor(feeDistributors[i]);
            require(feeDistributor.emergencyAddress() == emergencyAddress, "Emergency address not set");
        }
    }
}
