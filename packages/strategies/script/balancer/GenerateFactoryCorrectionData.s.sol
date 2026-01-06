// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {BalancerStrategy} from "@address-book/src/BalancerEthereum.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";

import {ProtocolController} from "src/ProtocolController.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {CreateX} from "@shared/src/create/CreateX.sol";

/// @title GenerateFactoryCorrectionData
/// @notice Generates timelock transaction data to swap Balancer factory addresses.
/// @dev Run after deploying new factory with RedeployBalancerFactory.s.sol
///
/// Usage:
///   forge script script/balancer/GenerateFactoryCorrectionData.s.sol \
///     --rpc-url mainnet \
///     -vvv
///
/// Or with explicit new factory address:
///   forge script script/balancer/GenerateFactoryCorrectionData.s.sol \
///     --rpc-url mainnet \
///     --sig "run(address)" \
///     <NEW_FACTORY_ADDRESS> \
///     -vvv
contract GenerateFactoryCorrectionData is Script {
    bytes4 internal constant PROTOCOL_ID = bytes4(keccak256("BALANCER"));
    string internal constant BASE_SALT = "STAKEDAO.STRATEGIES";

    // Existing infrastructure
    address public constant PROTOCOL_CONTROLLER = CurveStrategy.PROTOCOL_CONTROLLER;
    address public constant PROTOCOL_TIMELOCK = CurveStrategy.PROTOCOL_TIMELOCK;
    address public constant OLD_FACTORY = BalancerStrategy.FACTORY;

    /// @notice Run script with explicit new factory address
    /// @param newFactory The deployed new factory address
    function run(address newFactory) public view {
        require(newFactory != address(0), "New factory cannot be zero");
        require(newFactory != OLD_FACTORY, "New factory must be different from old");

        _generateData(newFactory);
    }

    /// @notice Run script computing new factory address from V2 salt
    /// @dev Use this to preview expected address before deployment
    function runWithComputedAddress() public view {
        // Compute expected new factory address from V2 salt
        bytes32 salt = _getSaltV2();
        address newFactory = CreateX.computeCreate3Address(salt);

        _generateData(newFactory);
    }

    function _generateData(address newFactory) internal view {
        // Build batch arrays
        uint256 numCalls = 3;
        address[] memory targets = new address[](numCalls);
        uint256[] memory values = new uint256[](numCalls);
        bytes[] memory payloads = new bytes[](numCalls);

        // All calls target ProtocolController
        for (uint256 i = 0; i < numCalls; i++) {
            targets[i] = PROTOCOL_CONTROLLER;
            values[i] = 0;
        }

        // 1. setFactory to new factory
        payloads[0] = abi.encodeWithSelector(
            ProtocolController.setFactory.selector,
            PROTOCOL_ID,
            newFactory
        );

        // 2. setRegistrar (old factory) to false
        payloads[1] = abi.encodeWithSelector(
            ProtocolController.setRegistrar.selector,
            OLD_FACTORY,
            false
        );

        // 3. setRegistrar (new factory) to true
        payloads[2] = abi.encodeWithSelector(
            ProtocolController.setRegistrar.selector,
            newFactory,
            true
        );

        // Generate unique salt for this correction
        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256(abi.encodePacked("BALANCER_FACTORY_CORRECTION_V1"));

        // Get min delay from timelock
        uint256 minDelay = ProtocolTimelock(payable(PROTOCOL_TIMELOCK)).getMinDelay();

        // Encode scheduleBatch calldata
        bytes memory scheduleBatchData = abi.encodeWithSelector(
            TimelockController.scheduleBatch.selector,
            targets,
            values,
            payloads,
            predecessor,
            salt,
            minDelay
        );

        // Encode executeBatch calldata
        bytes memory executeBatchData = abi.encodeWithSelector(
            TimelockController.executeBatch.selector,
            targets,
            values,
            payloads,
            predecessor,
            salt
        );

        // Output results
        console.log("==============================================");
        console.log("BALANCER FACTORY CORRECTION - TIMELOCK DATA");
        console.log("==============================================");
        console.log("");
        console.log("Old Factory:", OLD_FACTORY);
        console.log("New Factory:", newFactory);
        console.log("Protocol ID:", vm.toString(PROTOCOL_ID));
        console.log("Min Delay:", minDelay, "seconds");
        console.log("");
        console.log("IMPORTANT: Before scheduling this timelock:");
        console.log("1. Verify new factory is deployed at the address shown above");
        console.log("2. Enable new factory as module on Gateway (via GOVERNANCE)");
        console.log("");
        console.log("--- STEP 1: SCHEDULE BATCH ---");
        console.log("");
        console.log("From: <PROPOSER_ADDRESS>");
        console.log("To:", PROTOCOL_TIMELOCK);
        console.log("Value: 0");
        console.log("Data:");
        console.logBytes(scheduleBatchData);
        console.log("");
        console.log("--- STEP 2: EXECUTE BATCH (after delay) ---");
        console.log("");
        console.log("From: <EXECUTOR_ADDRESS>");
        console.log("To:", PROTOCOL_TIMELOCK);
        console.log("Value: 0");
        console.log("Data:");
        console.logBytes(executeBatchData);
        console.log("");
        console.log("==============================================");
        console.log("INDIVIDUAL CALLS (for verification)");
        console.log("==============================================");

        string[3] memory callNames = [
            "setFactory(newFactory)",
            "setRegistrar(oldFactory, false)",
            "setRegistrar(newFactory, true)"
        ];

        for (uint256 i = 0; i < numCalls; i++) {
            console.log("");
            console.log(string.concat("[", vm.toString(i + 1), "] ", callNames[i]));
            console.log("Target:", targets[i]);
            console.log("Payload:");
            console.logBytes(payloads[i]);
        }
    }

    /// @notice Generates the V2 salt for CREATE3 deployment
    function _getSaltV2() internal pure returns (bytes32) {
        return keccak256(abi.encodePacked(BASE_SALT, ".", PROTOCOL_ID, ".", "BalancerFactory", ".V1.0.0.", "V2"));
    }
}
