// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {Script} from "forge-std/src/Script.sol";
import {Router} from "src/router/Router.sol";
import {CreateX, ICreateX} from "@shared/src/create/CreateX.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract DeployRouter is Script {
    function _run() internal returns (Router router) {
        router = Router(
            CreateX.deployCreate2AndInit(
                keccak256("STAKEDAO.STAKING.V2.ROUTER.V1_SALT"),
                abi.encodePacked(type(Router).creationCode),
                abi.encodeWithSelector(
                    Ownable.transferOwnership.selector,
                    DAO.GOVERNANCE
                ),
                ICreateX.Values({constructorAmount: 0, initCallAmount: 0}),
                address(0)
            )
        );
    }

    /// @notice Deploy the Router contract and transfer ownership to the DAO
    /// @return router The address of the deployed Router contract
    function run() external virtual returns (Router router) {
        vm.startBroadcast();

        router = _run();

        vm.stopBroadcast();
    }
}
