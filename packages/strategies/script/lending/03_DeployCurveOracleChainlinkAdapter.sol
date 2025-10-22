// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurvePriceFeedChainlinkAdapter} from "src/integrations/curve/oracles/CurvePriceFeedChainlinkAdapter.sol";

contract DeployCurvePriceFeedChainlinkAdapterScript is Script {
    function run() external returns (CurvePriceFeedChainlinkAdapter curvePriceFeedChainlinkAdapter) {
        address curveOracle = vm.envAddress("CURVE_ORACLE");
        require(curveOracle.code.length != 0, "CurveOracle not deployed");

        vm.startBroadcast();
        curvePriceFeedChainlinkAdapter = new CurvePriceFeedChainlinkAdapter(curveOracle);
        vm.stopBroadcast();

        require(
            address(curvePriceFeedChainlinkAdapter.CURVE_PRICE_FEED()) == curveOracle,
            "CurvePriceFeedChainlinkAdapter not deployed"
        );

        (, int256 answer,,,) = curvePriceFeedChainlinkAdapter.latestRoundData();
        require(
            uint256(answer) == curvePriceFeedChainlinkAdapter.price(), "CurvePriceFeedChainlinkAdapter price mismatch"
        );
    }
}
