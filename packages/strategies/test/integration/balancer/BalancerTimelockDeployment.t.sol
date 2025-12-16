// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Test.sol";

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {BalancerLocker, BalancerProtocol} from "@address-book/src/BalancerEthereum.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";

import {ProtocolController} from "src/ProtocolController.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";

import {DeployEthereum} from "script/balancer/DeployEthereum.s.sol";

/// @title BalancerTimelockDeploymentTest
/// @notice Integration test for the full Balancer deployment + timelock registration flow.
/// @dev Validates that:
///      1. Deployment script deploys contracts without ProtocolController configuration
///      2. Timelock batch scheduling and execution correctly registers the protocol
///      3. After execution, all components are properly linked in ProtocolController
contract BalancerTimelockDeploymentTest is Test {
    bytes4 internal constant PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    ProtocolController public protocolController;
    ProtocolTimelock public protocolTimelock;

    DeployEthereum public deployScript;

    address public proposer;

    function setUp() public {
        vm.createSelectFork("mainnet");

        protocolController = ProtocolController(CurveStrategy.PROTOCOL_CONTROLLER);
        protocolTimelock = ProtocolTimelock(payable(CurveStrategy.PROTOCOL_TIMELOCK));

        // GOVERNANCE is a proposer on the timelock
        proposer = CommonUniversal.GOVERNANCE;

        deployScript = new DeployEthereum();
        // Enable test mode to use prank instead of broadcast
        // Use unique salt suffix to avoid collision with existing mainnet deployments
        deployScript.setTestMode(true, "TEST");
    }

    /// @notice Test the full deployment flow: deploy -> schedule -> wait -> execute -> verify
    function test_fullDeploymentFlow() public {
        // Step 1: Deploy contracts (as deployer - handled by deployment script)
        deployScript.run();

        // Get deployed addresses
        address strategy = deployScript.strategy();
        address factory = deployScript.factory();
        address allocator = address(deployScript.allocator());
        address accountant = address(deployScript.accountant());
        address gateway = address(deployScript.gateway());
        address sidecarFactory = deployScript.sidecarFactory();

        // Verify contracts are deployed but not registered
        assertEq(protocolController.strategy(PROTOCOL_ID), address(0), "Strategy should not be registered yet");
        assertEq(protocolController.factory(PROTOCOL_ID), address(0), "Factory should not be registered yet");

        // Step 2: Build timelock batch
        uint256 numCalls = 9;
        address[] memory targets = new address[](numCalls);
        uint256[] memory values = new uint256[](numCalls);
        bytes[] memory payloads = new bytes[](numCalls);

        for (uint256 i = 0; i < numCalls; i++) {
            targets[i] = address(protocolController);
            values[i] = 0;
        }

        payloads[0] = abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, PROTOCOL_ID, DAO.TREASURY);
        payloads[1] = abi.encodeWithSelector(ProtocolController.setAccountant.selector, PROTOCOL_ID, accountant);
        payloads[2] = abi.encodeWithSelector(ProtocolController.setStrategy.selector, PROTOCOL_ID, strategy);
        payloads[3] = abi.encodeWithSelector(ProtocolController.setFactory.selector, PROTOCOL_ID, factory);
        payloads[4] = abi.encodeWithSelector(ProtocolController.setAllocator.selector, PROTOCOL_ID, allocator);
        payloads[5] = abi.encodeWithSelector(ProtocolController.setLocker.selector, PROTOCOL_ID, BalancerLocker.LOCKER);
        payloads[6] = abi.encodeWithSelector(ProtocolController.setGateway.selector, PROTOCOL_ID, gateway);
        payloads[7] = abi.encodeWithSelector(ProtocolController.setRegistrar.selector, factory, true);
        payloads[8] = abi.encodeWithSelector(ProtocolController.setRegistrar.selector, sidecarFactory, true);

        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256(abi.encodePacked("BALANCER_REGISTRATION_V1"));
        uint256 minDelay = protocolTimelock.getMinDelay();

        // Step 3: Schedule batch (as proposer)
        vm.prank(proposer);
        protocolTimelock.scheduleBatch(targets, values, payloads, predecessor, salt, minDelay);

        // Step 4: Wait for delay
        vm.warp(block.timestamp + minDelay);

        // Step 5: Execute batch (GOVERNANCE has EXECUTOR_ROLE)
        vm.prank(proposer);
        protocolTimelock.executeBatch(targets, values, payloads, predecessor, salt);

        // Step 6: Verify registration
        assertEq(protocolController.strategy(PROTOCOL_ID), strategy, "Strategy not registered correctly");
        assertEq(protocolController.factory(PROTOCOL_ID), factory, "Factory not registered correctly");
        assertEq(protocolController.allocator(PROTOCOL_ID), allocator, "Allocator not registered correctly");
        assertEq(protocolController.accountant(PROTOCOL_ID), accountant, "Accountant not registered correctly");
        assertEq(protocolController.locker(PROTOCOL_ID), BalancerLocker.LOCKER, "Locker not registered correctly");
        assertEq(protocolController.gateway(PROTOCOL_ID), gateway, "Gateway not registered correctly");
        assertEq(protocolController.feeReceiver(PROTOCOL_ID), DAO.TREASURY, "FeeReceiver not registered correctly");
        assertTrue(protocolController.registrar(factory), "Factory not set as registrar");
        assertTrue(protocolController.registrar(sidecarFactory), "SidecarFactory not set as registrar");
    }

    /// @notice Test that deployment succeeds but protocol is not functional until timelock executes
    function test_deploymentFailsAtomically_ifTimelockNotExecuted() public {
        // Deploy contracts (as deployer - handled by deployment script)
        deployScript.run();

        // Verify contracts exist but protocol is not functional
        // (no strategy registered means deposits would fail)
        assertEq(protocolController.strategy(PROTOCOL_ID), address(0), "Strategy should not be registered");
        
        // Factory exists but can't create vaults without being registered
        address factory = deployScript.factory();
        assertTrue(factory != address(0), "Factory should be deployed");
        assertFalse(protocolController.registrar(factory), "Factory should not be a registrar");
    }

    /// @notice Test that only proposer can schedule the batch
    function test_onlyProposerCanSchedule() public {
        // Deploy contracts first (as deployer - handled by deployment script)
        deployScript.run();

        // Build minimal batch
        address[] memory targets = new address[](1);
        uint256[] memory values = new uint256[](1);
        bytes[] memory payloads = new bytes[](1);

        targets[0] = address(protocolController);
        values[0] = 0;
        payloads[0] = abi.encodeWithSelector(
            ProtocolController.setStrategy.selector, 
            PROTOCOL_ID, 
            deployScript.strategy()
        );

        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256("TEST_SALT");
        uint256 minDelay = protocolTimelock.getMinDelay();

        // Random address should fail
        address randomUser = address(0xdead);
        vm.prank(randomUser);
        vm.expectRevert();
        protocolTimelock.scheduleBatch(targets, values, payloads, predecessor, salt, minDelay);
    }

    /// @notice Test that execution before delay fails
    function test_executionFailsBeforeDelay() public {
        // Deploy contracts (as deployer - handled by deployment script)
        deployScript.run();

        // Build minimal batch
        address[] memory targets = new address[](1);
        uint256[] memory values = new uint256[](1);
        bytes[] memory payloads = new bytes[](1);

        targets[0] = address(protocolController);
        values[0] = 0;
        payloads[0] = abi.encodeWithSelector(
            ProtocolController.setStrategy.selector,
            PROTOCOL_ID,
            deployScript.strategy()
        );

        bytes32 predecessor = bytes32(0);
        bytes32 salt = keccak256("TEST_SALT_2");
        uint256 minDelay = protocolTimelock.getMinDelay();

        // Schedule
        vm.prank(proposer);
        protocolTimelock.scheduleBatch(targets, values, payloads, predecessor, salt, minDelay);

        // Try to execute immediately (should fail)
        vm.expectRevert();
        protocolTimelock.executeBatch(targets, values, payloads, predecessor, salt);
    }
}
