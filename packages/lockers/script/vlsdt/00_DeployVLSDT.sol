// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {Script} from "forge-std/src/Script.sol";
import {FeeDistributor} from "src/vlSDT/FeeDistributor.sol";
import {vlSDT} from "src/vlSDT/vlSDT.sol";

contract DeployVLSDT is Script {
    function run() public returns (vlSDT vlsdt, FeeDistributor feeDistributor, uint256 feeDistributorStartTime) {
        address boostRegistry = vm.envAddress("BOOST_REGISTRY");
        address emergencyAddress = vm.envAddress("EMERGENCY_ADDRESS");
        address governance = vm.envOr("OWNER", DAO.GOVERNANCE);

        vm.startBroadcast();

        // 1. Deploy vlSDT contract
        vlsdt = new vlSDT(msg.sender, boostRegistry);

        // 2. Deploy FeeDistributor contract
        feeDistributor = new FeeDistributor(address(vlsdt), DAO.SDT, governance, emergencyAddress);

        // 3. Set penalty receiver
        vlsdt.setPenaltyReceiver(address(feeDistributor));

        // 4. Transfer vlSDT ownership to DAO
        vlsdt.transferOwnership(governance);

        feeDistributorStartTime = feeDistributor.START_TIME();

        vm.stopBroadcast();

        require(vlsdt.owner() == governance, "vlSDT ownership not transferred to DAO");
        require(feeDistributor.owner() == governance, "FeeDistributor ownership not transferred to DAO");
        require(feeDistributor.emergencyAddress() == emergencyAddress, "FeeDistributor emergency address not set");
        require(address(feeDistributor.REWARD_TOKEN()) == DAO.SDT, "FeeDistributor reward token not set");
        require(feeDistributorStartTime > block.timestamp, "FeeDistributor start time not in the future");
    }
}
