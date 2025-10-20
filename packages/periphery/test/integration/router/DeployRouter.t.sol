// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {DAO} from "@address-book/src/DaoEthereum.sol";
import {Router} from "src/router/Router.sol";
import {DeployRouter} from "script/router/01_DeployRouter.s.sol";

contract RouterDeployFork is Test, DeployRouter {
    address internal constant EXPECTED_OWNER = DAO.GOVERNANCE;

    uint256[] internal forks;

    function setUp() public {
        forks.push(vm.createFork("mainnet", 22_275_265));
        forks.push(vm.createFork("base", 28026639));
    }

    function test_RouterIsCorrectlyDeployed() external {
        // it sets the sender as owner
        Router router;

        address[] memory expectedAddresses = new address[](forks.length);

        for (uint256 i; i < forks.length; i++) {
            vm.selectFork(forks[i]);
            router = _run();

            expectedAddresses[i] = address(router);
            if (i != 0) expectedAddresses[i - 1] = address(router);
            assertEq(router.owner(), EXPECTED_OWNER);
        }
    }
}
