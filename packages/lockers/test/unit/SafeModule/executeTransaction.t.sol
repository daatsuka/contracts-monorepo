// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {SafeModule} from "src/utils/SafeModule.sol";
import {Enum} from "@safe/contracts/Safe.sol";
import {ISafe} from "src/interfaces/ISafeLocker.sol";

/// @title SafeModule Harness for testing
/// @dev Exposes internal functions and allows setting locker address
contract SafeModuleHarness is SafeModule {
    address public locker;

    constructor(address _gateway, address _locker) SafeModule(_gateway) {
        locker = _locker;
    }

    function _getLocker() internal view override returns (address) {
        return locker;
    }

    function expose_executeTransaction(address target, bytes memory data) external returns (bytes memory) {
        return _executeTransaction(target, data);
    }
}

contract SafeModule_executeTransaction is Test {
    /// @notice Test that inner call failure causes revert when locker != gateway
    function test_RevertsWhenInnerCallFails_LockerNotEqualsGateway() external {
        address gateway = makeAddr("gateway");
        address locker = makeAddr("locker");
        address target = makeAddr("target");
        bytes memory data = abi.encode(0x1234);

        SafeModuleHarness harness = new SafeModuleHarness(gateway, locker);

        // Mock gateway returning outer success but inner failure
        // Locker.execute returns (bool success_, bytes memory result_)
        bytes memory wrappedReturnData = abi.encode(false, "inner call failed");

        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                ISafe.execTransactionFromModuleReturnData.selector,
                locker,
                0,
                abi.encodeWithSignature("execute(address,uint256,bytes)", target, 0, data),
                Enum.Operation.Call
            ),
            abi.encode(true, wrappedReturnData)
        );

        vm.expectRevert(SafeModule.ExecFromSafeModuleFailed.selector);
        harness.expose_executeTransaction(target, data);
    }

    /// @notice Test that inner call success returns data correctly when locker != gateway
    function test_ReturnsUnwrappedDataWhenInnerCallSucceeds_LockerNotEqualsGateway() external {
        address gateway = makeAddr("gateway");
        address locker = makeAddr("locker");
        address target = makeAddr("target");
        bytes memory data = abi.encode(0x1234);

        SafeModuleHarness harness = new SafeModuleHarness(gateway, locker);

        // Mock gateway returning outer success with inner success
        bytes memory innerReturnData = abi.encode(uint256(42));
        bytes memory wrappedReturnData = abi.encode(true, innerReturnData);

        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                ISafe.execTransactionFromModuleReturnData.selector,
                locker,
                0,
                abi.encodeWithSignature("execute(address,uint256,bytes)", target, 0, data),
                Enum.Operation.Call
            ),
            abi.encode(true, wrappedReturnData)
        );

        bytes memory result = harness.expose_executeTransaction(target, data);
        assertEq(result, innerReturnData, "Should unwrap and return inner return data");
    }

    /// @notice Test that outer call failure causes revert
    function test_RevertsWhenOuterCallFails_LockerNotEqualsGateway() external {
        address gateway = makeAddr("gateway");
        address locker = makeAddr("locker");
        address target = makeAddr("target");
        bytes memory data = abi.encode(0x1234);

        SafeModuleHarness harness = new SafeModuleHarness(gateway, locker);

        // Mock gateway returning outer failure
        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                ISafe.execTransactionFromModuleReturnData.selector,
                locker,
                0,
                abi.encodeWithSignature("execute(address,uint256,bytes)", target, 0, data),
                Enum.Operation.Call
            ),
            abi.encode(false, "")
        );

        vm.expectRevert(SafeModule.ExecFromSafeModuleFailed.selector);
        harness.expose_executeTransaction(target, data);
    }

    /// @notice Test direct execution when locker == gateway
    function test_ExecutesDirectlyWhenLockerEqualsGateway() external {
        address gateway = makeAddr("gateway");
        address target = makeAddr("target");
        bytes memory data = abi.encode(0x5678);
        bytes memory expectedReturnData = abi.encode(uint256(100));

        // When locker == gateway, use gateway as both
        SafeModuleHarness harness = new SafeModuleHarness(gateway, gateway);

        // Mock direct execution on gateway
        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                ISafe.execTransactionFromModuleReturnData.selector, target, 0, data, Enum.Operation.Call
            ),
            abi.encode(true, expectedReturnData)
        );

        bytes memory result = harness.expose_executeTransaction(target, data);
        assertEq(result, expectedReturnData, "Should return data directly when locker == gateway");
    }

    /// @notice Test that direct execution failure causes revert when locker == gateway
    function test_RevertsOnDirectExecutionFailure_LockerEqualsGateway() external {
        address gateway = makeAddr("gateway");
        address target = makeAddr("target");
        bytes memory data = abi.encode(0x5678);

        SafeModuleHarness harness = new SafeModuleHarness(gateway, gateway);

        vm.mockCall(
            gateway,
            abi.encodeWithSelector(
                ISafe.execTransactionFromModuleReturnData.selector, target, 0, data, Enum.Operation.Call
            ),
            abi.encode(false, "")
        );

        vm.expectRevert(SafeModule.ExecFromSafeModuleFailed.selector);
        harness.expose_executeTransaction(target, data);
    }
}
