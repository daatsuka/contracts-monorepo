// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ISafe} from "src/interfaces/ISafe.sol";
import {IVeToken} from "src/interfaces/IVeToken.sol";
import {ISdToken} from "src/interfaces/ISdToken.sol";
import {DepositorBase} from "src/DepositorBase.sol";
import {YieldBasisDepositor} from "src/integrations/yieldbasis/Depositor.sol";
import {sdToken as SdToken} from "src/SDToken.sol";
import {BaseDepositorTest} from "test/fork/BaseDepositorTest.sol";
import {SafeLibrary} from "test/common/SafeLibrary.sol";

contract YieldBasisDepositorForkTest is BaseDepositorTest {
    uint256 internal constant FORK_BLOCK = 23_591_447;
    address internal constant TOKEN = 0x01791F726B4103694969820be083196cC7c045fF;
    address internal constant VE_YB = 0x8235c179E9e84688FBd8B12295EfC26834dAC211;
    uint256 internal constant MAXTIME = 4 * 365 days;

    SdToken internal sdYB;
    ISafe internal safe;

    constructor() BaseDepositorTest(FORK_BLOCK, "mainnet", address(0), TOKEN, address(0), VE_YB, address(0)) {}

    function setUp() public override {
        // Deploy sdToken before fork is created
        sdYB = new SdToken("Stake DAO Yield Basis", "sdYB");
        sdToken = address(sdYB);

        // Create fork
        vm.createSelectFork(vm.rpcUrl(chain), blockNumber);

        // Deploy Safe after fork is created
        address[] memory owners = new address[](1);
        owners[0] = address(this);
        safe = ISafe(address(SafeLibrary.deploySafe(owners, 1, 0)));
        locker = address(safe);

        // Deploy DepositorBase Contract
        depositor = new YieldBasisDepositor(token, locker, sdToken, address(safe), VE_YB);

        address operator = ISdToken(sdToken).operator();

        vm.prank(operator);
        ISdToken(sdToken).setOperator(address(depositor));

        vm.label(address(depositor), "depositor");

        vm.prank(address(safe));
        safe.enableModule(address(depositor));

        // Seed initial lock for YieldBasis (required for deposit functionality)
        _seedInitialLock();
    }

    // Test that verifies YieldBasis deposit behavior (tokens go to veToken, residue stays in locker)
    function test_YieldBasisDepositBehavior() public {
        address user = makeAddr("user");
        uint256 amount = 1000e18;

        // Give user some tokens
        deal(token, user, amount);

        // Approve depositor to spend tokens
        vm.prank(user);
        IERC20(token).approve(address(depositor), amount);

        // Record balances before deposit
        uint256 userTokenBalanceBefore = IERC20(token).balanceOf(user);
        uint256 lockerTokenBalanceBefore = IERC20(token).balanceOf(locker);
        uint256 userSdTokenBalanceBefore = IERC20(sdToken).balanceOf(user);

        // Perform deposit
        vm.prank(user);
        depositor.deposit(amount, user);

        // Verify user token balance decreased
        assertEq(IERC20(token).balanceOf(user), userTokenBalanceBefore - amount, "User token balance should decrease");

        // Verify sdToken minting
        assertEq(
            IERC20(sdToken).balanceOf(user), userSdTokenBalanceBefore + amount, "User sdToken balance should increase"
        );

        // Verify that most tokens went to veToken (not locker)
        // The locker should only have the residue from the lock calculation
        uint256 lockerBalanceAfter = IERC20(token).balanceOf(locker);
        assertLt(lockerBalanceAfter, amount, "Locker should have less than deposited amount (residue only)");
        assertGt(lockerBalanceAfter, lockerTokenBalanceBefore, "Locker balance should increase (by residue amount)");

        // Verify depositor contract has no tokens
        assertEq(IERC20(token).balanceOf(address(depositor)), 0, "Depositor contract balance should be zero");
    }

    function test_CreateLockTracksResidue() public {
        uint256 amount = _seedInitialLock();

        uint256 expectedLockAmount = (amount / MAXTIME) * MAXTIME;
        uint256 residue = amount - expectedLockAmount;

        IVeToken.LockedBalance memory lockData = IVeToken(VE_YB).locked(locker);
        assertEq(uint256(uint128(lockData.amount)), expectedLockAmount, "Locked amount mismatch");
        assertGt(lockData.end, block.timestamp, "Unlock time should be in the future");

        assertEq(YieldBasisDepositor(address(depositor)).lockBuffer(), residue, "Buffer mismatch");
        assertEq(IERC20(token).balanceOf(locker), residue, "Safe balance mismatch");
    }

    function test_DepositAccumulatesBufferAndMint() public {
        _seedInitialLock();

        uint256 depositAmount = 500 ether;
        address user = makeAddr("user");
        deal(token, user, depositAmount);
        vm.prank(user);
        IERC20(token).approve(address(depositor), depositAmount);

        uint256 lockedBefore = uint256(uint128(IVeToken(VE_YB).locked(locker).amount));
        uint256 bufferBefore = YieldBasisDepositor(address(depositor)).lockBuffer();

        vm.prank(user);
        depositor.deposit(depositAmount, user);

        uint256 expectedNewLock = (bufferBefore + depositAmount) / MAXTIME * MAXTIME;
        uint256 expectedLockedAfter = lockedBefore + expectedNewLock;
        uint256 expectedBufferAfter = bufferBefore + depositAmount - expectedNewLock;

        IVeToken.LockedBalance memory lockData = IVeToken(VE_YB).locked(locker);
        assertEq(uint256(uint128(lockData.amount)), expectedLockedAfter, "Lock after deposit mismatch");
        assertEq(YieldBasisDepositor(address(depositor)).lockBuffer(), expectedBufferAfter, "Buffer after deposit");
        assertEq(IERC20(token).balanceOf(locker), expectedBufferAfter, "Safe residue after deposit");
        assertEq(IERC20(sdToken).balanceOf(user), depositAmount, "sdToken mint mismatch");
    }

    function test_LockTokenExtendsUnlockTime() public {
        _seedInitialLock();

        // Get the initial unlock time before any deposits
        uint256 initialEnd = IVeToken(VE_YB).locked(locker).end;

        uint256 newDeposit = MAXTIME;
        deal(token, address(this), newDeposit);
        IERC20(token).approve(address(depositor), newDeposit);

        skip(30 days);
        depositor.deposit(newDeposit, address(this));

        // The deposit should have extended the unlock time
        uint256 endAfterDeposit = IVeToken(VE_YB).locked(locker).end;
        assertGt(endAfterDeposit, initialEnd, "Unlock time should increase after deposit");

        // Now test that lockToken() can further extend the unlock time
        uint256 endBeforeLockToken = endAfterDeposit;

        skip(1);
        YieldBasisDepositor(address(depositor)).lockToken();

        uint256 endAfterLockToken = IVeToken(VE_YB).locked(locker).end;
        assertGe(endAfterLockToken, endBeforeLockToken, "Unlock time should not decrease after lockToken");
    }

    function _seedInitialLock() internal returns (uint256 amount) {
        if (IVeToken(VE_YB).locked(locker).amount != 0) {
            return 1_000 ether;
        }

        amount = 1_000 ether;
        deal(token, address(this), amount);
        IERC20(token).approve(address(depositor), amount);

        YieldBasisDepositor(address(depositor)).createLock(amount);
    }
}
