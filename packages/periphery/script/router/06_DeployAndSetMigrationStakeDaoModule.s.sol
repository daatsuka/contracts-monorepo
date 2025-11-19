// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleMigrationStakeDAOV1} from "src/router/modules/RouterModuleMigrationStakeDAOV1.sol";

contract DeployAndSetMigrationStakeDaoModule is Script {
    function _run(Router router) internal {
        Router(router)
            .setModule(
                RouterIdentifierMapping.MIGRATION_STAKEDAOV1, address(new RouterModuleMigrationStakeDAOV1()), true
            );
    }

    /// @notice Deploy the RouterModuleMigrationStakeDAOV1 contract and set it in the Router
    /// @dev The `ROUTER` (address) environment variable must be set
    function run() external {
        vm.startBroadcast();

        Router router = Router(vm.envAddress("ROUTER"));
        _run(router);

        require(
            keccak256(bytes(router.getModule(RouterIdentifierMapping.MIGRATION_STAKEDAOV1).name()))
                == keccak256(bytes(type(RouterModuleMigrationStakeDAOV1).name)),
            "Module incorrectly deployed"
        );

        vm.stopBroadcast();
    }
}
