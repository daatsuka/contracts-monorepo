// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {DAO} from "@address-book/src/DaoEthereum.sol";
import {Router} from "src/router/Router.sol";
import {DeployRouter} from "script/router/01_DeployRouter.s.sol";

contract RouterDeployFork is Test, DeployRouter {
    address internal constant EXPECTED_OWNER = DAO.GOVERNANCE;
    address internal constant EXPECTED_ADDRESS =
        0xCB45BBa14ED2914629131A1aaB783E6590A2d177;

    uint256[] internal forks;

    function setUp() public {
        forks.push(vm.createFork("mainnet", 22_275_265));
        forks.push(vm.createFork("base", 28026639));
    }

    function test_RouterIsCorrectlyDeployed() external {
        // it sets the sender as owner
        Router router;

        for (uint256 i; i < forks.length; i++) {
            vm.selectFork(forks[i]);
            router = _run();
            assertEq(address(router), EXPECTED_ADDRESS);
            assertEq(router.owner(), EXPECTED_OWNER);
        }
    }
}
