// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {console} from "forge-std/src/console.sol";

import {CurveLocker, CurveProtocol, CurveStrategy as CS} from "@address-book/src/CurveEthereum.sol";

import {CurveStrategy} from "src/integrations/curve/CurveStrategy.sol";
import {IModuleManager} from "@interfaces/safe/IModuleManager.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title ReplayIncidentTx
/// @notice Replays the exact incident transaction to verify the fix
/// @dev Transaction: 0x213543d5cd6894947f6301f1afa207ab5ee36efe4bd0241d3b2d41a69ae94d20
///      Block: 24208257
///      Function: rebalance(0x4e227d29b33b77113f84bcc189a6f886755a1f24)
contract ReplayIncidentTx is Test {
    // Fork at block BEFORE the incident
    uint256 constant FORK_BLOCK = 24_208_256;

    // Transaction details
    address constant CALLER = 0x7227583dcE8cEbda87ab0e8aA2EE60878d8752a1;
    address constant OLD_STRATEGY = 0x9306EB2C5210085dba34d61F0A911Fa9876962e7;
    address constant GAUGE = 0x4e227d29b33B77113F84bcC189a6F886755a1f24;

    // Infrastructure
    address constant GATEWAY = CS.GATEWAY;
    address constant LOCKER = CurveLocker.LOCKER;
    address constant PROTOCOL_CONTROLLER = CS.PROTOCOL_CONTROLLER;
    address constant ACCOUNTANT = CS.ACCOUNTANT;
    address constant MINTER = CurveProtocol.MINTER;

    // Asset (LP token)
    address constant LP_TOKEN = 0xa4c567c662349BeC3D0fB94C4e7f85bA95E208e4;

    function setUp() public {
        vm.createSelectFork(vm.rpcUrl("mainnet"), FORK_BLOCK);
    }

    /// @notice NEW strategy with mocked failure - should REVERT (the fix)
    function test_NewStrategy_RevertsOnFailure() public {
        console.log("=== NEW strategy: simulating deposit failure (OUT OF GAS) ===");

        // Deploy new strategy
        CurveStrategy newStrategy = new CurveStrategy(PROTOCOL_CONTROLLER, ACCOUNTANT, LOCKER, GATEWAY, MINTER);

        // Enable as module
        vm.prank(GATEWAY);
        IModuleManager(GATEWAY).enableModule(address(newStrategy));

        // Update protocol controller to use new strategy
        address timelock = 0xb27afc7844988948FBd6210AeF4E1362bC2d8E6a;
        vm.prank(timelock);
        (bool success,) = PROTOCOL_CONTROLLER.call(
            abi.encodeWithSignature("setStrategy(bytes4,address)", bytes4(keccak256("CURVE")), address(newStrategy))
        );
        require(success, "Failed to set new strategy");

        console.log("New Strategy:", address(newStrategy));

        // Mock gauge deposit to fail (simulating out of gas)
        vm.mockCallRevert(GAUGE, abi.encodeWithSignature("deposit(uint256)"), "Out of gas");

        uint256 lockerBalanceBefore = IERC20(LP_TOKEN).balanceOf(LOCKER);
        console.log("Locker LP balance before:", lockerBalanceBefore);

        // With NEW strategy, rebalance should REVERT when deposit fails
        // This is the FIX - inner failure is properly detected
        vm.prank(CALLER);
        vm.expectRevert(); // DepositFailed
        newStrategy.rebalance(GAUGE);

        // Verify no tokens got stuck (tx reverted, state unchanged)
        uint256 lockerBalanceAfter = IERC20(LP_TOKEN).balanceOf(LOCKER);
        assertEq(lockerBalanceAfter, lockerBalanceBefore, "FIX: No tokens stuck, tx reverted");
        console.log("FIX CONFIRMED: Transaction reverted, no tokens stuck");
    }

    /// @notice Test that simulates an inner call failure during deposit - should revert
    function test_DepositRevertsOnInnerFailure() public {
        console.log("=== Simulating inner call failure on deposit ===");

        // Deploy new strategy
        CurveStrategy newStrategy = new CurveStrategy(PROTOCOL_CONTROLLER, ACCOUNTANT, LOCKER, GATEWAY, MINTER);

        // Enable as module
        vm.prank(GATEWAY);
        IModuleManager(GATEWAY).enableModule(address(newStrategy));

        // Update protocol controller to use new strategy
        address timelock = 0xb27afc7844988948FBd6210AeF4E1362bC2d8E6a;
        vm.prank(timelock);
        (bool success,) = PROTOCOL_CONTROLLER.call(
            abi.encodeWithSignature("setStrategy(bytes4,address)", bytes4(keccak256("CURVE")), address(newStrategy))
        );
        require(success, "Failed to set new strategy");

        // Mock gauge deposit to revert
        vm.mockCallRevert(GAUGE, abi.encodeWithSignature("deposit(uint256)"), "Out of gas");

        // Get vault for this gauge
        address vault = 0x3689c0467a09770c7eFc5cF5A68bf72cd9B66839; // Vault for this gauge

        // With new code, deposit should revert with DepositFailed
        vm.prank(vault);
        vm.expectRevert(); // DepositFailed or underlying revert
        newStrategy.rebalance(GAUGE);

        console.log("Deposit correctly reverted on inner failure");
    }

    /// @notice Test withdraw reverts on inner failure
    function test_WithdrawRevertsOnInnerFailure() public {
        console.log("=== Simulating inner call failure on withdraw ===");

        // Deploy new strategy with test harness to expose internal function
        TestHarness newStrategy = new TestHarness(PROTOCOL_CONTROLLER, ACCOUNTANT, LOCKER, GATEWAY, MINTER);

        // Enable as module
        vm.prank(GATEWAY);
        IModuleManager(GATEWAY).enableModule(address(newStrategy));

        // Mock gauge withdraw to revert
        vm.mockCallRevert(GAUGE, abi.encodeWithSignature("withdraw(uint256)", 1 ether), "Insufficient balance");

        // _executeTransaction should return false, causing require to revert
        bool success =
            newStrategy.exposed_executeTransaction(GAUGE, abi.encodeWithSignature("withdraw(uint256)", 1 ether));

        assertFalse(success, "Inner failure should return false");
        console.log("Inner failure correctly detected, would cause revert in withdraw()");
    }
}

contract TestHarness is CurveStrategy {
    constructor(address _registry, address _accountant, address _locker, address _gateway, address _minter)
        CurveStrategy(_registry, _accountant, _locker, _gateway, _minter)
    {}

    function exposed_executeTransaction(address target, bytes memory data) external returns (bool) {
        return _executeTransaction(target, data);
    }
}
