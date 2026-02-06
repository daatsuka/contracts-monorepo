// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {IVlFeeDistributor} from "src/interfaces/IVlFeeDistributor.sol";

contract SetFeeDistributorOperator is Script {
    function run() public {
        IVlFeeDistributor feeDistributor = IVlFeeDistributor(vm.envAddress("FEE_DISTRIBUTOR"));
        address operator = vm.envAddress("OPERATOR");

        vm.startBroadcast();
        feeDistributor.setOperatorAuthorization(operator, true);
        vm.stopBroadcast();
    }
}
