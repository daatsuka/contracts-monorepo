// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleEnso} from "src/router/modules/RouterModuleEnso.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";

contract DeployAndSetEnsoModule is Script {
    function _run(Router router, address ensoRouter) internal {
        router.setModule(RouterIdentifierMapping.ENSO, address(new RouterModuleEnso(ensoRouter)), true);
    }

    /// @notice Deploy the RouterModuleEnso contract and set it in the Router
    /// @dev The `ROUTER` (address) environment variable must be set
    function run() external {
        vm.startBroadcast();

        address ensoRouter = vm.envOr("ENSO", CommonUniversal.ENSO);

        Router router = Router(vm.envAddress("ROUTER"));
        _run(router, ensoRouter);

        require(
            keccak256(bytes(router.getModule(RouterIdentifierMapping.ENSO).name()))
                == keccak256(bytes(type(RouterModuleEnso).name)),
            "Module incorrectly deployed"
        );

        vm.stopBroadcast();
    }
}
