// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {BalancerProtocol, BalancerLocker, BalancerStrategy} from "@address-book/src/BalancerEthereum.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";
import {OnlyBoostAllocator} from "src/integrations/curve/OnlyBoostAllocator.sol";

/// @notice Deploys the OnlyBoostAllocator for Balancer on Ethereum mainnet using address-book constants.
contract DeployOnlyBoostAllocator is Script {
    address public constant DEPLOYER = 0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62;

    function run() external returns (OnlyBoostAllocator allocator) {
        vm.startBroadcast(DEPLOYER);

        allocator = new OnlyBoostAllocator(
            BalancerLocker.LOCKER,
            BalancerStrategy.GATEWAY,
            CurveStrategy.PROTOCOL_CONTROLLER, // Shared with Curve
            BalancerStrategy.AURA_SIDECAR_FACTORY,
            BalancerProtocol.VE_BOOST,
            AuraProtocol.VOTER_PROXY,
            bytes4(keccak256("BALANCER")),
            BalancerProtocol.GAUGE_CONTROLLER
        );

        vm.stopBroadcast();
    }
}
