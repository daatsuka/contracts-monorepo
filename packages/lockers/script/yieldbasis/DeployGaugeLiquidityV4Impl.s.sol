// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script, console} from "forge-std/src/Script.sol";

/// @notice Deployment script for new GaugeLiquidityV4 implementation
/// @dev Deploys Vyper contract using deployCode
contract DeployGaugeLiquidityV4Impl is Script {
    function run() external returns (address implementation) {
        vm.createSelectFork("mainnet");
        vm.startBroadcast();

        implementation = deployCode("GaugeLiquidityV4.vy");
        console.log("GaugeLiquidityV4 implementation deployed at:", implementation);

        vm.stopBroadcast();
    }
}
