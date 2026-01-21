// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {CurveProtocol, CurveLocker, CurveStrategy} from "@address-book/src/CurveEthereum.sol";
import {OnlyBoostAllocator} from "src/integrations/curve/OnlyBoostAllocator.sol";

/// @notice Deploys the OnlyBoostAllocator on Ethereum mainnet using address-book constants.
contract DeployOnlyBoostAllocator is Script {
    address public constant DEPLOYER = 0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62;

    function run() external returns (OnlyBoostAllocator allocator) {
        vm.startBroadcast(DEPLOYER);

        allocator = new OnlyBoostAllocator(
            CurveLocker.LOCKER,
            CurveStrategy.GATEWAY,
            CurveStrategy.PROTOCOL_CONTROLLER,
            CurveStrategy.CONVEX_SIDECAR_FACTORY,
            CurveProtocol.VE_BOOST,
            CurveProtocol.CONVEX_PROXY,
            bytes4(keccak256("CURVE")),
            CurveProtocol.GAUGE_CONTROLLER
        );

        vm.stopBroadcast();
    }
}
