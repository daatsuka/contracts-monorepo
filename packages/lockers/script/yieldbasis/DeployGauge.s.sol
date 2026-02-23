// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {TransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

import {Core} from "@address-book/src/SDEthereum.sol";
import {CurveProtocol} from "@address-book/src/CurveEthereum.sol";
import {Locker} from "@address-book/src/YieldbasisEthereum.sol";

/// @notice Deployment script for a veSDT-boosted GaugeLiquidityV4 staking sdYB.
/// @dev Required env var:
///         - SDYB_TOKEN: address of the staking token (sdYB)
contract DeployGauge is Script {
    function run() external returns (address gauge) {
        address stakingToken = Locker.SDTOKEN;
        address locker = Locker.LOCKER;
        address deployer = 0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62;

        vm.createSelectFork("mainnet");
        vm.startBroadcast(deployer);

        bytes memory initData = abi.encodeWithSelector(
            bytes4(keccak256("initialize(address,address,address,address,address,address)")),
            stakingToken,
            locker,
            Core.SDT,
            Core.VESDT,
            Core.VESDT_BOOST_PROXY,
            Core.GOVERNANCE
        );

        gauge = address(
            new TransparentUpgradeableProxy(CurveProtocol.LIQUIDITY_GAUGE_V4_IMPLEMENTATION, Core.PROXY_ADMIN, initData)
        );

        vm.stopBroadcast();
    }
}
