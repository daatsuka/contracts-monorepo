// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {CreateX, ICreateX} from "@shared/src/create/CreateX.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";
import "src/router/modules/RouterModules.sol" as RouterModules;

contract DeployRouter is Script {
    function _run() internal returns (Router router) {
        // Deploy the router while keeping the ownership of the router to the deployer
        router = Router(
            CreateX.deployCreate2AndInit(
                keccak256("STAKEDAO.STAKING.V2.ROUTER.V1_SALT"),
                abi.encodePacked(type(Router).creationCode),
                abi.encodeWithSelector(Ownable.transferOwnership.selector, msg.sender),
                ICreateX.Values({constructorAmount: 0, initCallAmount: 0}),
                address(0)
            )
        );

        // Setup the router with all the different modules
        router.setModule(RouterIdentifierMapping.DEPOSIT, address(new RouterModules.Deposit()), false);
        router.setModule(RouterIdentifierMapping.WITHDRAW, address(new RouterModules.Withdraw()), false);
        router.setModule(
            RouterIdentifierMapping.CLAIM,
            address(new RouterModules.Claim(vm.envOr("ACCOUNTANT", CurveStrategy.ACCOUNTANT))),
            false
        );
        router.setModule(
            RouterIdentifierMapping.MIGRATION_STAKEDAOV1, address(new RouterModules.MigrationStakeDAOV1()), false
        );
        router.setModule(RouterIdentifierMapping.MIGRATION_CURVE, address(new RouterModules.MigrationCurve()), false);
        router.setModule(RouterIdentifierMapping.MIGRATION_YEARN, address(new RouterModules.MigrationYearn()), false);
        router.setModule(RouterIdentifierMapping.SD_TOKEN, address(new RouterModules.SDToken()), false);
        router.setModule(RouterIdentifierMapping.ERC20_MANAGER, address(new RouterModules.ERC20Manager()), false);
        router.setModule(
            RouterIdentifierMapping.ENSO, address(new RouterModules.Enso(vm.envOr("ENSO", CommonUniversal.ENSO))), false
        );
        router.setModule(RouterIdentifierMapping.REWARDS_FETCHER, address(new RouterModules.RewardsFetcher()), false);
        router.setModule(RouterIdentifierMapping.LENDING, address(new RouterModules.Lending()), false);

        // Transfer ownership to the DAO
        Ownable(address(router)).transferOwnership(DAO.GOVERNANCE);

        return router;
    }

    /// @notice Deploy the Router contract and transfer ownership to the DAO
    /// @return router The address of the deployed Router contract
    function run() external virtual returns (Router router) {
        vm.startBroadcast();

        router = _run();

        vm.stopBroadcast();
    }
}
