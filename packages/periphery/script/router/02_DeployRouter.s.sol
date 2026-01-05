// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {CreateX, ICreateX} from "@shared/src/create/CreateX.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";
import {CurveStrategy as CurveEthereum} from "@address-book/src/CurveEthereum.sol";
import {CurveStrategy as CurveArbitrum} from "@address-book/src/CurveArbitrum.sol";
import {CurveStrategy as CurveFraxtal} from "@address-book/src/CurveFraxtal.sol";
import {CurveStrategy as CurveBase} from "@address-book/src/CurveBase.sol";
import {CurveStrategy as CurveSonic} from "@address-book/src/CurveSonic.sol";
import {CurveStrategy as CurveOptimism} from "@address-book/src/CurveOptimism.sol";
import {CurveStrategy as CurveEtherlink} from "@address-book/src/CurveEtherlink.sol";
import {CurveStrategy as CurveTaiko} from "@address-book/src/CurveTaiko.sol";
import "src/router/modules/RouterModules.sol" as RouterModules;

contract DeployRouter is Script {
    function _run(address accountant, address enso) internal virtual returns (Router router) {
        // Deploy the router while keeping the ownership of the router to the deployer
        router = Router(
            CreateX.deployCreate2AndInit(
                keccak256("STAKEDAO.STAKING.V2.ROUTER.V2_SALT"),
                abi.encodePacked(type(Router).creationCode),
                abi.encodeWithSelector(Ownable.transferOwnership.selector, msg.sender),
                ICreateX.Values({constructorAmount: 0, initCallAmount: 0}),
                address(0)
            )
        );
        require(address(router) != address(0), "Router not deployed");

        // forgefmt: disable-start
        router.setModule(RouterIdentifierMapping.DEPOSIT, address(new RouterModules.Deposit()), false);
        router.setModule(RouterIdentifierMapping.WITHDRAW, address(new RouterModules.Withdraw()), false);
        router.setModule(RouterIdentifierMapping.CLAIM, address(new RouterModules.Claim(accountant)), false);
        router.setModule(RouterIdentifierMapping.MIGRATION_STAKEDAOV1, address(new RouterModules.MigrationStakeDAOV1()), false);
        router.setModule(RouterIdentifierMapping.MIGRATION_CURVE, address(new RouterModules.MigrationCurve()), false);
        router.setModule(RouterIdentifierMapping.MIGRATION_YEARN, address(new RouterModules.MigrationYearn()), false);
        router.setModule(RouterIdentifierMapping.SD_TOKEN, address(new RouterModules.SDToken()), false);
        router.setModule(RouterIdentifierMapping.ERC20_MANAGER, address(new RouterModules.ERC20Manager()), false);
        if (enso != address(0)) router.setModule(RouterIdentifierMapping.ENSO, address(new RouterModules.Enso(enso)), false);
        router.setModule(RouterIdentifierMapping.REWARDS_FETCHER, address(new RouterModules.RewardsFetcher()), false);
        router.setModule(RouterIdentifierMapping.LENDING, address(new RouterModules.Lending()), false);
        // forgefmt: disable-end

        // forgefmt: disable-start
        require(address(router.getModule(RouterIdentifierMapping.DEPOSIT)) != address(0), "Deposit module not deployed");
        require(address(router.getModule(RouterIdentifierMapping.WITHDRAW)) != address(0), "Withdraw module not deployed");
        require(address(router.getModule(RouterIdentifierMapping.CLAIM)) != address(0), "Claim module not deployed");
        require(address(router.getModule(RouterIdentifierMapping.MIGRATION_STAKEDAOV1)) != address(0), "MigrationStakeDAOV1 module not deployed");
        require(address(router.getModule(RouterIdentifierMapping.MIGRATION_CURVE)) != address(0), "MigrationCurve module not deployed");
        require(address(router.getModule(RouterIdentifierMapping.MIGRATION_YEARN)) != address(0), "MigrationYearn module not deployed");
        require(address(router.getModule(RouterIdentifierMapping.SD_TOKEN)) != address(0), "SDToken module not deployed");
        require(address(router.getModule(RouterIdentifierMapping.ERC20_MANAGER)) != address(0), "ERC20Manager module not deployed");
        if (enso != address(0)) require(address(router.getModule(RouterIdentifierMapping.ENSO)) != address(0), "Enso module not deployed");
        require(address(router.getModule(RouterIdentifierMapping.REWARDS_FETCHER)) != address(0), "RewardsFetcher module not deployed");
        require(address(router.getModule(RouterIdentifierMapping.LENDING)) != address(0), "Lending module not deployed");
        // forgefmt: disable-end

        // Transfer ownership to the DAO
        Ownable(address(router)).transferOwnership(DAO.GOVERNANCE);

        return router;
    }

    function _getLocalContracts(uint256 chainId) internal pure returns (address accountant, address enso) {
        if (chainId == 1) {
            // Ethereum
            return (CurveEthereum.ACCOUNTANT, CommonUniversal.ENSO);
        } else if (chainId == 42161) {
            // Arbitrum
            return (CurveArbitrum.ACCOUNTANT, CommonUniversal.ENSO);
        } else if (chainId == 252) {
            // Fraxtal -- missing ENSO
            return (CurveFraxtal.ACCOUNTANT, address(0));
        } else if (chainId == 8453) {
            // Base
            return (CurveBase.ACCOUNTANT, CommonUniversal.ENSO);
        } else if (chainId == 146) {
            // Sonic
            return (CurveSonic.ACCOUNTANT, CommonUniversal.ENSO);
        } else if (chainId == 10) {
            // Optimism
            return (CurveOptimism.ACCOUNTANT, CommonUniversal.ENSO);
        } else if (chainId == 42793) {
            // Etherlink -- missing ENSO
            return (CurveEtherlink.ACCOUNTANT, address(0));
        } else if (chainId == 167000) {
            // Taiko -- missing ENSO
            return (CurveTaiko.ACCOUNTANT, address(0));
        } else if (chainId == 59144) {
            // Linea -- missing Strategies
            return (address(0), 0xA146d46823f3F594B785200102Be5385CAfCE9B5);
        } else {
            revert("Unsupported chain");
        }
    }

    /// @notice Deploy the Router contract and transfer ownership to the DAO
    /// @return router The address of the deployed Router contract
    function run() external virtual returns (Router router) {
        (address accountant, address enso) = _getLocalContracts(block.chainid);

        vm.startBroadcast();
        router = _run(accountant, enso);
        vm.stopBroadcast();
    }
}
