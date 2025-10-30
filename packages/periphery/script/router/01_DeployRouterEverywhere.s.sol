// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {DeployRouter} from "script/router/02_DeployRouter.s.sol";
import {Router} from "src/router/Router.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";
import {CurveStrategy as CurveArbitrum} from "@address-book/src/CurveArbitrum.sol";
import {CurveStrategy as CurveBase} from "@address-book/src/CurveBase.sol";
import {Common as CommonBase} from "@address-book/src/CommonBase.sol";
import {CurveStrategy as CurveEthereum} from "@address-book/src/CurveEthereum.sol";
import {Common as CommonEthereum} from "@address-book/src/CommonEthereum.sol";
import {CurveStrategy as CurveFrax} from "@address-book/src/CurveFraxtal.sol";
import {CurveStrategy as CurveOptimism} from "@address-book/src/CurveOptimism.sol";
import {CurveStrategy as CurveSonic} from "@address-book/src/CurveSonic.sol";

contract DeployRouterAll is DeployRouter {
    uint256[] private forks;

    function setUp() external {
        forks.push(vm.createFork("sonic"));
        forks.push(vm.createFork("bnb"));
        forks.push(vm.createFork("frax"));
        forks.push(vm.createFork("base"));
        forks.push(vm.createFork("mainnet"));
        forks.push(vm.createFork("optimism"));
        forks.push(vm.createFork("arbitrum"));
        // forks.push(vm.createFork("taiko")); // TODO: missing enso there
        // forks.push(vm.createFork("polygon")); // TODO: missing Curve addresses
    }

    function _setEnv() internal {
        if (block.chainid == 42161) {
            vm.setEnv("ACCOUNTANT", vm.toString(CurveArbitrum.ACCOUNTANT));
            vm.setEnv("ENSO", vm.toString(CommonUniversal.ENSO));
        } else if (block.chainid == 8453) {
            vm.setEnv("ACCOUNTANT", vm.toString(CurveBase.ACCOUNTANT));
            vm.setEnv("ENSO", vm.toString(CommonBase.ENSO));
        } else if (block.chainid == 1) {
            vm.setEnv("ACCOUNTANT", vm.toString(CurveEthereum.ACCOUNTANT));
            vm.setEnv("ENSO", vm.toString(CommonEthereum.ENSO));
        } else if (block.chainid == 252) {
            vm.setEnv("ACCOUNTANT", vm.toString(CurveFrax.ACCOUNTANT));
            vm.setEnv("ENSO", vm.toString(CommonUniversal.ENSO));
        } else if (block.chainid == 10) {
            vm.setEnv("ACCOUNTANT", vm.toString(CurveOptimism.ACCOUNTANT));
            vm.setEnv("ENSO", vm.toString(CommonUniversal.ENSO));
        } else if (block.chainid == 146) {
            vm.setEnv("ACCOUNTANT", vm.toString(CurveSonic.ACCOUNTANT));
            vm.setEnv("ENSO", vm.toString(CommonUniversal.ENSO));
        } else {
            revert("Unsupported chain");
        }
    }

    /// @notice Deploy the Router contract to all forks
    function run() external override returns (Router router) {
        for (uint256 i; i < forks.length; i++) {
            vm.selectFork(forks[i]);

            vm.startBroadcast();
            _setEnv();
            router = _run();
            vm.stopBroadcast();
        }
    }
}
