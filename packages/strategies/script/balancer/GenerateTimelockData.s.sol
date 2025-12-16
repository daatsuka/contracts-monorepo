// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {BalancerLocker} from "@address-book/src/BalancerEthereum.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";

import {ProtocolController} from "src/ProtocolController.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

/// @title GenerateTimelockData
/// @notice Generates timelock transaction data for Balancer protocol registration.
/// @dev Run after deploying contracts with DeployEthereum.s.sol
contract GenerateTimelockData is Script {
    bytes4 internal constant PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    // Deployed contract addresses - UPDATE THESE AFTER DEPLOYMENT
    address public constant STRATEGY = address(0); // TODO: Set after deployment
    address public constant FACTORY = address(0); // TODO: Set after deployment
    address public constant ALLOCATOR = address(0); // TODO: Set after deployment
    address public constant ACCOUNTANT = address(0); // TODO: Set after deployment
    address public constant GATEWAY = address(0); // TODO: Set after deployment
    address public constant SIDECAR_FACTORY = address(0); // TODO: Set after deployment

    // Existing infrastructure
    address public constant PROTOCOL_CONTROLLER = CurveStrategy.PROTOCOL_CONTROLLER;
    address public constant PROTOCOL_TIMELOCK = CurveStrategy.PROTOCOL_TIMELOCK;
    address public constant LOCKER = BalancerLocker.LOCKER;
    address public constant FEE_RECEIVER = DAO.TREASURY;

    function run() public view {
        // Validate addresses are set
        require(STRATEGY != address(0), "STRATEGY not set");
        require(FACTORY != address(0), "FACTORY not set");
        require(ALLOCATOR != address(0), "ALLOCATOR not set");
        require(ACCOUNTANT != address(0), "ACCOUNTANT not set");
        require(GATEWAY != address(0), "GATEWAY not set");
        require(SIDECAR_FACTORY != address(0), "SIDECAR_FACTORY not set");

        // Build batch arrays
        uint256 numCalls = 9;
        address[] memory targets = new address[](numCalls);
        uint256[] memory values = new uint256[](numCalls);
        bytes[] memory payloads = new bytes[](numCalls);

        // All calls target ProtocolController
        for (uint256 i = 0; i < numCalls; i++) {
            targets[i] = PROTOCOL_CONTROLLER;
            values[i] = 0;
        }

        // 1. setFeeReceiver
        payloads[0] = abi.encodeWithSelector(
            ProtocolController.setFeeReceiver.selector,
            PROTOCOL_ID,
            FEE_RECEIVER
        );

        // 2. setAccountant
        payloads[1] = abi.encodeWithSelector(
            ProtocolController.setAccountant.selector,
            PROTOCOL_ID,
            ACCOUNTANT
        );

        // 3. setStrategy
        payloads[2] = abi.encodeWithSelector(
            ProtocolController.setStrategy.selector,
            PROTOCOL_ID,
            STRATEGY
        );

        // 4. setFactory
        payloads[3] = abi.encodeWithSelector(
            ProtocolController.setFactory.selector,
            PROTOCOL_ID,
            FACTORY
        );

        // 5. setAllocator
        payloads[4] = abi.encodeWithSelector(
            ProtocolController.setAllocator.selector,
            PROTOCOL_ID,
            ALLOCATOR
        );

        // 6. setLocker
        payloads[5] = abi.encodeWithSelector(
            ProtocolController.setLocker.selector,
            PROTOCOL_ID,
            LOCKER
        );

        // 7. setGateway
        payloads[6] = abi.encodeWithSelector(
            ProtocolController.setGateway.selector,
            PROTOCOL_ID,
            GATEWAY
        );

        // 8. setRegistrar (factory)
        payloads[7] = abi.encodeWithSelector(
            ProtocolController.setRegistrar.selector,
            FACTORY,
            true
        );

        // 9. setRegistrar (sidecarFactory)
        payloads[8] = abi.encodeWithSelector(
            ProtocolController.setRegistrar.selector,
            SIDECAR_FACTORY,
            true
        );

        // Generate unique salt
        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256(abi.encodePacked("BALANCER_REGISTRATION_V1"));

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
        console.log("BALANCER PROTOCOL REGISTRATION - TIMELOCK DATA");
        console.log("==============================================");
        console.log("");
        console.log("Protocol ID:", vm.toString(PROTOCOL_ID));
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
        
        string[9] memory callNames = [
            "setFeeReceiver",
            "setAccountant", 
            "setStrategy",
            "setFactory",
            "setAllocator",
            "setLocker",
            "setGateway",
            "setRegistrar(factory)",
            "setRegistrar(sidecarFactory)"
        ];

        for (uint256 i = 0; i < numCalls; i++) {
            console.log("");
            console.log(string.concat("[", vm.toString(i + 1), "] ", callNames[i]));
            console.log("Target:", targets[i]);
            console.log("Payload:");
            console.logBytes(payloads[i]);
        }
    }
}
