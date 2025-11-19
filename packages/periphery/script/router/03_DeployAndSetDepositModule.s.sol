// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleDeposit} from "src/router/modules/RouterModuleDeposit.sol";

contract DeployAndSetDepositModule is Script {
    function _run(Router router) internal {
        router.setModule(RouterIdentifierMapping.DEPOSIT, address(new RouterModuleDeposit()), true);
    }

    /// @notice Deploy the RouterModuleDeposit contract and set it in the Router
    /// @dev The `ROUTER` (address) environment variable must be set
    function run() external {
        vm.startBroadcast();

        Router router = Router(vm.envAddress("ROUTER"));
        _run(router);

        require(
            keccak256(bytes(router.getModule(RouterIdentifierMapping.DEPOSIT).name()))
                == keccak256(bytes(type(RouterModuleDeposit).name)),
            "Module incorrectly deployed"
        );

        vm.stopBroadcast();
    }
}
