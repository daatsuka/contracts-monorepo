// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleWithdraw} from "src/router/modules/RouterModuleWithdraw.sol";

contract DeployAndSetWithdrawModule is Script {
    function _run(Router router) internal {
        router.setModule(RouterIdentifierMapping.WITHDRAW, address(new RouterModuleWithdraw()), true);
    }

    /// @notice Deploy the RouterModuleWithdraw contract and set it in the Router
    /// @dev The `ROUTER` (address) environment variable must be set
    function run() external {
        vm.startBroadcast();

        Router router = Router(vm.envAddress("ROUTER"));
        _run(router);

        require(
            keccak256(bytes(router.getModule(RouterIdentifierMapping.WITHDRAW).name()))
                == keccak256(bytes(type(RouterModuleWithdraw).name)),
            "Module incorrectly deployed"
        );

        vm.stopBroadcast();
    }
}
