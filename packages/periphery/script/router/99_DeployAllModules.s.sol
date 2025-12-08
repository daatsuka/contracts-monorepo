// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {DeployRouter, RouterModules} from "script/router/02_DeployRouter.s.sol";
import {Router} from "src/router/Router.sol";
import {console2} from "forge-std/src/console2.sol";

contract DeployRouterAllModules is DeployRouter {
    function _run(address accountant, address enso) internal override returns (Router) {
        address deposit = address(new RouterModules.Deposit());
        address withdraw = address(new RouterModules.Withdraw());
        address claim = address(new RouterModules.Claim(accountant));
        address migrationStakeDAOV1 = address(new RouterModules.MigrationStakeDAOV1());
        address migrationCurve = address(new RouterModules.MigrationCurve());
        address migrationYearn = address(new RouterModules.MigrationYearn());
        address sdToken = address(new RouterModules.SDToken());
        address erc20Manager = address(new RouterModules.ERC20Manager());
        address ensoModule;
        if (enso != address(0)) {
            ensoModule = address(new RouterModules.Enso(enso));
        }
        address rewardsFetcher = address(new RouterModules.RewardsFetcher());
        address lending = address(new RouterModules.Lending());

        // forgefmt: disable-start
        require(deposit.code.length > 0, "Deposit module not deployed");
        require(withdraw.code.length > 0, "Withdraw module not deployed");
        require(claim.code.length > 0, "Claim module not deployed");
        require(migrationStakeDAOV1.code.length > 0, "MigrationStakeDAOV1 module not deployed");
        require(migrationCurve.code.length > 0, "MigrationCurve module not deployed");
        require(migrationYearn.code.length > 0, "MigrationYearn module not deployed");
        require(sdToken.code.length > 0, "SDToken module not deployed");
        require(erc20Manager.code.length > 0, "ERC20Manager module not deployed");
        if (enso != address(0)) require(ensoModule.code.length > 0, "Enso module not deployed");
        require(rewardsFetcher.code.length > 0, "RewardsFetcher module not deployed");
        require(lending.code.length > 0, "Lending module not deployed");
        // forgefmt: disable-end

        console2.log("Deposit", deposit);
        console2.log("Withdraw", withdraw);
        console2.log("Claim", claim);
        console2.log("MigrationStakeDAOV1", migrationStakeDAOV1);
        console2.log("MigrationCurve", migrationCurve);
        console2.log("MigrationYearn", migrationYearn);
        console2.log("SDToken", sdToken);
        console2.log("ERC20Manager", erc20Manager);
        if (enso != address(0)) console2.log("Enso", ensoModule);
        console2.log("RewardsFetcher", rewardsFetcher);
        console2.log("Lending", lending);
    }

    /// @notice Deploy all modules to all forks
    function run() external override returns (Router) {
        (address accountant, address enso) = _getLocalContracts(block.chainid);

        vm.startBroadcast();
        _run(accountant, enso);
        vm.stopBroadcast();
    }
}
