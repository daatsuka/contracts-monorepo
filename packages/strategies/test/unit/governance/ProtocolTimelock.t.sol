// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "forge-std/src/Test.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";
import {ProtocolController} from "src/ProtocolController.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

contract MockController {
    bool public pauseCalled;
    bool public unpauseCalled;
    bool public shutdownCalled;

    function pause(bytes4) external {
        pauseCalled = true;
    }

    function unpause(bytes4) external {
        unpauseCalled = true;
    }

    function shutdown(address) external {
        shutdownCalled = true;
    }
}

contract ProtocolTimelockTest is Test {
    ProtocolTimelock public timelock;
    ProtocolController public protocolController;

    address public admin = makeAddr("admin");
    address public proposer = makeAddr("proposer");
    address public executor = makeAddr("executor");
    address public guardian1 = makeAddr("guardian1");
    address public guardian2 = makeAddr("guardian2");
    address public externalMonitor = makeAddr("externalMonitor");
    address public user = makeAddr("user");

    uint256 public constant MIN_DELAY = 2 days;
    bytes4 public constant PROTOCOL_ID = bytes4(keccak256("TEST_PROTOCOL"));

    event GuardianAdded(address indexed guardian);
    event GuardianRemoved(address indexed guardian);
    event EmergencyActionExecuted(address indexed target, bytes data);

    function setUp() public {
        vm.startPrank(admin);

        protocolController = new ProtocolController(admin);

        address[] memory proposers = new address[](1);
        proposers[0] = proposer;

        address[] memory executors = new address[](1);
        executors[0] = executor;

        // Transfer ownership to the future timelock address before deploying the timelock
        // Calculate the timelock address that will be deployed next
        address predictedTimelockAddress = vm.computeCreateAddress(admin, vm.getNonce(admin));
        protocolController.transferOwnership(predictedTimelockAddress);

        // Deploy timelock - it will accept ownership in the constructor
        timelock = new ProtocolTimelock(MIN_DELAY, proposers, executors, admin, address(protocolController));

        timelock.initialize();

        vm.stopPrank();
    }

    function test_Deployment() public view {
        assertEq(timelock.getMinDelay(), MIN_DELAY);
        assertTrue(timelock.hasRole(timelock.PROPOSER_ROLE(), proposer));
        assertTrue(timelock.hasRole(timelock.EXECUTOR_ROLE(), executor));
        assertTrue(timelock.hasRole(timelock.DEFAULT_ADMIN_ROLE(), admin));
    }

    function test_AddGuardian() public {
        vm.expectEmit(true, true, true, true);
        emit GuardianAdded(guardian1);

        vm.prank(admin);
        timelock.addGuardian(guardian1);

        assertTrue(timelock.isGuardian(guardian1));
        assertTrue(timelock.hasRole(timelock.GUARDIAN_ROLE(), guardian1));
    }

    function test_AddGuardian_RevertWhen_NotAdmin() public {
        vm.expectRevert();
        vm.prank(user);
        timelock.addGuardian(guardian1);
    }

    function test_AddGuardian_RevertWhen_ZeroAddress() public {
        vm.expectRevert(abi.encodeWithSelector(ProtocolTimelock.ZeroAddress.selector));
        vm.prank(admin);
        timelock.addGuardian(address(0));
    }

    function test_RemoveGuardian() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        vm.expectEmit(true, true, true, true);
        emit GuardianRemoved(guardian1);

        vm.prank(admin);
        timelock.removeGuardian(guardian1);

        assertFalse(timelock.isGuardian(guardian1));
        assertFalse(timelock.hasRole(timelock.GUARDIAN_ROLE(), guardian1));
    }

    function test_RemoveGuardian_RevertWhen_NotAdmin() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        vm.expectRevert();
        vm.prank(user);
        timelock.removeGuardian(guardian1);
    }

    function test_MultipleGuardians() public {
        vm.startPrank(admin);
        timelock.addGuardian(guardian1);
        timelock.addGuardian(guardian2);
        vm.stopPrank();

        // Set locker for the protocol
        address mockLocker = makeAddr("mockLocker");
        vm.prank(address(timelock));
        protocolController.setLocker(PROTOCOL_ID, mockLocker);

        assertTrue(timelock.isGuardian(guardian1));
        assertTrue(timelock.isGuardian(guardian2));

        vm.prank(guardian1);
        timelock.pause(PROTOCOL_ID);

        vm.prank(guardian2);
        timelock.unpause(PROTOCOL_ID);
    }

    function test_GuardianRoleManagement_ThroughTimelock() public {
        address newGuardian = makeAddr("newGuardian");

        assertFalse(timelock.isGuardian(newGuardian));

        address target = address(timelock);
        uint256 value = 0;
        bytes memory data = abi.encodeWithSelector(ProtocolTimelock.addGuardian.selector, newGuardian);
        bytes32 predecessor = bytes32(0);
        bytes32 salt = bytes32(uint256(100));

        vm.prank(proposer);
        timelock.schedule(target, value, data, predecessor, salt, MIN_DELAY);

        vm.warp(block.timestamp + MIN_DELAY);

        vm.prank(executor);
        timelock.execute(target, value, data, predecessor, salt);

        assertTrue(timelock.isGuardian(newGuardian));
    }

    function test_Pause() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        // Set locker for the protocol
        address mockLocker = makeAddr("mockLocker");
        vm.prank(address(timelock));
        protocolController.setLocker(PROTOCOL_ID, mockLocker);

        assertFalse(protocolController.isPaused(PROTOCOL_ID));

        vm.prank(guardian1);
        timelock.pause(PROTOCOL_ID);

        assertTrue(protocolController.isPaused(PROTOCOL_ID));
    }

    function test_Pause_RevertWhen_WrongProtocolId() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        bytes4 nonExistentProtocol = bytes4(keccak256("NON_EXISTENT"));

        vm.expectRevert(abi.encodeWithSelector(ProtocolTimelock.WrongProtocolId.selector));
        vm.prank(guardian1);
        timelock.pause(nonExistentProtocol);
    }

    function test_Pause_RevertWhen_NotGuardian() public {
        bytes32 guardianRole = timelock.GUARDIAN_ROLE();
        vm.expectRevert(
            abi.encodeWithSelector(
                bytes4(keccak256("AccessControlUnauthorizedAccount(address,bytes32)")), user, guardianRole
            )
        );
        vm.prank(user);
        timelock.pause(PROTOCOL_ID);
    }

    function test_Unpause() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        // Set locker for the protocol
        address mockLocker = makeAddr("mockLocker");
        vm.prank(address(timelock));
        protocolController.setLocker(PROTOCOL_ID, mockLocker);

        vm.prank(guardian1);
        timelock.pause(PROTOCOL_ID);
        assertTrue(protocolController.isPaused(PROTOCOL_ID));

        vm.prank(guardian1);
        timelock.unpause(PROTOCOL_ID);
        assertFalse(protocolController.isPaused(PROTOCOL_ID));
    }

    function test_Unpause_RevertWhen_NotGuardian() public {
        bytes32 guardianRole = timelock.GUARDIAN_ROLE();
        vm.expectRevert(
            abi.encodeWithSelector(
                bytes4(keccak256("AccessControlUnauthorizedAccount(address,bytes32)")), user, guardianRole
            )
        );
        vm.prank(user);
        timelock.unpause(PROTOCOL_ID);
    }

    function test_Shutdown() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        address gauge = makeAddr("gauge");
        address vault = makeAddr("vault");
        address asset = makeAddr("asset");
        address rewardReceiver = makeAddr("rewardReceiver");
        address strategy = makeAddr("strategy");

        vm.prank(address(timelock));
        protocolController.setRegistrar(admin, true);

        vm.prank(address(timelock));
        protocolController.setStrategy(PROTOCOL_ID, strategy);

        vm.prank(admin);
        protocolController.registerVault(gauge, vault, asset, rewardReceiver, PROTOCOL_ID);

        vm.mockCall(strategy, abi.encodeWithSignature("shutdown(address)", gauge), abi.encode(uint256(0)));

        vm.prank(guardian1);
        timelock.shutdown(gauge);

        assertTrue(protocolController.isShutdown(gauge));
    }

    function test_Shutdown_RevertWhen_NotGuardian() public {
        address gauge = makeAddr("gauge");

        bytes32 guardianRole = timelock.GUARDIAN_ROLE();
        vm.expectRevert(
            abi.encodeWithSelector(
                bytes4(keccak256("AccessControlUnauthorizedAccount(address,bytes32)")), user, guardianRole
            )
        );
        vm.prank(user);
        timelock.shutdown(gauge);
    }

    function test_Shutdown_RevertWhen_ZeroAddress() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        vm.expectRevert(abi.encodeWithSelector(ProtocolTimelock.ZeroAddress.selector));
        vm.prank(guardian1);
        timelock.shutdown(address(0));
    }

    function test_Unshutdown() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        address gauge = makeAddr("gauge");
        address vault = makeAddr("vault");
        address asset = makeAddr("asset");
        address rewardReceiver = makeAddr("rewardReceiver");
        address strategy = makeAddr("strategy");

        vm.prank(address(timelock));
        protocolController.setRegistrar(admin, true);

        vm.prank(address(timelock));
        protocolController.setStrategy(PROTOCOL_ID, strategy);

        vm.prank(admin);
        protocolController.registerVault(gauge, vault, asset, rewardReceiver, PROTOCOL_ID);

        vm.mockCall(strategy, abi.encodeWithSignature("shutdown(address)", gauge), abi.encode(uint256(0)));
        vm.mockCall(vault, abi.encodeWithSignature("resumeVault()"), abi.encode());

        vm.prank(guardian1);
        timelock.shutdown(gauge);
        assertTrue(protocolController.isShutdown(gauge));

        vm.prank(guardian1);
        timelock.unshutdown(gauge);
        assertFalse(protocolController.isShutdown(gauge));
    }

    function test_Unshutdown_RevertWhen_NotGuardian() public {
        address gauge = makeAddr("gauge");

        bytes32 guardianRole = timelock.GUARDIAN_ROLE();
        vm.expectRevert(
            abi.encodeWithSelector(
                bytes4(keccak256("AccessControlUnauthorizedAccount(address,bytes32)")), user, guardianRole
            )
        );
        vm.prank(user);
        timelock.unshutdown(gauge);
    }

    function test_Unshutdown_RevertWhen_ZeroAddress() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        vm.expectRevert(abi.encodeWithSelector(ProtocolTimelock.ZeroAddress.selector));
        vm.prank(guardian1);
        timelock.unshutdown(address(0));
    }

    function test_GuardianCanCallAllEmergencyFunctions() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        // Set locker for the protocol
        address mockLocker = makeAddr("mockLocker");
        vm.prank(address(timelock));
        protocolController.setLocker(PROTOCOL_ID, mockLocker);

        vm.prank(guardian1);
        timelock.pause(PROTOCOL_ID);
        assertTrue(protocolController.isPaused(PROTOCOL_ID));

        vm.prank(guardian1);
        timelock.unpause(PROTOCOL_ID);
        assertFalse(protocolController.isPaused(PROTOCOL_ID));
    }

    function test_TimelockStandardOperation() public {
        address target = address(protocolController);
        uint256 value = 0;
        bytes memory data = abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, PROTOCOL_ID, user);
        bytes32 predecessor = bytes32(0);
        bytes32 salt = bytes32(uint256(1));

        bytes32 operationId = timelock.hashOperation(target, value, data, predecessor, salt);

        vm.prank(proposer);
        timelock.schedule(target, value, data, predecessor, salt, MIN_DELAY);

        assertEq(uint256(timelock.getOperationState(operationId)), uint256(TimelockController.OperationState.Waiting));

        vm.warp(block.timestamp + MIN_DELAY);

        assertEq(uint256(timelock.getOperationState(operationId)), uint256(TimelockController.OperationState.Ready));

        vm.prank(executor);
        timelock.execute(target, value, data, predecessor, salt);

        assertEq(uint256(timelock.getOperationState(operationId)), uint256(TimelockController.OperationState.Done));
        assertEq(protocolController.feeReceiver(PROTOCOL_ID), user);
    }

    function test_CancelOperation() public {
        address target = address(protocolController);
        uint256 value = 0;
        bytes memory data = abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, PROTOCOL_ID, user);
        bytes32 predecessor = bytes32(0);
        bytes32 salt = bytes32(uint256(1));

        bytes32 operationId = timelock.hashOperation(target, value, data, predecessor, salt);

        vm.prank(proposer);
        timelock.schedule(target, value, data, predecessor, salt, MIN_DELAY);

        vm.prank(proposer);
        timelock.cancel(operationId);

        assertEq(uint256(timelock.getOperationState(operationId)), uint256(TimelockController.OperationState.Unset));
    }

    function test_UpdateMinDelay() public {
        uint256 newDelay = 3 days;

        address target = address(timelock);
        uint256 value = 0;
        bytes memory data = abi.encodeWithSelector(timelock.updateDelay.selector, newDelay);
        bytes32 predecessor = bytes32(0);
        bytes32 salt = bytes32(uint256(200));

        vm.prank(proposer);
        timelock.schedule(target, value, data, predecessor, salt, MIN_DELAY);

        vm.warp(block.timestamp + MIN_DELAY);

        vm.prank(executor);
        timelock.execute(target, value, data, predecessor, salt);

        assertEq(timelock.getMinDelay(), newDelay);
    }

    function test_ProtocolControllerOwnership() public {
        assertEq(protocolController.owner(), address(timelock));

        vm.prank(user);
        vm.expectRevert();
        protocolController.setFeeReceiver(PROTOCOL_ID, user);

        address target = address(protocolController);
        uint256 value = 0;
        bytes memory data = abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, PROTOCOL_ID, user);
        bytes32 predecessor = bytes32(0);
        bytes32 salt = bytes32(uint256(2));

        vm.prank(proposer);
        timelock.schedule(target, value, data, predecessor, salt, MIN_DELAY);

        vm.warp(block.timestamp + MIN_DELAY);

        vm.prank(executor);
        timelock.execute(target, value, data, predecessor, salt);

        assertEq(protocolController.feeReceiver(PROTOCOL_ID), user);
    }

    function test_BatchOperations() public {
        address feeReceiver1 = makeAddr("feeReceiver1");
        address feeReceiver2 = makeAddr("feeReceiver2");
        bytes4 protocolId2 = bytes4(keccak256("BALANCER"));

        address[] memory targets = new address[](2);
        targets[0] = address(protocolController);
        targets[1] = address(protocolController);

        uint256[] memory values = new uint256[](2);
        values[0] = 0;
        values[1] = 0;

        bytes[] memory payloads = new bytes[](2);
        payloads[0] = abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, PROTOCOL_ID, feeReceiver1);
        payloads[1] = abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, protocolId2, feeReceiver2);

        bytes32 predecessor = bytes32(0);
        bytes32 salt = bytes32(uint256(300));

        vm.prank(proposer);
        timelock.scheduleBatch(targets, values, payloads, predecessor, salt, MIN_DELAY);

        vm.warp(block.timestamp + MIN_DELAY);

        vm.prank(executor);
        timelock.executeBatch(targets, values, payloads, predecessor, salt);

        assertEq(protocolController.feeReceiver(PROTOCOL_ID), feeReceiver1);
        assertEq(protocolController.feeReceiver(protocolId2), feeReceiver2);
    }

    function test_MultipleConcurrentOperations() public {
        address feeReceiver1 = makeAddr("feeReceiver1");
        address feeReceiver2 = makeAddr("feeReceiver2");

        address target = address(protocolController);
        uint256 value = 0;

        bytes memory data1 =
            abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, PROTOCOL_ID, feeReceiver1);
        bytes32 salt1 = bytes32(uint256(400));

        bytes memory data2 =
            abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, PROTOCOL_ID, feeReceiver2);
        bytes32 salt2 = bytes32(uint256(401));

        vm.startPrank(proposer);
        timelock.schedule(target, value, data1, bytes32(0), salt1, MIN_DELAY);
        timelock.schedule(target, value, data2, bytes32(0), salt2, MIN_DELAY);
        vm.stopPrank();

        vm.warp(block.timestamp + MIN_DELAY);

        vm.startPrank(executor);
        timelock.execute(target, value, data1, bytes32(0), salt1);
        assertEq(protocolController.feeReceiver(PROTOCOL_ID), feeReceiver1);

        timelock.execute(target, value, data2, bytes32(0), salt2);
        assertEq(protocolController.feeReceiver(PROTOCOL_ID), feeReceiver2);
        vm.stopPrank();
    }

    function test_GuardianCannotBypassTimelock() public {
        address target = address(protocolController);
        uint256 value = 0;
        bytes memory data =
            abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, PROTOCOL_ID, makeAddr("attacker"));
        bytes32 predecessor = bytes32(0);
        bytes32 salt = bytes32(uint256(500));

        vm.prank(admin);
        timelock.addGuardian(guardian1);

        vm.expectRevert();
        vm.prank(guardian1);
        timelock.schedule(target, value, data, predecessor, salt, MIN_DELAY);

        vm.expectRevert();
        vm.prank(guardian1);
        timelock.execute(target, value, data, predecessor, salt);
    }

    function test_CompleteGovernanceWorkflow() public {
        address newFeeReceiver = makeAddr("newFeeReceiver");

        address target = address(protocolController);
        uint256 value = 0;
        bytes memory data =
            abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, PROTOCOL_ID, newFeeReceiver);
        bytes32 predecessor = bytes32(0);
        bytes32 salt = bytes32(uint256(600));

        vm.prank(proposer);
        timelock.schedule(target, value, data, predecessor, salt, MIN_DELAY);

        vm.warp(block.timestamp + MIN_DELAY);

        vm.prank(executor);
        timelock.execute(target, value, data, predecessor, salt);

        assertEq(protocolController.feeReceiver(PROTOCOL_ID), newFeeReceiver);
    }

    function test_GuardianCanPauseImmediatelyWhileGovernanceWaits() public {
        vm.prank(admin);
        timelock.addGuardian(guardian1);

        // Set locker for the protocol
        address mockLocker = makeAddr("mockLocker");
        vm.prank(address(timelock));
        protocolController.setLocker(PROTOCOL_ID, mockLocker);

        address newFeeReceiver = makeAddr("newFeeReceiver");

        address target = address(protocolController);
        uint256 value = 0;
        bytes memory data =
            abi.encodeWithSelector(ProtocolController.setFeeReceiver.selector, PROTOCOL_ID, newFeeReceiver);
        bytes32 predecessor = bytes32(0);
        bytes32 salt = bytes32(uint256(700));

        vm.prank(proposer);
        timelock.schedule(target, value, data, predecessor, salt, MIN_DELAY);

        assertFalse(protocolController.isPaused(PROTOCOL_ID));

        vm.prank(guardian1);
        timelock.pause(PROTOCOL_ID);

        assertTrue(protocolController.isPaused(PROTOCOL_ID));
    }
}
