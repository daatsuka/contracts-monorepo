// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {Script} from "forge-std/src/Script.sol";
import {FeeDistributor} from "src/vlSDT/FeeDistributor.sol";

contract DeployFeeDistributor is Script {
    function run() public returns (FeeDistributor feeDistributor, uint256 startTime) {
        address vlSDT = vm.envAddress("VLSDT");
        address rewardToken = vm.envAddress("REWARD_TOKEN");
        address emergencyAddress = vm.envAddress("EMERGENCY_ADDRESS");
        address owner = vm.envOr("OWNER", DAO.GOVERNANCE);

        vm.startBroadcast();
        feeDistributor = new FeeDistributor(vlSDT, rewardToken, owner, emergencyAddress);
        vm.stopBroadcast();

        startTime = feeDistributor.START_TIME();
    }
}
