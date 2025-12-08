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
        (address accountant, address enso) = _getLocalContracts(block.chainid);
        Router router = _run(accountant, enso);
        vm.stopPrank();

        // forgefmt: disable-start
        assertEq(router.getModule(RouterIdentifierMapping.DEPOSIT).name(), type(RouterModules.Deposit).name);
        assertEq(router.getModule(RouterIdentifierMapping.WITHDRAW).name(), type(RouterModules.Withdraw).name);
        assertEq(router.getModule(RouterIdentifierMapping.CLAIM).name(), type(RouterModules.Claim).name);
        assertEq(router.getModule(RouterIdentifierMapping.MIGRATION_STAKEDAOV1).name(), type(RouterModules.MigrationStakeDAOV1).name);
        assertEq(router.getModule(RouterIdentifierMapping.MIGRATION_CURVE).name(), type(RouterModules.MigrationCurve).name);
        assertEq(router.getModule(RouterIdentifierMapping.MIGRATION_YEARN).name(), type(RouterModules.MigrationYearn).name);
        assertEq(router.getModule(RouterIdentifierMapping.SD_TOKEN).name(), type(RouterModules.SDToken).name);
        assertEq(router.getModule(RouterIdentifierMapping.ERC20_MANAGER).name(), type(RouterModules.ERC20Manager).name);
        assertEq(router.getModule(RouterIdentifierMapping.ENSO).name(), type(RouterModules.Enso).name);
        assertEq(router.getModule(RouterIdentifierMapping.LENDING).name(), type(RouterModules.Lending).name);
        // forgefmt: disable-end
    }
}
