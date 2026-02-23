// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {IRouter} from "src/router/interfaces/IRouter.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleVLSDT} from "src/router/modules/RouterModuleVLSDT.sol";

/// @title DeployAndSetVLSDTModule
/// @notice Deployment script for RouterModuleVLSDT
/// @dev Enables migration from veSDT, staking, reward distribution, claims, and checkpoints via the Router.
///      The Router must be registered as an operator in vlSDT after deployment for privileged actions
///      (migrateVeSDT, claim, claimFor) to work.
contract DeployAndSetVLSDTModule is Script {
    /// @notice Deploy the RouterModuleVLSDT contract and set it in the Router
    /// @dev The `ROUTER` and `VLSDT` (address) environment variables must be set
    function run() external {
        IRouter router = IRouter(vm.envAddress("ROUTER"));
        address vlSDT = vm.envAddress("VLSDT");

        vm.startBroadcast();

        router.setModule(RouterIdentifierMapping.VLSDT, address(new RouterModuleVLSDT(vlSDT)), true);
        require(address(router.getModule(RouterIdentifierMapping.VLSDT)) != address(0), "Module not set");

        vm.stopBroadcast();

        // ================================================================
        // POST-DEPLOYMENT NOTES
        // ================================================================
        //
        // After deploying the module, the Router must be registered as an
        // operator in vlSDT for the following functions to work:
        //   - migrateVeSDT(): calls veSDT.forceMigrate(msg.sender)
        //   - claim(): calls feeDistributor.claim(user, user)
        //   - claimFor(): calls feeDistributor.claim(user, router)
        //
        // Register the Router as operator (from vlSDT governance):
        //   vlSDT.setOperatorAuthorization(ROUTER, true);
        //
        // ================================================================
    }
}
