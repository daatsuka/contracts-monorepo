// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {CurveLocker, CurveProtocol, CurveStrategy as CurveStrategyAddresses} from "@address-book/src/CurveEthereum.sol";
import {
    BalancerLocker,
    BalancerProtocol,
    BalancerStrategy as BalancerStrategyAddresses
} from "@address-book/src/BalancerEthereum.sol";

import {CurveStrategy} from "src/integrations/curve/CurveStrategy.sol";
import {BalancerStrategy} from "src/integrations/balancer/BalancerStrategy.sol";

/// @title DeployStrategiesFix
/// @notice Deploys new CurveStrategy and BalancerStrategy implementations
///         with the fix for inner call failure propagation.
/// @dev    After deployment, run GenerateStrategyUpgradeTimelockData.s.sol to generate
///         the timelock calldata for updating ProtocolController.
///
/// Run with:
///   forge script script/fix/DeployStrategiesFix.s.sol:DeployStrategiesFix \
///     --rpc-url mainnet --broadcast --verify
contract DeployStrategiesFix is Script {
    // ============ Curve Configuration ============
    address constant CURVE_PROTOCOL_CONTROLLER = CurveStrategyAddresses.PROTOCOL_CONTROLLER;
    address constant CURVE_ACCOUNTANT = CurveStrategyAddresses.ACCOUNTANT;
    address constant CURVE_LOCKER = CurveLocker.LOCKER;
    address constant CURVE_GATEWAY = CurveStrategyAddresses.GATEWAY;
    address constant CURVE_MINTER = CurveProtocol.MINTER;

    // ============ Balancer Configuration ============
    address constant BALANCER_PROTOCOL_CONTROLLER = CurveStrategyAddresses.PROTOCOL_CONTROLLER; // Shared
    address constant BALANCER_ACCOUNTANT = BalancerStrategyAddresses.ACCOUNTANT;
    address constant BALANCER_LOCKER = BalancerLocker.LOCKER;
    address constant BALANCER_GATEWAY = BalancerStrategyAddresses.GATEWAY;
    address constant BALANCER_MINTER = BalancerProtocol.MINTER;

    // ============ Deployed Addresses ============
    address public newCurveStrategy;
    address public newBalancerStrategy;

    function run() public {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(deployerPrivateKey);

        // Deploy new CurveStrategy
        newCurveStrategy = address(
            new CurveStrategy(
                CURVE_PROTOCOL_CONTROLLER,
                CURVE_ACCOUNTANT,
                CURVE_LOCKER,
                CURVE_GATEWAY,
                CURVE_MINTER
            )
        );

        // Deploy new BalancerStrategy
        newBalancerStrategy = address(
            new BalancerStrategy(
                BALANCER_PROTOCOL_CONTROLLER,
                BALANCER_ACCOUNTANT,
                BALANCER_LOCKER,
                BALANCER_GATEWAY,
                BALANCER_MINTER
            )
        );

        vm.stopBroadcast();

        _logResults();
    }

    function _logResults() internal view {
        console.log("");
        console.log("========================================================");
        console.log("STRATEGY FIX DEPLOYMENT - RESULTS");
        console.log("========================================================");
        console.log("");
        console.log("New CurveStrategy:   ", newCurveStrategy);
        console.log("New BalancerStrategy:", newBalancerStrategy);
        console.log("");
        console.log("Old CurveStrategy:   ", CurveStrategyAddresses.STRATEGY);
        console.log("Old BalancerStrategy:", BalancerStrategyAddresses.STRATEGY);
        console.log("");
        console.log("========================================================");
        console.log("NEXT STEPS:");
        console.log("========================================================");
        console.log("");
        console.log("1. Update packages/address-book with new addresses");
        console.log("2. Run GenerateStrategyUpgradeTimelockData.s.sol");
        console.log("3. Schedule timelock transaction (proposer)");
        console.log("4. Wait for delay period");
        console.log("5. Execute timelock transaction (executor)");
        console.log("6. Enable new strategies as modules on Gateways");
        console.log("");
        console.log("========================================================");
    }
}
