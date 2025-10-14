// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {CurveOracleChainlinkAdapter} from "src/integrations/curve/oracles/CurveOracleChainlinkAdapter.sol";

contract DeployCurveOracleChainlinkAdapterScript is Script {
    function run()
        external
        returns (CurveOracleChainlinkAdapter curveOracleChainlinkAdapter)
    {
        address curveOracle = vm.envAddress("CURVE_ORACLE");
        require(curveOracle.code.length != 0, "CurveOracle not deployed");

        vm.startBroadcast();
        curveOracleChainlinkAdapter = new CurveOracleChainlinkAdapter(
            curveOracle
        );
        vm.stopBroadcast();

        require(
            curveOracleChainlinkAdapter.curvePriceOracle() == curveOracle,
            "CurveOracleChainlinkAdapter not deployed"
        );

        (, int256 answer, , , ) = curveOracleChainlinkAdapter.latestRoundData();
        require(
            uint256(answer) == curveOracleChainlinkAdapter.price(),
            "CurveOracleChainlinkAdapter price mismatch"
        );
    }
}
