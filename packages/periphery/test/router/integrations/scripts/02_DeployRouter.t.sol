// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {DeployRouter} from "script/router/02_DeployRouter.s.sol";
import {Router} from "src/router/Router.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import "src/router/modules/RouterModules.sol" as RouterModules;

contract Router__DeployRouterModulesScript is Test, DeployRouter {
    function setUp() external {
        // need to run the test on a chain where the CREATEX contract is deployed
        vm.createSelectFork("mainnet", 23_684_453);
    }

    function test_RouterModulesAreCorrectlyDeployed() external {
        vm.startPrank(msg.sender);
        Router router = _run();
        vm.stopPrank();

        assertEq(router.getModuleName(RouterIdentifierMapping.DEPOSIT), type(RouterModules.Deposit).name);
        assertEq(router.getModuleName(RouterIdentifierMapping.WITHDRAW), type(RouterModules.Withdraw).name);
        assertEq(router.getModuleName(RouterIdentifierMapping.CLAIM), type(RouterModules.Claim).name);
        assertEq(
            router.getModuleName(RouterIdentifierMapping.MIGRATION_STAKEDAOV1),
            type(RouterModules.MigrationStakeDAOV1).name
        );
        assertEq(router.getModuleName(RouterIdentifierMapping.MIGRATION_CURVE), type(RouterModules.MigrationCurve).name);
        assertEq(router.getModuleName(RouterIdentifierMapping.MIGRATION_YEARN), type(RouterModules.MigrationYearn).name);
        assertEq(router.getModuleName(RouterIdentifierMapping.SD_TOKEN), type(RouterModules.SDToken).name);
        assertEq(router.getModuleName(RouterIdentifierMapping.ERC20_MANAGER), type(RouterModules.ERC20Manager).name);
        assertEq(router.getModuleName(RouterIdentifierMapping.ENSO), type(RouterModules.Enso).name);
    }
}
