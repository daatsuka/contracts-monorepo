// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {DeployAndSetDepositModule} from "script/router/03_DeployAndSetDepositModule.s.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleDeposit} from "src/router/modules/RouterModuleDeposit.sol";

contract Router__SetupRouterDepositModuleScript is Test, DeployAndSetDepositModule {
    function test_RouterDepositModuleIsCorrectlyDeployed(bytes32 salt) external {
        Router router = new Router{salt: salt}();

        _run(address(router));

        assertEq(router.getModuleName(RouterIdentifierMapping.DEPOSIT), type(RouterModuleDeposit).name);
    }
}
