// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleMigrationYearn} from "src/router/modules/RouterModuleMigrationYearn.sol";

contract DeployAndSetMigrationYearnModule is Script {
    function _run(Router router) internal {
        router.setModule(RouterIdentifierMapping.MIGRATION_YEARN, address(new RouterModuleMigrationYearn()), true);
    }

    /// @notice Deploy the RouterModuleMigrationYearn contract and set it in the Router
    /// @dev The `ROUTER` (address) environment variable must be set
    function run() external {
        vm.startBroadcast();

        Router router = Router(vm.envAddress("ROUTER"));
        _run(router);

        require(
            keccak256(bytes(router.getModule(RouterIdentifierMapping.MIGRATION_YEARN).name()))
                == keccak256(bytes(type(RouterModuleMigrationYearn).name)),
            "Module incorrectly deployed"
        );

        vm.stopBroadcast();
    }
}
