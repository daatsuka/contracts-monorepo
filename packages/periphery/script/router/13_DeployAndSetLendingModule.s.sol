// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleLending} from "src/router/modules/RouterModuleLending.sol";

contract DeployAndSetLendingModule is Script {
    function _run(Router router) internal {
        router.setModule(RouterIdentifierMapping.LENDING, address(new RouterModuleLending()), true);
    }

    /// @notice Deploy the RouterModuleLending contract and set it in the Router
    /// @dev The `ROUTER` (address) environment variable must be set
    function run() external {
        vm.startBroadcast();

        Router router = Router(vm.envAddress("ROUTER"));
        _run(router);

        require(
            keccak256(bytes(router.getModule(RouterIdentifierMapping.LENDING).name()))
                == keccak256(bytes(type(RouterModuleLending).name)),
            "Module incorrectly deployed"
        );

        vm.stopBroadcast();
    }
}
