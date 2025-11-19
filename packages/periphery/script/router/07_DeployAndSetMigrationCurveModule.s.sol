// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleMigrationCurve} from "src/router/modules/RouterModuleMigrationCurve.sol";

contract DeployAndSetMigrationCurveModule is Script {
    function _run(Router router) internal {
        router.setModule(RouterIdentifierMapping.MIGRATION_CURVE, address(new RouterModuleMigrationCurve()), true);
    }

    /// @notice Deploy the RouterModuleMigrationCurve contract and set it in the Router
    /// @dev The `ROUTER` (address) environment variable must be set
    function run() external {
        vm.startBroadcast();

        Router router = Router(vm.envAddress("ROUTER"));
        _run(router);

        require(
            keccak256(bytes(router.getModule(RouterIdentifierMapping.MIGRATION_CURVE).name()))
                == keccak256(bytes(type(RouterModuleMigrationCurve).name)),
            "Module incorrectly deployed"
        );

        vm.stopBroadcast();
    }
}
