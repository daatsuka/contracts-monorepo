// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {BalancerLocker, BalancerProtocol} from "@address-book/src/BalancerEthereum.sol";
import {Core} from "@address-book/src/SDEthereum.sol";
import {VeBoostDelegation} from "src/common/VeBoostDelegation.sol";

contract Deploy is Script {
    function run() public {
        vm.createSelectFork("mainnet");

        // Start timestamp for reward distribution (current week boundary)
        uint256 startTimestamp = (block.timestamp / 1 weeks) * 1 weeks;

        vm.startBroadcast();

        VeBoostDelegation veBoostDelegation = new VeBoostDelegation(
            BalancerLocker.LOCKER,
            BalancerProtocol.VE_BOOST,
            BalancerProtocol.BAL,
            Core.SDT,
            "Balancer veBPT Boost",
            "veBPT-boost",
            startTimestamp
        );

        vm.stopBroadcast();

        // Log deployed address
        // Update BalancerStrategy.VE_BOOST_DELEGATION with this address
    }
}
