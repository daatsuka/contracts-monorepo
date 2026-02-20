// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {IVlSDT} from "src/interfaces/IVlSDT.sol";

contract SetVlSDTOperator is Script {
    function run() public {
        IVlSDT vlsdt = IVlSDT(vm.envAddress("VLSDT"));
        address operator = vm.envAddress("OPERATOR");
        bool newPermission = vm.envBool("NEW_PERMISSION");

        vm.startBroadcast();
        bool isOperator = vlsdt.isOperator(operator);
        require(isOperator != newPermission, "Operator permission already set");

        vlsdt.setOperatorAuthorization(operator, newPermission);
        vm.stopBroadcast();

        require(vlsdt.isOperator(operator) == newPermission, "Operator permission not set");
    }
}
