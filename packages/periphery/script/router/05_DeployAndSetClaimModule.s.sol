// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleClaim} from "src/router/modules/RouterModuleClaim.sol";

contract DeployAndSetClaimModule is Script {
    function _run(Router router, address accountant) internal {
        router.setModule(RouterIdentifierMapping.CLAIM, address(new RouterModuleClaim(accountant)), true);
    }

    /// @notice Deploy the RouterModuleClaim contract and set it in the Router
    /// @dev The `ROUTER` (address) environment variable must be set
    function run() external {
        vm.startBroadcast();

        Router router = Router(vm.envAddress("ROUTER"));
        address accountant = vm.envAddress("ACCOUNTANT");
        require(accountant != address(0), "ACCOUNTANT not set");
        _run(router, accountant);

        require(
            keccak256(bytes(router.getModule(RouterIdentifierMapping.CLAIM).name()))
                == keccak256(bytes(type(RouterModuleClaim).name)),
            "Module incorrectly deployed"
        );

        vm.stopBroadcast();
    }
}
