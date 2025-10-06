// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {DeployRouter} from "script/router/01_DeployRouter.s.sol";
import {Router} from "src/router/Router.sol";

contract DeployRouterAll is DeployRouter {
    uint256[] private forks;

    function setUp() external {
        forks.push(vm.createFork("sonic"));
        forks.push(vm.createFork("taiko"));
        forks.push(vm.createFork("bnb"));
        forks.push(vm.createFork("frax"));
        forks.push(vm.createFork("base"));
        forks.push(vm.createFork("mainnet"));
        forks.push(vm.createFork("optimism"));
        forks.push(vm.createFork("arbitrum"));
        forks.push(vm.createFork("zksync"));
        forks.push(vm.createFork("polygon"));
        forks.push(vm.createFork("polygonzkevm"));

        forks.push(vm.createFork("sepolia"));
    }

    /// @notice Deploy the Router contract to all forks
    function run() external override returns (Router router) {
        for (uint256 i; i < forks.length; i++) {
            vm.selectFork(forks[i]);

            vm.startBroadcast();
            router = _run();
            vm.stopBroadcast();
        }
    }
}
