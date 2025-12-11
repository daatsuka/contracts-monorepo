// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleWBTC18} from "src/router/modules/RouterModuleWBTC18.sol";

contract DeployAndSetWBTC18Module is Script {
    function _run(Router router) internal {
        router.setModule(RouterIdentifierMapping.WBTC18, address(new RouterModuleWBTC18()), true);
    }

    /// @notice Deploy the RouterModuleWBTC18 contract and set it in the Router
    /// @dev The `ROUTER` (address) environment variable must be set
    function run() external {
        vm.startBroadcast();

        Router router = Router(vm.envAddress("ROUTER"));
        _run(router);

        require(
            keccak256(bytes(router.getModule(RouterIdentifierMapping.WBTC18).name()))
                == keccak256(bytes(type(RouterModuleWBTC18).name)),
            "Module incorrectly deployed"
        );

        vm.stopBroadcast();
    }
}
