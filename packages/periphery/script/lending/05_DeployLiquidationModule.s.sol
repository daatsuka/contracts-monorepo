// SPDX-License-Identifier: Apache 2
pragma solidity >=0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {MorphoLiquidationModule} from "src/lending/MorphoLiquidationModule.sol";

contract DeployMorphoLiquidationModuleScript is Script {
    function run() external returns (MorphoLiquidationModule module) {
        address owner = vm.envOr("OWNER", address(0));
        address[] memory liquidators = vm.envOr("LIQUIDATORS", ",", new address[](0));

        vm.startBroadcast();
        module = new MorphoLiquidationModule(msg.sender);

        // grant the liquidator role
        bytes32 liquidatorRole = module.LIQUIDATOR_ROLE();
        for (uint256 i; i < liquidators.length; i++) {
            module.grantRole(liquidatorRole, liquidators[i]);
        }

        // transfer ownership to the owner if needed
        if (owner != address(0) && owner != msg.sender) {
            module.grantRole(module.DEFAULT_ADMIN_ROLE(), owner);
            module.revokeRole(module.DEFAULT_ADMIN_ROLE(), msg.sender);
        }

        vm.stopBroadcast();
    }
}
