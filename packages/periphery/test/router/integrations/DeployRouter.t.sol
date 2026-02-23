// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {Core} from "@address-book/src/SDEthereum.sol";
import {Router} from "src/router/Router.sol";
import {DeployRouter as DeployRouterScript} from "script/router/02_DeployRouter.s.sol";

contract RouterDeployFork is Test, DeployRouterScript {
    address internal constant EXPECTED_OWNER = Core.GOVERNANCE;

    uint256[] internal forks;

    function setUp() public {
        vm.createSelectFork("mainnet", 23_684_453);
        forks.push(vm.createFork("base", 28026639));
    }

    function test_RouterIsCorrectlyDeployed() external {
        // it sets the sender as owner
        Router router;

        address[] memory expectedAddresses = new address[](forks.length);

        for (uint256 i; i < forks.length; i++) {
            vm.selectFork(forks[i]);

            vm.startPrank(msg.sender);
            (address accountant, address enso) = _getLocalContracts(block.chainid);
            router = _run(accountant, enso);
            vm.stopPrank();

            expectedAddresses[i] = address(router);
            assertEq(router.owner(), EXPECTED_OWNER, "Router owner is not the expected owner");

            if (i == 0) continue;
            assertEq(expectedAddresses[i - 1], address(router), "Router address is not the expected address");
        }
    }
}
