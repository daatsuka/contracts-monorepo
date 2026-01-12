// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IModuleManager} from "@interfaces/safe/IModuleManager.sol";
import {IAccountant} from "src/interfaces/IAccountant.sol";
import {IProtocolController} from "src/interfaces/IProtocolController.sol";
import {MockAccountant, ProtocolContextBaseTest, MockModuleManager} from "test/ProtocolContextBaseTest.t.sol";
import {ProtocolContextHarness} from "test/unit/ProtocolContext/ProtocolContextHarness.t.sol";

contract ProtocolContext__executeTransaction is ProtocolContextBaseTest {
    function test_ExecutesOnTheGivenTargetIfLockerEqualsGateway(address target, bytes memory data) external {
        // it executes on the given target if locker equals gateway

        address accountantMocked = address(new MockAccountant());
        address gateway = address(new MockModuleManager());
        vm.label({account: gateway, newLabel: "Mocked Gateway"});

        vm.mockCall(
            accountantMocked, abi.encodeWithSelector(IAccountant.REWARD_TOKEN.selector), abi.encode(makeAddr("token"))
        );

        vm.expectCall(
            gateway,
            abi.encodeWithSelector(
                IModuleManager.execTransactionFromModule.selector, target, 0, data, IModuleManager.Operation.Call
            ),
            1
        );

        new ProtocolContextHarness(protocolId, protocolController, accountantMocked, address(0), gateway)
            ._expose_executeTransaction(target, data);
    }

    function test_ReturnsTheSuccessOfTheTransactionIfLockerEqualsGateway(bool success) external {
        // it returns the success of the transaction if locker equals gateway

        address accountantMocked = address(new MockAccountant());
        address gateway = address(new MockModuleManager());
        vm.label({account: gateway, newLabel: "Mocked Gateway"});

        vm.mockCall(
            accountantMocked, abi.encodeWithSelector(IAccountant.REWARD_TOKEN.selector), abi.encode(makeAddr("token"))
        );

        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                IModuleManager.execTransactionFromModule.selector,
                makeAddr("target"),
                0,
                abi.encode(0x1212),
                IModuleManager.Operation.Call
            ),
            abi.encode(success)
        );

        bool result = new ProtocolContextHarness(protocolId, protocolController, accountantMocked, address(0), gateway)
            ._expose_executeTransaction(makeAddr("target"), abi.encode(0x1212));

        assertEq(result, success);
    }

    function test_RevertIfTheTransactionRevertsIfLockerEqualsGateway(address target, bytes memory data) external {
        // it revert if the transaction reverts if locker equals gateway

        address accountantMocked = address(new MockAccountant());
        address gateway = address(new MockModuleManager());
        vm.label({account: gateway, newLabel: "Mocked Gateway"});

        vm.mockCall(
            accountantMocked, abi.encodeWithSelector(IAccountant.REWARD_TOKEN.selector), abi.encode(makeAddr("token"))
        );

        ProtocolContextHarness protocolContextHarness =
            new ProtocolContextHarness(protocolId, protocolController, accountantMocked, address(0), gateway);

        vm.mockCallRevert(
            gateway,
            abi.encodeWithSelector(
                IModuleManager.execTransactionFromModule.selector, target, 0, data, IModuleManager.Operation.Call
            ),
            "UNEXPECTED_REVERT"
        );

        vm.expectRevert("UNEXPECTED_REVERT");
        protocolContextHarness._expose_executeTransaction(target, data);
    }

    function test_ExecutesOnTheLockerIfLockerNotEqualsGateway(address target, address locker, bytes memory data)
        external
    {
        // it executes on the locker if locker not equals gateway

        address accountantMocked = address(new MockAccountant());
        address gateway = address(new MockModuleManager());
        vm.label({account: gateway, newLabel: "Mocked Gateway"});

        vm.assume(address(locker) != address(0));
        vm.assume(address(locker) != gateway);
        vm.label({account: address(locker), newLabel: "Locker"});

        vm.mockCall(
            accountantMocked, abi.encodeWithSelector(IAccountant.REWARD_TOKEN.selector), abi.encode(makeAddr("token"))
        );

        ProtocolContextHarness protocolContextHarness =
            new ProtocolContextHarness(protocolId, protocolController, accountantMocked, address(locker), gateway);

        // Mock the return data: Locker.execute returns (bool success_, bytes memory result_)
        bytes memory wrappedReturnData = abi.encode(true, "");
        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                IModuleManager.execTransactionFromModuleReturnData.selector,
                locker,
                0,
                abi.encodeWithSignature("execute(address,uint256,bytes)", target, 0, data),
                IModuleManager.Operation.Call
            ),
            abi.encode(true, wrappedReturnData)
        );

        vm.expectCall(
            gateway,
            abi.encodeWithSelector(
                IModuleManager.execTransactionFromModuleReturnData.selector,
                locker,
                0,
                abi.encodeWithSignature("execute(address,uint256,bytes)", target, 0, data),
                IModuleManager.Operation.Call
            ),
            1
        );

        protocolContextHarness._expose_executeTransaction(target, data);
    }

    function test_ReturnsTheSuccessOfTheTransactionIfLockerNotEqualsGateway(
        address target,
        bytes memory data,
        bool innerSuccess
    ) external {
        // it returns the success of the transaction if locker not equals gateway
        // The success returned should reflect the INNER call success, not just the outer call

        address accountantMocked = address(new MockAccountant());
        address gateway = address(new MockModuleManager());
        vm.label({account: gateway, newLabel: "Mocked Gateway"});

        vm.assume(address(locker) != address(0));
        vm.assume(address(locker) != gateway);
        vm.label({account: address(locker), newLabel: "Locker"});

        vm.mockCall(
            accountantMocked, abi.encodeWithSelector(IAccountant.REWARD_TOKEN.selector), abi.encode(makeAddr("token"))
        );

        ProtocolContextHarness protocolContextHarness =
            new ProtocolContextHarness(protocolId, protocolController, accountantMocked, address(locker), gateway);

        // Mock the return data: Locker.execute returns (bool success_, bytes memory result_)
        // Outer call succeeds, but inner success is parameterized
        bytes memory wrappedReturnData = abi.encode(innerSuccess, "");
        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                IModuleManager.execTransactionFromModuleReturnData.selector,
                locker,
                0,
                abi.encodeWithSignature("execute(address,uint256,bytes)", target, 0, data),
                IModuleManager.Operation.Call
            ),
            abi.encode(true, wrappedReturnData)
        );

        bool result = protocolContextHarness._expose_executeTransaction(target, data);
        assertEq(result, innerSuccess, "Should return the inner call success, not outer");
    }

    function test_RevertIfTheTransactionRevertsIfLockerNotEqualsGateway(address target, bytes memory data) external {
        // it revert if the transaction reverts if locker not equals gateway

        address accountantMocked = address(new MockAccountant());
        address gateway = address(new MockModuleManager());
        vm.label({account: gateway, newLabel: "Mocked Gateway"});

        vm.assume(address(locker) != address(0));
        vm.assume(address(locker) != gateway);
        vm.label({account: address(locker), newLabel: "Locker"});

        vm.mockCall(
            accountantMocked, abi.encodeWithSelector(IAccountant.REWARD_TOKEN.selector), abi.encode(makeAddr("token"))
        );

        ProtocolContextHarness protocolContextHarness =
            new ProtocolContextHarness(protocolId, protocolController, accountantMocked, address(locker), gateway);

        vm.mockCallRevert(
            gateway,
            abi.encodeWithSelector(
                IModuleManager.execTransactionFromModuleReturnData.selector,
                locker,
                0,
                abi.encodeWithSignature("execute(address,uint256,bytes)", target, 0, data),
                IModuleManager.Operation.Call
            ),
            "UNEXPECTED_REVERT"
        );
        vm.expectRevert("UNEXPECTED_REVERT");
        protocolContextHarness._expose_executeTransaction(target, data);
    }

    /// @notice Test that inner call failure is correctly detected and returned as false
    /// @dev This is the key test for the bug fix - verifies that when outer call succeeds
    ///      but inner call fails, the function returns false
    function test_ReturnsFalseWhenInnerCallFails_LockerNotEqualsGateway(address target, bytes memory data) external {
        address accountantMocked = address(new MockAccountant());
        address gateway = address(new MockModuleManager());
        address lockerAddr = makeAddr("locker");

        vm.mockCall(
            accountantMocked, abi.encodeWithSelector(IAccountant.REWARD_TOKEN.selector), abi.encode(makeAddr("token"))
        );

        ProtocolContextHarness protocolContextHarness =
            new ProtocolContextHarness(protocolId, protocolController, accountantMocked, lockerAddr, gateway);

        // Mock: outer call succeeds (true), but inner call fails (false)
        // This simulates the bug scenario where Locker.execute returns (false, errorData)
        bytes memory wrappedReturnData = abi.encode(false, "inner call failed");
        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                IModuleManager.execTransactionFromModuleReturnData.selector,
                lockerAddr,
                0,
                abi.encodeWithSignature("execute(address,uint256,bytes)", target, 0, data),
                IModuleManager.Operation.Call
            ),
            abi.encode(true, wrappedReturnData) // outer succeeds, inner fails
        );

        bool result = protocolContextHarness._expose_executeTransaction(target, data);
        assertFalse(result, "Should return false when inner call fails");
    }

    /// @notice Test that _executeTransactionReturnData correctly unwraps inner return data
    function test_ExecuteTransactionReturnData_UnwrapsInnerReturnData(address target, bytes memory data) external {
        address accountantMocked = address(new MockAccountant());
        address gateway = address(new MockModuleManager());
        address lockerAddr = makeAddr("locker");

        vm.mockCall(
            accountantMocked, abi.encodeWithSelector(IAccountant.REWARD_TOKEN.selector), abi.encode(makeAddr("token"))
        );

        ProtocolContextHarness protocolContextHarness =
            new ProtocolContextHarness(protocolId, protocolController, accountantMocked, lockerAddr, gateway);

        // Mock: inner call succeeds with specific return data
        bytes memory expectedInnerData = abi.encode(uint256(42));
        bytes memory wrappedReturnData = abi.encode(true, expectedInnerData);
        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                IModuleManager.execTransactionFromModuleReturnData.selector,
                lockerAddr,
                0,
                abi.encodeWithSignature("execute(address,uint256,bytes)", target, 0, data),
                IModuleManager.Operation.Call
            ),
            abi.encode(true, wrappedReturnData)
        );

        (bool success, bytes memory returnData) =
            protocolContextHarness._expose_executeTransactionReturnData(target, data);

        assertTrue(success, "Should return true when inner call succeeds");
        assertEq(returnData, expectedInnerData, "Should unwrap and return inner return data");
    }

    /// @notice Test that _executeTransactionReturnData returns failure when inner call fails
    function test_ExecuteTransactionReturnData_ReturnsFailureOnInnerCallFailure(address target, bytes memory data)
        external
    {
        address accountantMocked = address(new MockAccountant());
        address gateway = address(new MockModuleManager());
        address lockerAddr = makeAddr("locker");

        vm.mockCall(
            accountantMocked, abi.encodeWithSelector(IAccountant.REWARD_TOKEN.selector), abi.encode(makeAddr("token"))
        );

        ProtocolContextHarness protocolContextHarness =
            new ProtocolContextHarness(protocolId, protocolController, accountantMocked, lockerAddr, gateway);

        // Mock: outer succeeds but inner fails
        bytes memory errorData = "inner error";
        bytes memory wrappedReturnData = abi.encode(false, errorData);
        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                IModuleManager.execTransactionFromModuleReturnData.selector,
                lockerAddr,
                0,
                abi.encodeWithSignature("execute(address,uint256,bytes)", target, 0, data),
                IModuleManager.Operation.Call
            ),
            abi.encode(true, wrappedReturnData)
        );

        (bool success, bytes memory returnData) =
            protocolContextHarness._expose_executeTransactionReturnData(target, data);

        assertFalse(success, "Should return false when inner call fails");
        assertEq(returnData, errorData, "Should return inner error data");
    }
}
