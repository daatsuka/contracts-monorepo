// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {CreateX} from "@shared/src/create/CreateX.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

import {YieldBasisProtocol} from "@address-book/src/YieldbasisEthereum.sol";

import {ISafe} from "src/interfaces/ISafe.sol";
import {IVeToken} from "src/interfaces/IVeToken.sol";
import {ISdToken} from "src/interfaces/ISdToken.sol";
import {DepositorBase} from "src/DepositorBase.sol";
import {YieldBasisDepositor} from "src/integrations/yieldbasis/Depositor.sol";
import {sdToken as SdToken} from "src/SDToken.sol";
import {YieldBasisFallbackHandler} from "src/utils/YieldBasisFallbackHandler.sol";
import {BaseDepositorTest} from "test/fork/BaseDepositorTest.sol";
import {SafeLibrary} from "test/common/SafeLibrary.sol";

contract YieldBasisDepositorForkTest is BaseDepositorTest {
    uint256 internal constant FORK_BLOCK = 23_591_447;

    address internal constant TOKEN = YieldBasisProtocol.YB;
    address internal constant VE_YB = YieldBasisProtocol.VE_YB;

    uint256 internal constant MAXTIME = 4 * 365 days;

    SdToken internal sdYB;
    ISafe internal safe;
    YieldBasisFallbackHandler internal fallbackHandler;

    constructor() BaseDepositorTest(FORK_BLOCK, "mainnet", address(0), TOKEN, address(0), VE_YB, address(0)) {}

    function setUp() public override {
        // Deploy sdToken before fork is created
        sdYB = new SdToken("Stake DAO YieldBasis Token", "sdYB");
        sdToken = address(sdYB);

        // Create fork
        vm.createSelectFork(vm.rpcUrl(chain), blockNumber);

        // Deploy Safe first
        address[] memory owners = new address[](1);
        owners[0] = address(this);
        safe = ISafe(address(SafeLibrary.deploySafe(owners, 1, 0)));
        locker = address(safe);

        // Deploy DepositorBase Contract first
        depositor = new YieldBasisDepositor(token, locker, sdToken, address(safe), VE_YB);

        // Now create fallback handler with actual depositor address
        fallbackHandler = new YieldBasisFallbackHandler(address(depositor), VE_YB, address(safe));

        // Set the fallback handler on the Safe
        vm.prank(address(safe));
        safe.setFallbackHandler(address(fallbackHandler));

        YieldBasisDepositor(address(depositor)).setFallbackHandler(address(fallbackHandler));

        address operator = ISdToken(sdToken).operator();

        vm.prank(operator);
        ISdToken(sdToken).setOperator(address(depositor));

        vm.label(address(depositor), "depositor");

        vm.prank(address(safe));
        safe.enableModule(address(depositor));

        // Seed initial lock for YieldBasis (required for deposit functionality)
        _seedInitialLock();

        vm.label(locker, "locker");
        vm.label(VE_YB, "VE_YB");
        vm.label(address(fallbackHandler), "fallbackHandler");
        vm.label(address(depositor), "depositor");
        vm.label(address(sdToken), "sdToken");
        vm.label(address(token), "token");
    }

    function test_setup_handler() public {
        assertEq(
            YieldBasisFallbackHandler(address(fallbackHandler)).DEPOSITOR(),
            address(depositor),
            "Depositor address mismatch"
        );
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

        deal(token, user, depositAmount);
        vm.prank(user);
        IERC20(token).approve(address(depositor), depositAmount);

        lockedBefore = uint256(uint128(IVeToken(VE_YB).locked(locker).amount));
        bufferBefore = YieldBasisDepositor(address(depositor)).lockBuffer();

        vm.prank(user);
        depositor.deposit(depositAmount, user);

        assertEq(IERC20(token).balanceOf(user), 0, "User token balance should be zero");
        assertEq(IERC20(sdToken).balanceOf(user), depositAmount * 2, "sdToken mint mismatch");

        expectedNewLock = (bufferBefore + depositAmount) / MAXTIME * MAXTIME;
        expectedLockedAfter = lockedBefore + expectedNewLock;
        expectedBufferAfter = bufferBefore + depositAmount - expectedNewLock;

        lockData = IVeToken(VE_YB).locked(locker);
        assertEq(uint256(uint128(lockData.amount)), expectedLockedAfter, "Lock after deposit mismatch");
        assertEq(YieldBasisDepositor(address(depositor)).lockBuffer(), expectedBufferAfter, "Buffer after deposit");
        assertEq(IERC20(token).balanceOf(locker), expectedBufferAfter, "Safe residue after deposit");
        assertEq(IERC20(sdToken).balanceOf(user), depositAmount * 2, "sdToken mint mismatch");
    }

    function test_VeNFTTransferMintsSdTokenThroughFallback() public {
        _seedInitialLock();

        address user = makeAddr("veUser");
        uint256 amount = 2_000 ether;
        deal(token, user, amount);

        vm.prank(user);
        IERC20(token).approve(VE_YB, amount);

        uint256 unlockTime = ((block.timestamp + MAXTIME) / 1 weeks) * 1 weeks;

        vm.prank(user);
        IVeToken(VE_YB).create_lock(amount, unlockTime);

        vm.prank(user);
        IVeToken(VE_YB).infinite_lock_toggle();

        uint256 userLockedAmount = uint256(uint128(IVeToken(VE_YB).locked(user).amount));
        uint256 safeLockedBefore = uint256(uint128(IVeToken(VE_YB).locked(locker).amount));
        uint256 sdBalanceBefore = IERC20(sdToken).balanceOf(user);

        vm.prank(user);
        IERC721(VE_YB).safeTransferFrom(user, locker, uint256(uint160(user)));

        assertEq(uint256(uint128(IVeToken(VE_YB).locked(user).amount)), 0, "Sender lock should be cleared");

        uint256 safeLockedAfter = uint256(uint128(IVeToken(VE_YB).locked(locker).amount));
        uint256 gained = safeLockedAfter - safeLockedBefore;

        uint256 expected = userLockedAmount;
        assertEq(gained, expected, "Safe should gain rounded ve amount");
        assertEq(IERC20(sdToken).balanceOf(user), sdBalanceBefore + gained, "User sdToken mint mismatch");
        assertEq(
            YieldBasisDepositor(address(depositor)).lastSyncedLockAmount(),
            safeLockedAfter,
            "Last synced lock amount should be updated"
        );
        assertEq(IVeToken(VE_YB).locked__end(locker), type(uint256).max, "Locker should remain in infinite lock mode");
    }

    function test_VeNFTTransferCannotBeSpoofed() public {
        _seedInitialLock();

        address user = makeAddr("veUser");
        uint256 amount = 2_000 ether;
        deal(token, user, amount);

        vm.prank(user);
        IERC20(token).approve(VE_YB, amount);

        uint256 unlockTime = ((block.timestamp + MAXTIME) / 1 weeks) * 1 weeks;

        vm.prank(user);
        IVeToken(VE_YB).create_lock(amount, unlockTime);

        vm.prank(user);
        IVeToken(VE_YB).infinite_lock_toggle();

        uint256 userLockId = uint256(uint160(user));

        uint256 lockerLockedBefore = uint256(uint128(IVeToken(VE_YB).locked(locker).amount));
        uint256 lastSyncedBefore = YieldBasisDepositor(address(depositor)).lastSyncedLockAmount();

        vm.prank(user);
        IVeToken(VE_YB).transferFrom(user, locker, userLockId);

        uint256 lockerLockedAfter = uint256(uint128(IVeToken(VE_YB).locked(locker).amount));
        assertGt(lockerLockedAfter, lockerLockedBefore, "Safe should gain lock after transferFrom");

        address attacker = makeAddr("attacker");
        bytes memory data = abi.encodeWithSelector(
            YieldBasisFallbackHandler.onERC721Received.selector, address(0), user, userLockId, bytes("")
        );

        vm.expectRevert(YieldBasisFallbackHandler.NotVeToken.selector);
        vm.prank(attacker);
        address(safe).call(data);

        assertEq(
            YieldBasisDepositor(address(depositor)).lastSyncedLockAmount(),
            lastSyncedBefore,
            "Last synced amount should remain unchanged"
        );
        assertEq(IERC20(sdToken).balanceOf(user), 0, "User should not receive sdToken without fallback");
        assertEq(IERC20(sdToken).balanceOf(attacker), 0, "Attacker must not receive sdToken");
    }

    function test_DepositRevertsAfterOperatorChange() public {
        _seedInitialLock();

        // Change operator away from depositor (governance action)
        address newOperator = makeAddr("newOperator");
        depositor.setSdTokenMinterOperator(newOperator);

        // Verify operator changed
        assertEq(ISdToken(sdToken).operator(), newOperator, "Operator should be changed");

        // Try to deposit - should revert
        address user = makeAddr("user");
        uint256 amount = 1000e18;
        deal(token, user, amount);

        vm.prank(user);
        IERC20(token).approve(address(depositor), amount);

        vm.expectRevert("!authorized");
        vm.prank(user);
        depositor.deposit(amount, user);
    }

    function test_VeNFTTransferRevertsAfterOperatorChange() public {
        _seedInitialLock();

        // Change operator away from depositor (governance action)
        address newOperator = makeAddr("newOperator");
        depositor.setSdTokenMinterOperator(newOperator);

        // Create a veNFT position for user
        address user = makeAddr("veUser");
        uint256 amount = 2_000 ether;
        deal(token, user, amount);

        vm.prank(user);
        IERC20(token).approve(VE_YB, amount);

        uint256 unlockTime = ((block.timestamp + MAXTIME) / 1 weeks) * 1 weeks;

        vm.prank(user);
        IVeToken(VE_YB).create_lock(amount, unlockTime);

        vm.prank(user);
        IVeToken(VE_YB).infinite_lock_toggle();

        // Try to transfer veNFT to locker - should revert in fallback handler callback
        vm.expectRevert("!authorized");
        vm.prank(user);
        IERC721(VE_YB).safeTransferFrom(user, locker, uint256(uint160(user)));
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
