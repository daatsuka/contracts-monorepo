// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {ProtocolController} from "src/ProtocolController.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

/// @title GenerateTimelockData
/// @notice Generates timelock transaction data for registering Balancer L2 protocol components
///         in a shared ProtocolController (Arbitrum, Base).
/// @dev Run after deploying Balancer L2 contracts via BaseBalancerDeploy.
///      Deployed addresses are logged by _logDeployedAddresses() in BaseBalancerDeploy.
///
/// For chains with existing ProtocolTimelock (Arbitrum, Base):
///   forge script script/balancer/GenerateTimelockData.s.sol \
///     --sig "run(address,address,address,address,address,address,address,address,address)" \
///     <PROTOCOL_CONTROLLER> <PROTOCOL_TIMELOCK> <STRATEGY> <FACTORY> <ALLOCATOR> \
///     <ACCOUNTANT> <GATEWAY> <FEE_RECEIVER> <SIDECAR_FACTORY> \
///     --rpc-url <RPC_URL>
///
/// For Gnosis (fresh ProtocolController, admin-owned, no timelock):
///   forge script script/balancer/GenerateTimelockData.s.sol \
///     --sig "runDirect(address,address,address,address,address,address,address,address)" \
///     <PROTOCOL_CONTROLLER> <STRATEGY> <FACTORY> <ALLOCATOR> \
///     <ACCOUNTANT> <GATEWAY> <FEE_RECEIVER> <SIDECAR_FACTORY> \
///     --rpc-url <RPC_URL> --broadcast
contract GenerateTimelockData is Script {
    bytes4 internal constant BALANCER_PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    /// @notice Generate timelock batch data for Balancer L2 full registration.
    /// @dev Produces scheduleBatch + executeBatch calldata for the ProtocolTimelock.
    ///      The batch registers all Balancer protocol components in one atomic operation.
    function run(
        address protocolController,
        address protocolTimelock,
        address strategy,
        address factory,
        address allocator,
        address accountant,
        address gateway,
        address feeReceiver,
        address sidecarFactory
    ) public view {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) =
            _buildBatch(protocolController, strategy, factory, allocator, accountant, gateway, feeReceiver, sidecarFactory);

        _generateAndLog(protocolController, protocolTimelock, targets, values, payloads);
    }

    /// @notice Direct registration for chains without ProtocolTimelock (e.g., Gnosis).
    /// @dev Calls ProtocolController directly. Must be run by the controller owner.
    function runDirect(
        address protocolController,
        address strategy,
        address factory,
        address allocator,
        address accountant,
        address gateway,
        address feeReceiver,
        address sidecarFactory
    ) public {
        vm.startBroadcast();

        ProtocolController pc = ProtocolController(protocolController);

        pc.setAccountant(BALANCER_PROTOCOL_ID, accountant);
        pc.setStrategy(BALANCER_PROTOCOL_ID, strategy);
        pc.setFactory(BALANCER_PROTOCOL_ID, factory);
        pc.setAllocator(BALANCER_PROTOCOL_ID, allocator);
        pc.setLocker(BALANCER_PROTOCOL_ID, gateway); // gateway acts as locker on L2
        pc.setGateway(BALANCER_PROTOCOL_ID, gateway);
        pc.setFeeReceiver(BALANCER_PROTOCOL_ID, feeReceiver);
        pc.setRegistrar(factory, true);
        pc.setRegistrar(sidecarFactory, true);

        vm.stopBroadcast();

        console.log("==============================================");
        console.log("BALANCER L2 REGISTRATION - DIRECT (NO TIMELOCK)");
        console.log("==============================================");
        console.log("");
        console.log("ProtocolController:", protocolController);
        console.log("Registration complete (9 calls executed).");
    }

    // ──────────────────────────────────────────────
    // Internal
    // ──────────────────────────────────────────────

    function _buildBatch(
        address protocolController,
        address strategy,
        address factory,
        address allocator,
        address accountant,
        address gateway,
        address feeReceiver,
        address sidecarFactory
    )
        internal
        pure
        returns (address[] memory targets, uint256[] memory values, bytes[] memory payloads)
    {
        uint256 numCalls = 9;
        targets = new address[](numCalls);
        values = new uint256[](numCalls);
        payloads = new bytes[](numCalls);

        for (uint256 i = 0; i < numCalls; i++) {
            targets[i] = protocolController;
        }

        // 1. setAccountant (immutable — must not have been set before)
        payloads[0] = abi.encodeWithSelector(
            ProtocolController.setAccountant.selector, BALANCER_PROTOCOL_ID, accountant
        );

        // 2. setStrategy
        payloads[1] =
            abi.encodeWithSelector(ProtocolController.setStrategy.selector, BALANCER_PROTOCOL_ID, strategy);

        // 3. setFactory
        payloads[2] =
            abi.encodeWithSelector(ProtocolController.setFactory.selector, BALANCER_PROTOCOL_ID, factory);

        // 4. setAllocator
        payloads[3] =
            abi.encodeWithSelector(ProtocolController.setAllocator.selector, BALANCER_PROTOCOL_ID, allocator);

        // 5. setLocker (gateway acts as locker on L2)
        payloads[4] =
            abi.encodeWithSelector(ProtocolController.setLocker.selector, BALANCER_PROTOCOL_ID, gateway);

        // 6. setGateway
        payloads[5] =
            abi.encodeWithSelector(ProtocolController.setGateway.selector, BALANCER_PROTOCOL_ID, gateway);

        // 7. setFeeReceiver
        payloads[6] = abi.encodeWithSelector(
            ProtocolController.setFeeReceiver.selector, BALANCER_PROTOCOL_ID, feeReceiver
        );

        // 8. setRegistrar(factory, true)
        payloads[7] = abi.encodeWithSelector(ProtocolController.setRegistrar.selector, factory, true);

        // 9. setRegistrar(sidecarFactory, true)
        payloads[8] = abi.encodeWithSelector(ProtocolController.setRegistrar.selector, sidecarFactory, true);
    }

    function _generateAndLog(
        address protocolController,
        address protocolTimelock,
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory payloads
    ) internal view {
        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256(abi.encodePacked("BALANCER_L2_REGISTRATION_V1"));
        uint256 minDelay = ProtocolTimelock(payable(protocolTimelock)).getMinDelay();

        bytes memory scheduleBatchData = abi.encodeWithSelector(
            TimelockController.scheduleBatch.selector, targets, values, payloads, predecessor, salt, minDelay
        );

        bytes memory executeBatchData = abi.encodeWithSelector(
            TimelockController.executeBatch.selector, targets, values, payloads, predecessor, salt
        );

        console.log("==============================================");
        console.log("BALANCER L2 REGISTRATION - TIMELOCK DATA");
        console.log("==============================================");
        console.log("");
        console.log("ProtocolController:", protocolController);
        console.log("ProtocolTimelock:", protocolTimelock);
        console.log("Min Delay:", minDelay, "seconds");
        console.log("Salt: BALANCER_L2_REGISTRATION_V1");
        console.log("Num Calls:", payloads.length);
        console.log("");
        console.log("--- STEP 1: SCHEDULE BATCH ---");
        console.log("");
        console.log("From: <PROPOSER_ADDRESS>");
        console.log("To:", protocolTimelock);
        console.log("Value: 0");
        console.log("Data:");
        console.logBytes(scheduleBatchData);
        console.log("");
        console.log("--- STEP 2: EXECUTE BATCH (after delay) ---");
        console.log("");
        console.log("From: <EXECUTOR_ADDRESS>");
        console.log("To:", protocolTimelock);
        console.log("Value: 0");
        console.log("Data:");
        console.logBytes(executeBatchData);
        console.log("");
        _logIndividualCalls(targets, payloads);
    }

    function _logIndividualCalls(address[] memory targets, bytes[] memory payloads) internal pure {
        console.log("==============================================");
        console.log("INDIVIDUAL CALLS (for verification)");
        console.log("==============================================");

        string[9] memory callNames = [
            "setAccountant(BALANCER)",
            "setStrategy(BALANCER)",
            "setFactory(BALANCER)",
            "setAllocator(BALANCER)",
            "setLocker(BALANCER) [gateway]",
            "setGateway(BALANCER)",
            "setFeeReceiver(BALANCER)",
            "setRegistrar(factory, true)",
            "setRegistrar(sidecarFactory, true)"
        ];

        for (uint256 i = 0; i < payloads.length; i++) {
            console.log("");
            console.log(string.concat("[", vm.toString(i + 1), "] ", callNames[i]));
            console.log("Target:", targets[i]);
            console.log("Payload:");
            console.logBytes(payloads[i]);
        }
    }
}
