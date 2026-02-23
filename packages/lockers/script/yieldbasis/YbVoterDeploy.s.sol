// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {TransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

import {External} from "@address-book/src/ExternalEthereum.sol";
import {Core} from "@address-book/src/SDEthereum.sol";
import {YbVoter} from "src/integrations/yieldbasis/YbVoter.sol";
import {Locker} from "@address-book/src/YieldbasisEthereum.sol";

/// @notice Deployment script for a voter.
contract YbVoterDeploy is Script {
    address internal voter;

    address internal deployer = 0x428419Ad92317B09FE00675F181ac09c87D16450;

    function run() external returns (address gauge) {
        vm.createSelectFork("mainnet");
        vm.startBroadcast(deployer);

        voter =
            address(new YbVoter(Locker.LOCKER));

        vm.stopBroadcast();
    }
}