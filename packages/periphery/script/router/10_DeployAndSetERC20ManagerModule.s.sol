// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleERC20Manager} from "src/router/modules/RouterModuleERC20Manager.sol";

contract DeployAndSetERC20ManagerModule is Script {
    function _run(Router router) internal {
        router.setModule(RouterIdentifierMapping.ERC20_MANAGER, address(new RouterModuleERC20Manager()), true);
    }

    /// @notice Deploy the RouterModuleERC20Manager contract and set it in the Router
    /// @dev The `ROUTER` (address) environment variable must be set
    function run() external {
        vm.startBroadcast();

        Router router = Router(vm.envAddress("ROUTER"));
        _run(router);

        require(
            keccak256(bytes(router.getModule(RouterIdentifierMapping.ERC20_MANAGER).name()))
                == keccak256(bytes(type(RouterModuleERC20Manager).name)),
            "Module incorrectly deployed"
        );

        vm.stopBroadcast();
    }
}
