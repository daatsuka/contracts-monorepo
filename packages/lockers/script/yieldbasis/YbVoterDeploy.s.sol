// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {TransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

import {Common} from "@address-book/src/CommonEthereum.sol";
import {DAO} from "@address-book/src/DaoEthereum.sol";
import {YbVoter} from "src/integrations/yieldbasis/YbVoter.sol";
import {YieldBasisLocker} from "@address-book/src/YieldbasisEthereum.sol";

/// @notice Deployment script for a voter.
contract YbVoterDeploy is Script {
    address internal voter;

    address internal deployer = 0x428419Ad92317B09FE00675F181ac09c87D16450;

    function run() external returns (address gauge) {
        vm.createSelectFork("mainnet");
        vm.startBroadcast(deployer);

        voter =
            address(new YbVoter(YieldBasisLocker.LOCKER));

        vm.stopBroadcast();
    }
}