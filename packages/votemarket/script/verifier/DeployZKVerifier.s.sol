// SPDX-License-Identifier: GPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "@forge-std/src/Script.sol";
import {ZKVerifier} from "src/verifiers/ZKVerifier.sol";
import {ExternalUniversal} from "@address-book/src/ExternalUniversal.sol";
import {CreateX} from "@shared/src/create/CreateX.sol";

contract DeployZKVerifier is Script {
    string[] internal networks = ["arbitrum", "optimism", "base", "polygon"];

    function run() public returns (address zkVerifier) {
        address oracle = vm.envAddress("ORACLE");
        address sp1Verifier = vm.envOr("SP1_VERIFIER", ExternalUniversal.SP1_VERIFIER_GATEWAY);
        bytes32 programVKey = vm.envBytes32("PROGRAM_VKEY");
        address owner = vm.envAddress("OWNER");
        bytes32 salt = keccak256(abi.encodePacked("STAKEDAO.VOTEMARKET.VERIFIER.ZK.V0"));

        for (uint256 i = 0; i < networks.length; i++) {
            vm.createSelectFork(vm.rpcUrl(networks[i]));
            vm.startBroadcast();
            address deployedAddress = CreateX.deployCreate3(
                salt,
                abi.encodePacked(type(ZKVerifier).creationCode, abi.encode(oracle, sp1Verifier, programVKey, owner))
            );
            vm.stopBroadcast();

            if (zkVerifier == address(0)) {
                zkVerifier = deployedAddress;
            } else {
                require(zkVerifier == deployedAddress, string.concat("ZKVerifier: Address mismatch on ", networks[i]));
            }
        }
    }
}
