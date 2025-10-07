// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {SetRouterModules} from "script/router/02_SetupRouterModules.s.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleClaim} from "src/router/modules/RouterModuleClaim.sol";
import {RouterModuleDeposit} from "src/router/modules/RouterModuleDeposit.sol";
import {RouterModuleWithdraw} from "src/router/modules/RouterModuleWithdraw.sol";

contract Router__DeployRouterModulesScript is Test, SetRouterModules {
    function test_RouterModulesAreCorrectlyDeployed(bytes32 salt) external {
        Router router = new Router{salt: salt}();

        _run(address(router));

        assertEq(router.getModuleName(RouterIdentifierMapping.DEPOSIT), type(RouterModuleDeposit).name);
        assertEq(router.getModuleName(RouterIdentifierMapping.WITHDRAW), type(RouterModuleWithdraw).name);
        assertEq(router.getModuleName(RouterIdentifierMapping.CLAIM), type(RouterModuleClaim).name);
    }
}
