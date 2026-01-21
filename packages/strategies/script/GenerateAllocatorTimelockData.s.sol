// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";
import {ProtocolController} from "src/ProtocolController.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

/// @title GenerateAllocatorTimelockData
/// @notice Generates timelock transaction data for updating OnlyBoostAllocator for Curve and Balancer.
/// @dev Run after deploying the new OnlyBoostAllocator contracts.
///
/// Usage:
///   forge script script/GenerateAllocatorTimelockData.s.sol \
///     --sig "run(address,address)" \
///     <NEW_CURVE_ALLOCATOR> <NEW_BALANCER_ALLOCATOR>
contract GenerateAllocatorTimelockData is Script {
    bytes4 internal constant CURVE_PROTOCOL_ID = bytes4(keccak256("CURVE"));
    bytes4 internal constant BALANCER_PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    // Existing infrastructure (shared)
    address public constant PROTOCOL_CONTROLLER = CurveStrategy.PROTOCOL_CONTROLLER;
    address public constant PROTOCOL_TIMELOCK = CurveStrategy.PROTOCOL_TIMELOCK;

    function run(address newCurveAllocator, address newBalancerAllocator) public view {
        // Build batch arrays
        uint256 numCalls = 2;
        address[] memory targets = new address[](numCalls);
        uint256[] memory values = new uint256[](numCalls);
        bytes[] memory payloads = new bytes[](numCalls);

        // All calls target ProtocolController
        for (uint256 i = 0; i < numCalls; i++) {
            targets[i] = PROTOCOL_CONTROLLER;
            values[i] = 0;
        }

        // 1. setAllocator for CURVE
        payloads[0] = abi.encodeWithSelector(
            ProtocolController.setAllocator.selector,
            CURVE_PROTOCOL_ID,
            newCurveAllocator
        );

        // 2. setAllocator for BALANCER
        payloads[1] = abi.encodeWithSelector(
            ProtocolController.setAllocator.selector,
            BALANCER_PROTOCOL_ID,
            newBalancerAllocator
        );

        // Generate unique salt
        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256(abi.encodePacked("ALLOCATOR_UPDATE_V2_GAUGE_CONTROLLER"));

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
        console.log("ALLOCATOR UPDATE - TIMELOCK DATA");
        console.log("==============================================");
        console.log("");
        console.log("New Curve Allocator:", newCurveAllocator);
        console.log("New Balancer Allocator:", newBalancerAllocator);
        console.log("Min Delay:", minDelay, "seconds");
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

        string[2] memory callNames = [
            "setAllocator(CURVE)",
            "setAllocator(BALANCER)"
        ];

        for (uint256 i = 0; i < numCalls; i++) {
            console.log("");
            console.log(string.concat("[", vm.toString(i + 1), "] ", callNames[i]));
            console.log("Target:", targets[i]);
            console.log("Payload:");
            console.logBytes(payloads[i]);
        }
    }

    /// @notice Generate calldata for a single protocol allocator update
    function runSingle(bytes4 protocolId, address newAllocator, string memory saltSuffix) public view {
        // Build arrays
        address[] memory targets = new address[](1);
        uint256[] memory values = new uint256[](1);
        bytes[] memory payloads = new bytes[](1);

        targets[0] = PROTOCOL_CONTROLLER;
        values[0] = 0;
        payloads[0] = abi.encodeWithSelector(
            ProtocolController.setAllocator.selector,
            protocolId,
            newAllocator
        );

        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256(abi.encodePacked(saltSuffix));
        uint256 minDelay = ProtocolTimelock(payable(PROTOCOL_TIMELOCK)).getMinDelay();

        bytes memory scheduleBatchData = abi.encodeWithSelector(
            TimelockController.scheduleBatch.selector,
            targets,
            values,
            payloads,
            predecessor,
            salt,
            minDelay
        );

        bytes memory executeBatchData = abi.encodeWithSelector(
            TimelockController.executeBatch.selector,
            targets,
            values,
            payloads,
            predecessor,
            salt
        );

        console.log("==============================================");
        console.log("SINGLE ALLOCATOR UPDATE - TIMELOCK DATA");
        console.log("==============================================");
        console.log("");
        console.log("Protocol ID:", vm.toString(protocolId));
        console.log("New Allocator:", newAllocator);
        console.log("Min Delay:", minDelay, "seconds");
        console.log("");
        console.log("--- SCHEDULE ---");
        console.log("To:", PROTOCOL_TIMELOCK);
        console.log("Data:");
        console.logBytes(scheduleBatchData);
        console.log("");
        console.log("--- EXECUTE (after delay) ---");
        console.log("To:", PROTOCOL_TIMELOCK);
        console.log("Data:");
        console.logBytes(executeBatchData);
    }

    /// @notice Shorthand for Curve allocator only
    function runCurve(address newCurveAllocator) external view {
        runSingle(CURVE_PROTOCOL_ID, newCurveAllocator, "CURVE_ALLOCATOR_UPDATE_V2");
    }

    /// @notice Shorthand for Balancer allocator only
    function runBalancer(address newBalancerAllocator) external view {
        runSingle(BALANCER_PROTOCOL_ID, newBalancerAllocator, "BALANCER_ALLOCATOR_UPDATE_V2");
    }
}
