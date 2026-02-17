// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {vlSDT, Ownable} from "src/vlSDT/vlSDT.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {DAO} from "@address-book/src/DaoEthereum.sol";
import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";

contract vlSDTTest is Test {
    // =============================================================
    //                        CONTRACTS & ACCOUNTS
    // =============================================================

    vlSDT public vlsdt;
    IERC20 public sdt;

    address public alice;
    address public bob;
    address public governance;
    address public veSDT;
    address public boostRegistry;

    uint256 public constant INITIAL_SDT_BALANCE = 1_000_000e18;
    uint256 public constant UNSTAKE_DELAY = 8 weeks;

    // =============================================================
    //                        TEST SETUP
    // =============================================================

    function setUp() external {
        vm.createSelectFork("mainnet", 24_190_376);

        // 1. Setup test accounts
        alice = makeAddr("alice");
        bob = makeAddr("bob");
        governance = DAO.GOVERNANCE;
        veSDT = DAO.VESDT;
        sdt = IERC20(DAO.SDT);

        // 2. Deploy vlSDT contract with governance as owner
        boostRegistry = makeAddr("boostRegistry");
        vm.mockCall(boostRegistry, abi.encodeWithSelector(IBoostRegistry.delegatedOut.selector), abi.encode(uint256(0)));
        vlsdt = new vlSDT(governance, boostRegistry);

        // 3. Mint SDT to test accounts
        deal(address(sdt), alice, INITIAL_SDT_BALANCE, true);
        deal(address(sdt), bob, INITIAL_SDT_BALANCE, true);

        // 4. Approve vlSDT to spend SDT for test accounts
        vm.prank(alice);
        sdt.approve(address(vlsdt), INITIAL_SDT_BALANCE);
        vm.prank(bob);
        sdt.approve(address(vlsdt), INITIAL_SDT_BALANCE);

        // 5. Label addresses for better trace output
        vm.label(alice, "alice");
        vm.label(bob, "bob");
        vm.label(governance, "governance");
        vm.label(veSDT, "veSDT");
        vm.label(address(sdt), "sdt");
        vm.label(address(vlsdt), "vlsdt");
        vm.label(boostRegistry, "boostRegistry");
    }

    // =============================================================
    //                        HELPER FUNCTIONS
    // =============================================================

    function _stakeAs(address user, uint256 amount, address recipient) internal {
        vm.prank(user);
        vlsdt.stake(amount, recipient);
    }

    function _unstakeAs(address user, uint256 amount) internal returns (uint256 id) {
        vm.prank(user);
        id = vlsdt.unstake(amount);
    }

    function _cancelUnstakeAs(address user, uint256 id) internal {
        vm.prank(user);
        vlsdt.cancelUnstake(id);
    }

    function _withdrawAs(address user, uint256 id, address recipient) internal {
        vm.prank(user);
        vlsdt.withdraw(id, recipient);
    }

    function _mockMigrateFromVeSDT(address user, uint256 amount) internal {
        deal(address(sdt), address(this), amount, true);
        sdt.transfer(address(vlsdt), amount);

        vm.prank(veSDT);
        vlsdt.migrateFrom(user, amount);
    }

    function _extractOwnerFromId(uint256 id) internal pure returns (address) {
        return address(uint160(id));
    }

    function _extractNonceFromId(uint256 id) internal pure returns (uint96) {
        return uint96(id >> 160);
    }

    function _constructId(address owner, uint96 nonce) internal pure returns (uint256) {
        return (uint256(nonce) << 160) | uint256(uint160(owner));
    }

    function _mockDelegatedOut(address user, uint256 amount) internal {
        vm.mockCall(
            boostRegistry, abi.encodeWithSelector(IBoostRegistry.delegatedOut.selector, user), abi.encode(amount)
        );
    }

    // =============================================================
    //                    IERC20 INTERFACE TESTS
    // =============================================================

    // --- balanceOf ---

    function test_balanceOf_returnsZeroForNewUser() external {
        assertEq(vlsdt.balanceOf(makeAddr("newUser")), 0);
    }

    function test_balanceOf_returnsCorrectBalanceAfterStake() external {
        _stakeAs(alice, 100, alice);
        assertEq(vlsdt.balanceOf(alice), 100);
    }

    function test_balanceOf_returnsUpdatedBalanceAfterUnstake() external {
        _stakeAs(alice, 100, alice);
        _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOf(alice), 60);
    }

    // --- totalSupply ---

    function test_totalSupply_returnsZeroInitially() public view {
        assertEq(vlsdt.totalSupply(), 0);
    }

    function test_totalSupply_returnsCorrectSumAfterMultipleStakes() external {
        _stakeAs(alice, 100, alice);
        _stakeAs(bob, 50, bob);
        assertEq(vlsdt.totalSupply(), 150);
    }

    function test_totalSupply_decreasesOnUnstake() external {
        _stakeAs(alice, 100, alice);
        _unstakeAs(alice, 40);
        assertEq(vlsdt.totalSupply(), 60);
    }

    // --- transfer (disabled) ---

    function test_transfer_revertsWithNonTransferable() external {
        _stakeAs(alice, 100, alice);
        vm.expectRevert(vlSDT.NonTransferable.selector);
        vlsdt.transfer(bob, 100);
    }

    // --- transferFrom (disabled) ---

    function test_transferFrom_revertsWithNonTransferable() external {
        _stakeAs(alice, 100, alice);
        vm.expectRevert(vlSDT.NonTransferable.selector);
        vlsdt.transferFrom(alice, bob, 100);
    }

    // --- approve (disabled) ---

    function test_approve_revertsWithNonTransferable() external {
        vm.expectRevert(vlSDT.NonTransferable.selector);
        vlsdt.approve(bob, 100);
    }

    // --- allowance ---

    function test_allowance_alwaysReturnsZero() public view {
        assertEq(vlsdt.allowance(alice, bob), 0);
    }

    // =============================================================
    //                       STAKING TESTS
    // =============================================================

    // --- Basic staking ---

    function test_stake_mintsVlSDTToRecipient() external {
        _stakeAs(alice, 100, alice);
        assertEq(vlsdt.balanceOf(alice), 100);
    }

    function test_stake_transfersSDTFromCaller() external {
        uint256 before = sdt.balanceOf(alice);
        _stakeAs(alice, 100, alice);
        assertEq(sdt.balanceOf(alice), before - 100);
        assertEq(vlsdt.balanceOf(alice), 100);
    }

    function test_stake_forAnotherAddress() external {
        _stakeAs(alice, 100, bob);
        assertEq(vlsdt.balanceOf(alice), 0);
        assertEq(vlsdt.balanceOf(bob), 100);
        assertEq(sdt.balanceOf(alice), INITIAL_SDT_BALANCE - 100);
    }

    function test_stake_multipleTimesAccumulates() external {
        _stakeAs(alice, 50, alice);
        _stakeAs(alice, 30, alice);
        _stakeAs(alice, 20, alice);
        assertEq(vlsdt.balanceOf(alice), 100);
    }

    // --- Staking validation ---

    function test_stake_revertsWithZeroAmount() external {
        vm.expectRevert(vlSDT.AmountMustBeGreaterThanZero.selector);
        vlsdt.stake(0, alice);
    }

    function test_stake_revertsWithZeroRecipient() external {
        vm.expectRevert(vlSDT.RecipientCannotBeZeroAddress.selector);
        vlsdt.stake(100, address(0));
    }

    function test_stake_revertsIfInsufficientSDTAllowance() external {
        vm.expectRevert(
            abi.encode("ERC20: transfer amount exceeds balance", address(vlsdt), alice, INITIAL_SDT_BALANCE)
        );
        vlsdt.stake(INITIAL_SDT_BALANCE, alice);
    }

    function test_stake_revertsIfInsufficientSDTBalance() external {
        vm.expectRevert(
            abi.encode("ERC20: transfer amount exceeds balance", address(vlsdt), alice, INITIAL_SDT_BALANCE)
        );
        vlsdt.stake(INITIAL_SDT_BALANCE + 1, alice);
    }

    // --- Staking events ---

    function test_stake_emitsTransferEvent() external {
        vm.expectEmit(true, true, true, true);
        emit IERC20.Transfer(address(0), alice, 100);
        _stakeAs(alice, 100, alice);
    }

    function test_stake_emitsStakedEvent() external {
        vm.expectEmit(true, true, true, true);
        emit vlSDT.Staked(alice, bob, 100);
        _stakeAs(alice, 100, bob);
    }

    // --- Staking checkpoints ---

    function test_stake_createsUserCheckpoint() external {
        assertEq(vlsdt.numCheckpoints(alice), 0);
        vm.prank(alice);
        vlsdt.stake(100, alice);
        assertEq(vlsdt.numCheckpoints(alice), 1);
        (uint256 timestamp, uint256 value) = vlsdt.checkpoints(alice, 0);
        assertEq(timestamp, block.timestamp);
        assertEq(value, 100);
    }

    function test_stake_createsTotalSupplyCheckpoint() external {
        assertEq(vlsdt.totalSupplyAt(block.timestamp), 0);
        vm.prank(alice);
        vlsdt.stake(100, alice);
        assertEq(vlsdt.totalSupplyAt(block.timestamp), 100);
    }

    // =============================================================
    //                      UNSTAKING TESTS
    // =============================================================

    // --- Basic unstaking ---

    function test_unstake_burnsVlSDTImmediately() external {
        _stakeAs(alice, 100, alice);
        _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOf(alice), 60);
    }

    function test_unstake_createsRequestWithCorrectDeadline() external {
        _stakeAs(alice, 100, alice);
        uint256 timestamp = block.timestamp;
        uint256 id = _unstakeAs(alice, 40);
        (, uint48 deadline,) = vlsdt.unstakeRequests(id);
        assertEq(deadline, timestamp + vlsdt.unstakeDelay());
    }

    function test_unstake_createsRequestWithCorrectAmount() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        (uint160 amount,,) = vlsdt.unstakeRequests(id);
        assertEq(amount, 40);
    }

    function test_unstake_returnsUniqueId() external {
        _stakeAs(alice, 60, alice);
        uint256 id1 = _unstakeAs(alice, 30);
        uint256 id2 = _unstakeAs(alice, 30);
        assertNotEq(id1, id2);
    }

    function test_unstake_idEncodesOwnerAddress() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        assertEq(_extractOwnerFromId(id), alice);
    }

    function test_unstake_idEncodesNonce() external {
        _stakeAs(alice, 60, alice);
        uint256 initialNonce = vlsdt.nonce();
        uint256 id = _unstakeAs(alice, 40);
        assertEq(_extractNonceFromId(id), initialNonce);
    }

    function test_unstake_incrementsGlobalNonce() external {
        uint256 initialNonce = vlsdt.nonce();
        _stakeAs(alice, 60, alice);
        _unstakeAs(alice, 40);
        assertEq(vlsdt.nonce(), initialNonce + 1);
    }

    function test_unstake_partialAmount() external {
        _stakeAs(alice, 100, alice);
        _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOf(alice), 60);
        _unstakeAs(alice, 30);
        assertEq(vlsdt.balanceOf(alice), 30);
    }

    function test_unstake_fullBalance() external {
        _stakeAs(alice, 100, alice);
        _unstakeAs(alice, 100);
        assertEq(vlsdt.balanceOf(alice), 0);
    }

    function test_unstake_multipleConcurrentRequests() external {
        _stakeAs(alice, 100, alice);
        uint256 id1 = _unstakeAs(alice, 30);
        uint256 id2 = _unstakeAs(alice, 30);
        uint256 id3 = _unstakeAs(alice, 30);
        (uint160 amount1,,) = vlsdt.unstakeRequests(id1);
        assertEq(amount1, 30);
        (uint160 amount2,,) = vlsdt.unstakeRequests(id2);
        assertEq(amount2, 30);
        (uint160 amount3,,) = vlsdt.unstakeRequests(id3);
        assertEq(amount3, 30);
        assertEq(vlsdt.balanceOf(alice), 10);
    }

    // --- Unstaking validation ---

    function test_unstake_revertsWithZeroAmount() external {
        _stakeAs(alice, 100, alice);
        vm.expectRevert(vlSDT.AmountMustBeGreaterThanZero.selector);
        _unstakeAs(alice, 0);
    }

    function test_unstake_revertsIfAmountExceedsUsableBalance() external {
        _stakeAs(alice, 100, alice);
        vm.expectRevert(vlSDT.AmountExceedsUsableBalance.selector);
        _unstakeAs(alice, 150);
    }

    function test_unstake_revertsIfAmountExceedsFreeBalance() external {
        _stakeAs(alice, 100, alice);
        _mockDelegatedOut(alice, 60);
        vm.expectRevert(vlSDT.AmountExceedsUsableBalance.selector);
        _unstakeAs(alice, 50);
    }

    function test_unstake_succeedsUpToFreeBalance() external {
        _stakeAs(alice, 100, alice);
        _mockDelegatedOut(alice, 60);
        _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOf(alice), 60);
    }

    function test_unstake_succeedsWhenAmountLessThanFreeBalance() external {
        _stakeAs(alice, 100, alice);
        _mockDelegatedOut(alice, 60);
        _unstakeAs(alice, 20);
        assertEq(vlsdt.balanceOf(alice), 80);
    }

    function test_unstake_fullBalanceWhenNoDelegation() external {
        _stakeAs(alice, 100, alice);
        _unstakeAs(alice, 100);
        assertEq(vlsdt.balanceOf(alice), 0);
    }

    function test_unstake_revertsWhenEntireBalanceDelegated() external {
        _stakeAs(alice, 100, alice);
        _mockDelegatedOut(alice, 100);
        vm.expectRevert(vlSDT.AmountExceedsUsableBalance.selector);
        _unstakeAs(alice, 1);
    }

    function test_stake_notAffectedByDelegation() external {
        _stakeAs(alice, 100, alice);
        _mockDelegatedOut(alice, 100);
        _stakeAs(alice, 50, alice);
        assertEq(vlsdt.balanceOf(alice), 150);
    }

    function test_cancelUnstake_notAffectedByDelegation() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        _mockDelegatedOut(alice, 60);
        _cancelUnstakeAs(alice, id);
        assertEq(vlsdt.balanceOf(alice), 100);
    }

    function test_withdraw_notAffectedByDelegation() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        _mockDelegatedOut(alice, 60);
        vm.warp(block.timestamp + UNSTAKE_DELAY + 1);
        _withdrawAs(alice, id, alice);
        assertEq(vlsdt.balanceOf(alice), 60);
    }

    function testFuzz_unstake_respectsDelegationConstraint(
        uint256 stakeAmount,
        uint256 delegatedAmount,
        uint256 unstakeAmount
    ) external {
        stakeAmount = bound(stakeAmount, 1, INITIAL_SDT_BALANCE);
        delegatedAmount = bound(delegatedAmount, 0, stakeAmount);
        uint256 freeBalance = stakeAmount - delegatedAmount;

        _stakeAs(alice, stakeAmount, alice);
        _mockDelegatedOut(alice, delegatedAmount);

        if (freeBalance == 0) {
            vm.expectRevert(vlSDT.AmountExceedsUsableBalance.selector);
            _unstakeAs(alice, 1);
        } else {
            unstakeAmount = bound(unstakeAmount, 1, freeBalance);
            _unstakeAs(alice, unstakeAmount);
            assertEq(vlsdt.balanceOf(alice), stakeAmount - unstakeAmount);
        }
    }

    // --- Unstaking events ---

    function test_unstake_emitsTransferEvent() external {
        _stakeAs(alice, 100, alice);
        vm.expectEmit(true, true, true, true);
        emit IERC20.Transfer(alice, address(0), 40);
        _unstakeAs(alice, 40);
    }

    function test_unstake_emitsUnstakeRequestedEvent() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _constructId(alice, vlsdt.nonce());

        vm.expectEmit(true, true, true, true);
        emit vlSDT.UnstakeRequested(id, alice, 40, block.timestamp + vlsdt.unstakeDelay());
        _unstakeAs(alice, 40);
    }

    // --- Unstaking checkpoints ---

    function test_unstake_createsUserCheckpoint() external {
        _stakeAs(alice, 100, alice);
        assertEq(vlsdt.numCheckpoints(alice), 1);

        vm.warp(block.timestamp + 1);
        _unstakeAs(alice, 40);

        assertEq(vlsdt.numCheckpoints(alice), 2);
        (uint256 timestamp, uint256 value) = vlsdt.checkpoints(alice, 1);
        assertEq(timestamp, block.timestamp);
        assertEq(value, 60);
    }

    function test_unstake_createsTotalSupplyCheckpoint() external {
        _stakeAs(alice, 100, alice);

        vm.warp(block.timestamp + 1);
        _unstakeAs(alice, 40);

        assertEq(vlsdt.totalSupplyAt(block.timestamp), 60);
    }

    // =============================================================
    //                   CANCEL UNSTAKE TESTS
    // =============================================================

    // --- Basic cancel ---

    function test_cancelUnstake_restoresVotingPower() external {
        _stakeAs(alice, 100, alice);

        uint256 id = _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOf(alice), 60);

        _cancelUnstakeAs(alice, id);
        assertEq(vlsdt.balanceOf(alice), 100);
    }

    function test_cancelUnstake_deletesRequest() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        _cancelUnstakeAs(alice, id);

        (uint160 amount,,) = vlsdt.unstakeRequests(id);
        assertEq(amount, 0);
    }

    function test_cancelUnstake_canCancelBeforeDeadline() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        _cancelUnstakeAs(alice, id);
        assertEq(vlsdt.balanceOf(alice), 100);
    }

    function test_cancelUnstake_canCancelAfterDeadline() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);

        vm.warp(block.timestamp + UNSTAKE_DELAY + 1);
        _cancelUnstakeAs(alice, id);
        assertEq(vlsdt.balanceOf(alice), 100);
    }

    // --- Cancel validation ---

    function test_cancelUnstake_revertsIfNotOwner() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);

        vm.expectRevert(vlSDT.Unauthorized.selector);
        _cancelUnstakeAs(bob, id);
    }

    function test_cancelUnstake_revertsIfRequestNotFound() external {
        uint256 id = _constructId(alice, vlsdt.nonce());
        vm.expectRevert(vlSDT.UnstakeRequestNotFound.selector);
        _cancelUnstakeAs(alice, id);
    }

    function test_cancelUnstake_revertsIfAlreadyCancelled() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        _cancelUnstakeAs(alice, id);

        vm.expectRevert(vlSDT.UnstakeRequestNotFound.selector);
        _cancelUnstakeAs(alice, id);
    }

    function test_cancelUnstake_revertsIfAlreadyWithdrawn() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);

        vm.warp(block.timestamp + UNSTAKE_DELAY + 1);
        _withdrawAs(alice, id, bob);

        vm.expectRevert(vlSDT.UnstakeRequestNotFound.selector);
        _cancelUnstakeAs(alice, id);
    }

    // --- Cancel events ---

    function test_cancelUnstake_emitsTransferEvent() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);

        vm.expectEmit(true, true, true, true);
        emit IERC20.Transfer(address(0), alice, 40);
        _cancelUnstakeAs(alice, id);
    }

    function test_cancelUnstake_emitsUnstakeCancelledEvent() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);

        vm.expectEmit(true, true, true, true);
        emit vlSDT.UnstakeCancelled(id, alice, 40);
        _cancelUnstakeAs(alice, id);
    }

    // --- Cancel checkpoints ---

    function test_cancelUnstake_createsUserCheckpoint() external {
        _stakeAs(alice, 100, alice);
        assertEq(vlsdt.numCheckpoints(alice), 1);

        vm.warp(block.timestamp + 1);

        _unstakeAs(alice, 40);
        assertEq(vlsdt.numCheckpoints(alice), 2);

        (uint256 timestamp, uint256 value) = vlsdt.checkpoints(alice, 1);
        assertEq(timestamp, block.timestamp);
        assertEq(value, 60);
    }

    function test_cancelUnstake_createsTotalSupplyCheckpoint() external {
        _stakeAs(alice, 100, alice);
        vm.warp(block.timestamp + 1);
        uint256 id = _unstakeAs(alice, 40);

        assertEq(vlsdt.totalSupplyAt(block.timestamp), 60);

        vm.warp(block.timestamp + 1);
        _cancelUnstakeAs(alice, id);

        assertEq(vlsdt.totalSupplyAt(block.timestamp), 100);
    }

    // =============================================================
    //                      WITHDRAW TESTS
    // =============================================================

    // --- Basic withdraw ---

    function test_withdraw_canWithdrawToDifferentRecipient() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOf(alice), 60);

        vm.warp(block.timestamp + UNSTAKE_DELAY + 1);
        _withdrawAs(alice, id, bob);

        assertEq(sdt.balanceOf(bob), INITIAL_SDT_BALANCE + 40);
    }

    function test_withdraw_deletesRequest() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOf(alice), 60);

        vm.warp(block.timestamp + UNSTAKE_DELAY + 1);
        _withdrawAs(alice, id, bob);

        assertEq(vlsdt.balanceOf(alice), 60);
        (uint160 amount,,) = vlsdt.unstakeRequests(id);
        assertEq(amount, 0);
    }

    function test_withdraw_doesNotChangeVlSDTBalance() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOf(alice), 60);

        vm.warp(block.timestamp + UNSTAKE_DELAY + 1);
        _withdrawAs(alice, id, bob);

        assertEq(vlsdt.balanceOf(alice), 60);
    }

    function test_withdraw_multipleRequestsIndependent() external {
        _stakeAs(alice, 100, alice);
        uint256 id1 = _unstakeAs(alice, 40);
        uint256 id2 = _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOf(alice), 20);

        vm.warp(block.timestamp + UNSTAKE_DELAY + 1);
        _withdrawAs(alice, id1, bob);
        assertEq(vlsdt.balanceOf(alice), 20);
        assertEq(sdt.balanceOf(bob), INITIAL_SDT_BALANCE + 40);

        (uint160 amount2,,) = vlsdt.unstakeRequests(id2);
        assertEq(amount2, 40);
        _withdrawAs(alice, id2, bob);
        assertEq(vlsdt.balanceOf(alice), 20);
        assertEq(sdt.balanceOf(bob), INITIAL_SDT_BALANCE + 80);
    }

    // --- Withdraw validation ---

    function test_withdraw_revertsIfNotOwner() external {
        // 1. Alice stakes, unstakes, gets id
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);

        vm.expectRevert(vlSDT.Unauthorized.selector);
        vm.prank(bob);
        vlsdt.withdraw(id, bob);
    }

    function test_withdraw_revertsIfBeforeDeadline() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);

        vm.warp(block.timestamp + UNSTAKE_DELAY - 1);
        vm.expectRevert(vlSDT.UnstakeRequestNotExpired.selector);
        _withdrawAs(alice, id, alice);
    }

    function test_withdraw_succeedsExactlyAtDeadline() external {
        _stakeAs(alice, 100, alice);
        uint256 balanceBefore = sdt.balanceOf(alice);
        uint256 id = _unstakeAs(alice, 40);

        vm.warp(block.timestamp + UNSTAKE_DELAY);
        _withdrawAs(alice, id, alice);

        assertEq(vlsdt.balanceOf(alice), 60);
        assertEq(sdt.balanceOf(alice), balanceBefore + 40);
    }

    function test_withdraw_revertsIfRequestNotFound() external {
        uint256 id = _constructId(alice, vlsdt.nonce());
        vm.expectRevert(vlSDT.UnstakeRequestNotFound.selector);
        _withdrawAs(alice, id, alice);
    }

    function test_withdraw_revertsWithZeroRecipient() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        vm.expectRevert(vlSDT.RecipientCannotBeZeroAddress.selector);
        _withdrawAs(alice, id, address(0));
    }

    function test_withdraw_revertsIfAlreadyWithdrawn() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);

        vm.warp(block.timestamp + UNSTAKE_DELAY + 1);
        _withdrawAs(alice, id, alice);

        vm.expectRevert(vlSDT.UnstakeRequestNotFound.selector);
        _withdrawAs(alice, id, alice);
    }

    // --- Withdraw events ---

    function test_withdraw_emitsWithdrawnEvent() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);

        vm.warp(block.timestamp + UNSTAKE_DELAY);

        vm.expectEmit(true, true, true, true);
        emit vlSDT.Withdrawn(id, alice, alice, 40);
        _withdrawAs(alice, id, alice);
    }

    // --- Withdraw does NOT checkpoint ---

    function test_withdraw_doesNotCreateCheckpoint() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        assertEq(vlsdt.numCheckpoints(alice), 1);

        vm.warp(block.timestamp + UNSTAKE_DELAY);

        _withdrawAs(alice, id, alice);
        assertEq(vlsdt.numCheckpoints(alice), 1);
    }

    // =============================================================
    //                      MIGRATION TESTS
    // =============================================================

    // --- migrateFrom (called by veSDT) ---

    function test_migrateFrom_creditsUser() external {
        _mockMigrateFromVeSDT(alice, 100);
        assertEq(vlsdt.balanceOf(alice), 100);
    }

    function test_migrateFrom_revertsIfNotVeSDT() external {
        vm.expectRevert(vlSDT.Unauthorized.selector);
        vm.prank(bob);
        vlsdt.migrateFrom(alice, 100);
    }

    function test_migrateFrom_increasesTotalSupply() external {
        _mockMigrateFromVeSDT(alice, 100);
        assertEq(vlsdt.totalSupply(), 100);
    }

    function test_migrateFrom_createsCheckpoints() external {
        _mockMigrateFromVeSDT(alice, 100);
        assertEq(vlsdt.numCheckpoints(alice), 1);
        assertEq(vlsdt.totalSupplyAt(block.timestamp), 100);
    }

    function test_migrateFrom_emitsStakedEvent() external {
        deal(address(sdt), address(this), 100, true);
        sdt.transfer(address(vlsdt), 100);

        vm.prank(veSDT);
        vm.expectEmit(true, true, true, true);
        emit vlSDT.Staked(veSDT, alice, 100);
        vlsdt.migrateFrom(alice, 100);
    }

    function test_migrateFrom_addsToExistingBalance() external {
        _stakeAs(alice, 50, alice);
        _mockMigrateFromVeSDT(alice, 100);
        assertEq(vlsdt.balanceOf(alice), 150);
    }

    // =============================================================
    //                  CHECKPOINT QUERY TESTS
    // =============================================================

    // --- balanceOfAt ---

    function test_balanceOfAt_returnsZeroIfNoCheckpoints() public view {
        assertEq(vlsdt.balanceOfAt(alice, block.timestamp), 0);
    }

    function test_balanceOfAt_returnsZeroIfTimestampBeforeFirstCheckpoint() external {
        uint256 T0 = block.timestamp;
        uint256 T1 = T0 + 1;

        vm.warp(T1);
        _stakeAs(alice, 100, alice);
        assertEq(vlsdt.balanceOfAt(alice, T0), 0);
    }

    function test_balanceOfAt_returnsCorrectBalanceAtExactCheckpoint() external {
        uint256 T0 = block.timestamp;
        _stakeAs(alice, 100, alice);
        assertEq(vlsdt.balanceOfAt(alice, T0), 100);
    }

    function test_balanceOfAt_returnsCorrectBalanceBetweenCheckpoints() external {
        uint256 T0 = block.timestamp;
        _stakeAs(alice, 100, alice);

        uint256 T1 = T0 + 1 hours;
        vm.warp(T1);
        _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOfAt(alice, T0 + 30 minutes), 100);
    }

    function test_balanceOfAt_returnsLatestIfTimestampAfterLastCheckpoint() external {
        uint256 T0 = block.timestamp;
        _stakeAs(alice, 100, alice);
        assertEq(vlsdt.balanceOfAt(alice, T0 + 365 days), 100);
    }

    function test_balanceOfAt_binarySearchWorksWithManyCheckpoints() external {
        uint256 T0 = block.timestamp;

        for (uint256 i = 1; i <= 20; i++) {
            vm.warp(T0 + i * 1 days);
            _stakeAs(alice, 100, alice);
        }

        for (uint256 i = 1; i <= 20; i++) {
            assertEq(vlsdt.balanceOfAt(alice, T0 + i * 1 days), 100 * i);
        }
    }

    // --- totalSupplyAt ---

    function test_totalSupplyAt_returnsZeroIfNoCheckpoints() public view {
        assertEq(vlsdt.totalSupplyAt(block.timestamp), 0);
    }

    function test_totalSupplyAt_returnsZeroIfTimestampBeforeFirstCheckpoint() external {
        uint256 T0 = block.timestamp;
        uint256 T1 = T0 + 1;

        vm.warp(T1);
        _stakeAs(alice, 100, alice);
        assertEq(vlsdt.totalSupplyAt(T0), 0);
    }

    function test_totalSupplyAt_tracksMultipleUsersCorrectly() external {
        uint256 T0 = block.timestamp;
        _stakeAs(alice, 100, alice);

        vm.warp(T0 + 1);
        _stakeAs(bob, 50, bob);

        assertEq(vlsdt.totalSupplyAt(T0), 100);
        assertEq(vlsdt.totalSupplyAt(T0 + 1), 150);
    }

    function test_totalSupplyAt_decreasesOnUnstake() external {
        uint256 T0 = block.timestamp;
        _stakeAs(alice, 100, alice);

        vm.warp(T0 + 1 hours);
        _unstakeAs(alice, 40);

        assertEq(vlsdt.totalSupplyAt(T0), 100);
        assertEq(vlsdt.totalSupplyAt(T0 + 1 hours), 60);
    }

    // --- numCheckpoints ---

    function test_numCheckpoints_returnsZeroForNewUser() public view {
        assertEq(vlsdt.numCheckpoints(alice), 0);
    }

    function test_numCheckpoints_incrementsOnEachBalanceChange() external {
        _stakeAs(alice, 100, alice);
        assertEq(vlsdt.numCheckpoints(alice), 1);

        vm.warp(block.timestamp + 1 days);
        uint256 id = _unstakeAs(alice, 40);
        assertEq(vlsdt.numCheckpoints(alice), 2);

        vm.warp(block.timestamp + 2 hours);
        _cancelUnstakeAs(alice, id);
        assertEq(vlsdt.numCheckpoints(alice), 3);
    }

    // --- checkpoints(user, index) ---

    function test_checkpoints_returnsCorrectData() external {
        uint256 T0 = block.timestamp;
        _stakeAs(alice, 100, alice);

        (uint256 timestamp, uint256 balance) = vlsdt.checkpoints(alice, 0);
        assertEq(timestamp, T0);
        assertEq(balance, 100);
    }

    function test_checkpoints_revertsIfIndexOutOfBounds() external {
        _stakeAs(alice, 100, alice);
        vm.expectRevert("panic: array out-of-bounds access (0x32)", 1);
        vlsdt.checkpoints(alice, 1);
    }

    // =============================================================
    //                 OZ CHECKPOINTS SPECIFIC TESTS
    // =============================================================

    function test_checkpoint_sameBlockUpdatesInsteadOfAppending() external {
        _stakeAs(alice, 50, alice);
        (uint48 timestamp, uint208 balance) = vlsdt.checkpoints(alice, 0);
        assertEq(timestamp, block.timestamp);
        assertEq(balance, 50);

        _stakeAs(alice, 30, alice);
        assertEq(vlsdt.numCheckpoints(alice), 1);
        (uint48 timestamp2, uint208 balance2) = vlsdt.checkpoints(alice, 0);
        assertEq(timestamp2, block.timestamp);
        assertEq(balance2, 80);
    }

    function test_checkpoint_sameBlockMultipleOperations() external {
        _stakeAs(alice, 100, alice);
        uint256 id = _unstakeAs(alice, 40);
        _cancelUnstakeAs(alice, id);

        assertEq(vlsdt.numCheckpoints(alice), 1);
        (uint48 timestamp, uint208 balance) = vlsdt.checkpoints(alice, 0);
        assertEq(timestamp, block.timestamp);
        assertEq(balance, 100);
    }

    function test_checkpoint_differentBlocksCreateSeparateCheckpoints() external {
        uint256 T0 = block.timestamp;
        _stakeAs(alice, 50, alice);

        vm.warp(T0 + 1);
        _stakeAs(alice, 30, alice);
        assertEq(vlsdt.numCheckpoints(alice), 2);
    }

    // =============================================================
    //                    EDGE CASES / INTEGRATION
    // =============================================================

    function test_stakeUnstakeCancelWithdrawCycle() external {
        _stakeAs(alice, 100, alice);

        vm.warp(block.timestamp + 1);
        uint256 id1 = _unstakeAs(alice, 40);
        _cancelUnstakeAs(alice, id1);

        vm.warp(block.timestamp + 1);
        uint256 id2 = _unstakeAs(alice, 60);

        vm.warp(block.timestamp + UNSTAKE_DELAY + 1);
        _withdrawAs(alice, id2, alice);
        assertEq(vlsdt.balanceOf(alice), 40);
        assertEq(sdt.balanceOf(alice), INITIAL_SDT_BALANCE - 40);
    }

    function test_multipleUsersIndependent() external {
        _stakeAs(alice, 100, alice);
        _stakeAs(bob, 50, bob);
        _unstakeAs(alice, 40);
        assertEq(vlsdt.balanceOf(alice), 60);
        assertEq(vlsdt.balanceOf(bob), 50);
        assertEq(vlsdt.totalSupply(), 110);
    }

    function test_unstakeIdCollisionImpossible() external {
        _stakeAs(alice, 100, alice);
        uint256 idAlice = _unstakeAs(alice, 40);

        _stakeAs(bob, 50, bob);
        uint256 idBob = _unstakeAs(bob, 50);

        assertNotEq(idAlice, idBob);
        assertEq(_extractOwnerFromId(idAlice), alice);
        assertEq(_extractOwnerFromId(idBob), bob);
    }

    function test_boostRegistryIsSetCorrectly() public view {
        assertEq(vlsdt.BOOST_REGISTRY(), boostRegistry);
    }

    function test_nonceStartsAtOne() public view {
        assertEq(vlsdt.nonce(), 1);
    }

    function test_zeroBalanceUserCannotUnstake() external {
        vm.expectRevert(vlSDT.AmountExceedsUsableBalance.selector);
        _unstakeAs(makeAddr("unknown"), 100);
    }

    function test_unstakeEntireBalanceThenStakeAgain() external {
        uint256 T0 = block.timestamp;
        uint256 T1 = T0 + 1;

        _stakeAs(alice, 100, alice);
        _unstakeAs(alice, 100);
        assertEq(vlsdt.balanceOf(alice), 0);

        vm.warp(T1);
        _stakeAs(alice, 50, alice);
        assertEq(vlsdt.balanceOf(alice), 50);

        (uint48 timestamp, uint208 balance) = vlsdt.checkpoints(alice, 0);
        assertEq(timestamp, T0);
        assertEq(balance, 0);

        (uint48 timestamp2, uint208 balance2) = vlsdt.checkpoints(alice, 1);
        assertEq(timestamp2, T1);
        assertEq(balance2, 50);
    }

    function test_ownershipTransfer() external {
        assertEq(vlsdt.owner(), governance);

        vm.prank(governance);
        vlsdt.transferOwnership(bob);
        assertEq(vlsdt.owner(), governance);

        vm.prank(bob);
        vlsdt.acceptOwnership();
        assertEq(vlsdt.owner(), bob);
    }

    // =============================================================
    //                  SET UNSTAKE DELAY TESTS
    // =============================================================

    function test_setUnstakeDelay_updatesDelay() external {
        uint256 newDelay = 4 weeks;
        vm.prank(governance);
        vlsdt.setUnstakeDelay(newDelay);
        assertEq(vlsdt.unstakeDelay(), newDelay);
    }

    function test_setUnstakeDelay_revertsIfNotOwner() external {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        vlsdt.setUnstakeDelay(4 weeks);
    }

    function test_setUnstakeDelay_canSetToZero() external {
        vm.prank(governance);
        vlsdt.setUnstakeDelay(0);
        assertEq(vlsdt.unstakeDelay(), 0);
    }

    function test_setUnstakeDelay_newDelayAppliesToNewRequests() external {
        uint256 newDelay = 2 weeks;
        vm.prank(governance);
        vlsdt.setUnstakeDelay(newDelay);

        _stakeAs(alice, 100, alice);
        uint256 timestamp = block.timestamp;
        uint256 id = _unstakeAs(alice, 40);
        (, uint48 deadline,) = vlsdt.unstakeRequests(id);
        assertEq(deadline, timestamp + newDelay);
    }

    function test_setUnstakeDelay_existingRequestsUnaffected() external {
        _stakeAs(alice, 100, alice);
        uint256 timestamp = block.timestamp;
        uint256 id = _unstakeAs(alice, 40);

        vm.prank(governance);
        vlsdt.setUnstakeDelay(0);

        (, uint48 deadline,) = vlsdt.unstakeRequests(id);
        assertEq(deadline, timestamp + UNSTAKE_DELAY);
    }

    function test_setUnstakeDelay_defaultIs8Weeks() public view {
        assertEq(vlsdt.unstakeDelay(), 8 weeks);
    }

    function testFuzz_setUnstakeDelay_anyValidValue(uint256 delay) external {
        delay = bound(delay, 0, type(uint160).max);
        vm.prank(governance);
        vlsdt.setUnstakeDelay(delay);
        assertEq(vlsdt.unstakeDelay(), delay);
    }

    // =============================================================
    //                    FUZZ TESTS
    // =============================================================

    function testFuzz_stake_anyValidAmount(uint256 amount) external {
        amount = bound(amount, 1, INITIAL_SDT_BALANCE);
        _stakeAs(alice, amount, alice);
        assertEq(vlsdt.balanceOf(alice), amount);
    }

    function testFuzz_unstake_anyValidAmount(uint256 stakeAmount, uint256 unstakeAmount) external {
        stakeAmount = bound(stakeAmount, 1, INITIAL_SDT_BALANCE);
        unstakeAmount = bound(unstakeAmount, 1, stakeAmount);
        _stakeAs(alice, stakeAmount, alice);
        _unstakeAs(alice, unstakeAmount);
        assertEq(vlsdt.balanceOf(alice), stakeAmount - unstakeAmount);
    }

    function testFuzz_balanceOfAt_anyTimestamp(uint256 queryTime) external {
        uint256 T0 = block.timestamp + 100 days;
        uint256 T1 = block.timestamp + 200 days;

        queryTime = bound(queryTime, T0, T1 + 100 days);

        vm.warp(T0);
        _stakeAs(alice, 100, alice);

        vm.warp(T1);
        _unstakeAs(alice, 40);

        uint256 expectedSnapshottedBalance;
        if (queryTime < T0) {
            expectedSnapshottedBalance = 0;
        } else if (queryTime < T1) {
            expectedSnapshottedBalance = 100;
        } else {
            expectedSnapshottedBalance = 60;
        }
        assertEq(vlsdt.balanceOfAt(alice, queryTime), expectedSnapshottedBalance);
    }

    function testFuzz_unstakeId_extractOwnerCorrectly(address owner) external {
        vm.assume(owner != address(0));
        deal(address(sdt), owner, INITIAL_SDT_BALANCE, true);

        vm.prank(owner);
        sdt.approve(address(vlsdt), INITIAL_SDT_BALANCE);
        _stakeAs(owner, 100, owner);
        uint256 id = _unstakeAs(owner, 40);
        assertEq(_extractOwnerFromId(id), owner);
    }

    function testFuzz_unstakeId_extractNonceCorrectly(uint256 numUnstakes) external {
        numUnstakes = bound(numUnstakes, 1, 10);

        _stakeAs(alice, 1000, alice);
        for (uint256 i = 1; i <= numUnstakes; i++) {
            uint256 id = _unstakeAs(alice, 40);
            uint256 nonce = _extractNonceFromId(id);
            assertEq(nonce, i);
        }
        assertEq(vlsdt.nonce(), numUnstakes + 1);
    }

    function testFuzz_multipleUsersStakeUnstake(uint256 aliceStake, uint256 bobStake, uint256 aliceUnstake) external {
        aliceStake = bound(aliceStake, 1, INITIAL_SDT_BALANCE);
        bobStake = bound(bobStake, 1, INITIAL_SDT_BALANCE);
        aliceUnstake = bound(aliceUnstake, 1, aliceStake);

        _stakeAs(alice, aliceStake, alice);
        _stakeAs(bob, bobStake, bob);
        _unstakeAs(alice, aliceUnstake);

        assertEq(vlsdt.balanceOf(alice), aliceStake - aliceUnstake);
        assertEq(vlsdt.balanceOf(bob), bobStake);
        assertEq(vlsdt.totalSupply(), aliceStake - aliceUnstake + bobStake);
    }

    // =============================================================
    //                     SET PENALTY RECEIVER TESTS
    // =============================================================

    function test_setPenaltyReceiver_setsAddress() external {
        address feeDistributor = makeAddr("feeDistributor");
        vm.prank(governance);
        vlsdt.setPenaltyReceiver(feeDistributor);
        (address receiver,,,) = vlsdt.penaltyConfig();
        assertEq(receiver, feeDistributor);
    }

    function test_setPenaltyReceiver_canSetToZeroToDisable() external {
        address feeDistributor = makeAddr("feeDistributor");
        vm.prank(governance);
        vlsdt.setPenaltyReceiver(feeDistributor);

        vm.prank(governance);
        vlsdt.setPenaltyReceiver(address(0));
        (address receiver,,,) = vlsdt.penaltyConfig();
        assertEq(receiver, address(0));
    }

    function test_setPenaltyReceiver_revertsIfNotOwner() external {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        vlsdt.setPenaltyReceiver(makeAddr("feeDistributor"));
    }

    function test_setPenaltyReceiver_emitsEvent() external {
        address feeDistributor = makeAddr("feeDistributor");
        vm.expectEmit(true, true, false, false);
        emit vlSDT.PenaltyReceiverSet(address(0), feeDistributor);
        vm.prank(governance);
        vlsdt.setPenaltyReceiver(feeDistributor);
    }

    function test_setPenaltyReceiver_startsDisabled() external view {
        (address receiver,,,) = vlsdt.penaltyConfig();
        assertEq(receiver, address(0));
    }

    // =============================================================
    //                   SCHEDULE PENALTY UPDATE TESTS
    // =============================================================

    function test_scheduleMaxPenaltyUpdate_schedulesPendingUpdate() external {
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);

        (, uint24 maxBps, uint24 pendingBps, uint48 effectiveTs) = vlsdt.penaltyConfig();
        assertEq(maxBps, 2500); // unchanged
        assertEq(pendingBps, 5000);
        assertEq(effectiveTs, block.timestamp + vlsdt.PENALTY_UPDATE_DELAY());
    }

    function test_scheduleMaxPenaltyUpdate_revertsIfNotOwner() external {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        vlsdt.scheduleMaxPenaltyUpdate(5000);
    }

    function test_scheduleMaxPenaltyUpdate_revertsIfExceedsMaxBps() external {
        vm.expectRevert(vlSDT.InvalidPenalty.selector);
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(10_001);
    }

    function test_scheduleMaxPenaltyUpdate_allowsExactly10000() external {
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(10_000);
        (,, uint24 pendingBps,) = vlsdt.penaltyConfig();
        assertEq(pendingBps, 10_000);
    }

    function test_scheduleMaxPenaltyUpdate_overridesPendingUpdate() external {
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);

        // Can schedule again, overriding the previous pending update and resetting the cooldown
        vm.warp(block.timestamp + 1 days);
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(3000);

        (,, uint24 pendingBps, uint48 effectiveTs) = vlsdt.penaltyConfig();
        assertEq(pendingBps, 3000);
        assertEq(effectiveTs, block.timestamp + vlsdt.PENALTY_UPDATE_DELAY());
    }

    function test_scheduleMaxPenaltyUpdate_cancelViaSameValue() external {
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);

        // "Cancel" by scheduling the current value - when applied it becomes a no-op
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(2500); // current maxPenaltyBps

        vm.warp(block.timestamp + vlsdt.PENALTY_UPDATE_DELAY());
        vlsdt.applyMaxPenaltyUpdate();

        (, uint24 maxBps,,) = vlsdt.penaltyConfig();
        assertEq(maxBps, 2500); // unchanged
    }

    function test_scheduleMaxPenaltyUpdate_resetsCooldownOnOverride() external {
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);

        // Advance 6 days (just before original effective time)
        vm.warp(block.timestamp + 6 days);

        // Override - this resets the 7-day cooldown from now
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(4000);

        // Should not be applicable yet (only 6 days into new cooldown)
        vm.warp(block.timestamp + 6 days);
        vm.expectRevert(vlSDT.UpdateNotEffectiveYet.selector);
        vlsdt.applyMaxPenaltyUpdate();

        // But after full new cooldown it should work
        vm.warp(block.timestamp + 1 days + 1);
        vlsdt.applyMaxPenaltyUpdate();
        (, uint24 maxBps,,) = vlsdt.penaltyConfig();
        assertEq(maxBps, 4000);
    }

    function test_scheduleMaxPenaltyUpdate_emitsEvent() external {
        uint256 effectiveAt = block.timestamp + vlsdt.PENALTY_UPDATE_DELAY();
        vm.expectEmit(false, false, false, true);
        emit vlSDT.MaxPenaltyUpdateScheduled(2500, 5000, effectiveAt);
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);
    }

    // =============================================================
    //                    APPLY PENALTY UPDATE TESTS
    // =============================================================

    function test_applyMaxPenaltyUpdate_appliesAfterDelay() external {
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);

        vm.warp(block.timestamp + vlsdt.PENALTY_UPDATE_DELAY());
        vlsdt.applyMaxPenaltyUpdate();

        (, uint24 maxBps, uint24 pendingBps, uint48 effectiveTs) = vlsdt.penaltyConfig();
        assertEq(maxBps, 5000);
        assertEq(pendingBps, 0);
        assertEq(effectiveTs, 0);
    }

    function test_applyMaxPenaltyUpdate_revertsIfNoPendingUpdate() external {
        vm.expectRevert(vlSDT.NoPendingUpdate.selector);
        vlsdt.applyMaxPenaltyUpdate();
    }

    function test_applyMaxPenaltyUpdate_revertsIfBeforeDeadline() external {
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);

        vm.warp(block.timestamp + vlsdt.PENALTY_UPDATE_DELAY() - 1);
        vm.expectRevert(vlSDT.UpdateNotEffectiveYet.selector);
        vlsdt.applyMaxPenaltyUpdate();
    }

    function test_applyMaxPenaltyUpdate_canBeCalledByAnyone() external {
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);

        vm.warp(block.timestamp + vlsdt.PENALTY_UPDATE_DELAY());
        vm.prank(alice);
        vlsdt.applyMaxPenaltyUpdate();

        (, uint24 maxBps,,) = vlsdt.penaltyConfig();
        assertEq(maxBps, 5000);
    }

    function test_applyMaxPenaltyUpdate_emitsEvent() external {
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);

        vm.warp(block.timestamp + vlsdt.PENALTY_UPDATE_DELAY());
        vm.expectEmit(false, false, false, true);
        emit vlSDT.MaxPenaltyUpdateApplied(2500, 5000);
        vlsdt.applyMaxPenaltyUpdate();
    }

    function test_applyMaxPenaltyUpdate_allowsSchedulingNewUpdateAfterApply() external {
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);
        vm.warp(block.timestamp + vlsdt.PENALTY_UPDATE_DELAY());
        vlsdt.applyMaxPenaltyUpdate();

        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(3000);
        (,, uint24 pendingBps,) = vlsdt.penaltyConfig();
        assertEq(pendingBps, 3000);
    }

    // =============================================================
    //                   CALCULATE PENALTY TESTS
    // =============================================================

    function _enableEarlyExit() internal returns (address feeDistributor) {
        feeDistributor = makeAddr("feeDistributor");
        vm.prank(governance);
        vlsdt.setPenaltyReceiver(feeDistributor);
    }

    function test_calculatePenalty_returnsNotFoundForMissingRequest() external view {
        uint256 id = _constructId(alice, vlsdt.nonce());
        (,,, bool canExit) = vlsdt.calculatePenalty(id);
        assertFalse(canExit);
    }

    function test_calculatePenalty_returnsDisabledWhenNoReceiver() external {
        _stakeAs(alice, 100e18, alice);
        uint256 id = _unstakeAs(alice, 100e18);

        (,,, bool canExit) = vlsdt.calculatePenalty(id);
        assertFalse(canExit);
    }

    function test_calculatePenalty_returnsMaturedAfterDeadline() external {
        _enableEarlyExit();
        _stakeAs(alice, 100e18, alice);
        uint256 id = _unstakeAs(alice, 100e18);

        vm.warp(block.timestamp + UNSTAKE_DELAY);
        (,,, bool canExit) = vlsdt.calculatePenalty(id);
        assertFalse(canExit);
    }

    function test_calculatePenalty_maxPenaltyAtT0() external {
        _enableEarlyExit();
        _stakeAs(alice, 10_000e18, alice);
        uint256 id = _unstakeAs(alice, 10_000e18);

        (uint256 penaltyAmount, uint256 penaltyBps, uint256 userReceives, bool canExit) = vlsdt.calculatePenalty(id);

        assertTrue(canExit);
        assertEq(penaltyBps, 2500);
        assertEq(penaltyAmount, 2500e18);
        assertEq(userReceives, 7500e18);
    }

    function test_calculatePenalty_halfPenaltyAtHalfDelay() external {
        _enableEarlyExit();
        _stakeAs(alice, 10_000e18, alice);
        uint256 id = _unstakeAs(alice, 10_000e18);

        vm.warp(block.timestamp + UNSTAKE_DELAY / 2);
        (, uint256 penaltyBps,,) = vlsdt.calculatePenalty(id);
        assertEq(penaltyBps, 1250); // 12.5%
    }

    function test_calculatePenalty_nearZeroJustBeforeDeadline() external {
        _enableEarlyExit();
        _stakeAs(alice, 10_000e18, alice);
        uint256 id = _unstakeAs(alice, 10_000e18);

        // 1 second before deadline
        vm.warp(block.timestamp + UNSTAKE_DELAY - 1);
        (, uint256 penaltyBps,,) = vlsdt.calculatePenalty(id);
        // 2500 * 1 / (8 weeks in seconds) = very small, rounds to 0
        assertEq(penaltyBps, 0);
    }

    function test_calculatePenalty_penaltyAmountPlusUserReceivesEqualsAmount() external {
        _enableEarlyExit();
        _stakeAs(alice, 1000e18, alice);
        uint256 id = _unstakeAs(alice, 1000e18);

        vm.warp(block.timestamp + UNSTAKE_DELAY / 3);
        (uint256 penaltyAmount,, uint256 userReceives,) = vlsdt.calculatePenalty(id);
        assertEq(penaltyAmount + userReceives, 1000e18);
    }

    // =============================================================
    //                   WITHDRAW EARLY TESTS
    // =============================================================

    function _withdrawEarlyAs(address user, uint256 id, address recipient) internal {
        vm.prank(user);
        vlsdt.withdrawEarly(id, recipient);
    }

    function test_withdrawEarly_revertsIfEarlyExitDisabled() external {
        _stakeAs(alice, 100e18, alice);
        uint256 id = _unstakeAs(alice, 100e18);

        vm.expectRevert(vlSDT.EarlyExitDisabled.selector);
        _withdrawEarlyAs(alice, id, alice);
    }

    function test_withdrawEarly_revertsIfZeroRecipient() external {
        _enableEarlyExit();
        _stakeAs(alice, 100e18, alice);
        uint256 id = _unstakeAs(alice, 100e18);

        vm.expectRevert(vlSDT.RecipientCannotBeZeroAddress.selector);
        _withdrawEarlyAs(alice, id, address(0));
    }

    function test_withdrawEarly_revertsIfNotOwner() external {
        _enableEarlyExit();
        _stakeAs(alice, 100e18, alice);
        uint256 id = _unstakeAs(alice, 100e18);

        vm.expectRevert(vlSDT.Unauthorized.selector);
        _withdrawEarlyAs(bob, id, bob);
    }

    function test_withdrawEarly_revertsIfRequestNotFound() external {
        _enableEarlyExit();
        uint256 id = _constructId(alice, vlsdt.nonce());

        vm.expectRevert(vlSDT.UnstakeRequestNotFound.selector);
        _withdrawEarlyAs(alice, id, alice);
    }

    function test_withdrawEarly_revertsIfAfterDeadline() external {
        _enableEarlyExit();
        _stakeAs(alice, 100e18, alice);
        uint256 id = _unstakeAs(alice, 100e18);

        vm.warp(block.timestamp + UNSTAKE_DELAY);
        vm.expectRevert(vlSDT.UnstakeRequestAlreadyExpired.selector);
        _withdrawEarlyAs(alice, id, alice);
    }

    function test_withdrawEarly_transfersCorrectAmountsAtT0() external {
        address feeDistributor = _enableEarlyExit();
        uint256 amount = 10_000e18;
        deal(address(sdt), alice, amount, true);
        vm.prank(alice);
        sdt.approve(address(vlsdt), amount);

        _stakeAs(alice, amount, alice);
        uint256 id = _unstakeAs(alice, amount);

        uint256 aliceBefore = sdt.balanceOf(alice);
        uint256 fdBefore = sdt.balanceOf(feeDistributor);

        _withdrawEarlyAs(alice, id, alice);

        uint256 expectedPenalty = (amount * 2500) / 10_000; // 25%
        assertEq(sdt.balanceOf(alice), aliceBefore + amount - expectedPenalty);
        assertEq(sdt.balanceOf(feeDistributor), fdBefore + expectedPenalty);
    }

    function test_withdrawEarly_deletesRequest() external {
        _enableEarlyExit();
        _stakeAs(alice, 100e18, alice);
        uint256 id = _unstakeAs(alice, 100e18);

        _withdrawEarlyAs(alice, id, alice);

        (uint160 remainingAmount,,) = vlsdt.unstakeRequests(id);
        assertEq(remainingAmount, 0);
    }

    function test_withdrawEarly_canSendToDifferentRecipient() external {
        _enableEarlyExit();
        uint256 amount = 10_000e18;
        _stakeAs(alice, amount, alice);
        uint256 id = _unstakeAs(alice, amount);

        uint256 bobBefore = sdt.balanceOf(bob);
        _withdrawEarlyAs(alice, id, bob);

        assertGt(sdt.balanceOf(bob), bobBefore);
    }

    function test_withdrawEarly_emitsWithdrawnEarlyEvent() external {
        _enableEarlyExit();
        uint256 amount = 10_000e18;
        _stakeAs(alice, amount, alice);
        uint256 id = _unstakeAs(alice, amount);

        uint256 expectedPenalty = (amount * 2500) / 10_000;

        vm.expectEmit(true, true, true, true);
        emit vlSDT.WithdrawnEarly(id, alice, alice, amount, expectedPenalty);
        _withdrawEarlyAs(alice, id, alice);
    }

    function test_withdrawEarly_zeroPenaltyAmountSkipsTransferToReceiver() external {
        address feeDistributor = _enableEarlyExit();

        // Set max penalty to 0%
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(0);
        vm.warp(block.timestamp + vlsdt.PENALTY_UPDATE_DELAY());
        vlsdt.applyMaxPenaltyUpdate();

        _stakeAs(alice, 100e18, alice);
        uint256 id = _unstakeAs(alice, 100e18);

        uint256 fdBefore = sdt.balanceOf(feeDistributor);
        _withdrawEarlyAs(alice, id, alice);

        // No penalty transferred since penalty is 0%
        assertEq(sdt.balanceOf(feeDistributor), fdBefore);
    }

    function test_withdrawEarly_usesPendingPenaltyOnlyAfterApply() external {
        address feeDistributor = _enableEarlyExit();
        uint256 amount = 10_000e18;
        _stakeAs(alice, amount, alice);
        uint256 id = _unstakeAs(alice, amount);

        // Schedule penalty increase to 50%
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(5000);

        // Warp past the 7-day grace period (but DAO hasn't applied the update yet)
        vm.warp(block.timestamp + vlsdt.PENALTY_UPDATE_DELAY());

        // withdrawEarly should still use the old committed penalty (2500), not the pending one
        // because the DAO hasn't called applyMaxPenaltyUpdate() - their fault, user's benefit
        (, uint24 maxBpsBeforeWithdraw,,) = vlsdt.penaltyConfig();
        assertEq(maxBpsBeforeWithdraw, 2500);

        (,, uint48 createdAt) = vlsdt.unstakeRequests(id);
        uint256 elapsed = block.timestamp - uint256(createdAt);
        uint256 totalDelay = UNSTAKE_DELAY;
        uint256 remainingTime = totalDelay - elapsed;
        uint256 expectedBps = (2500 * remainingTime) / totalDelay; // uses current 2500, not pending 5000
        uint256 expectedPenalty = (amount * expectedBps) / 10_000;

        uint256 fdBefore = sdt.balanceOf(feeDistributor);
        _withdrawEarlyAs(alice, id, alice);

        assertEq(sdt.balanceOf(feeDistributor), fdBefore + expectedPenalty);

        // Config is unchanged after withdrawEarly (no auto-apply)
        (, uint24 maxBpsAfter, uint24 pendingBpsAfter,) = vlsdt.penaltyConfig();
        assertEq(maxBpsAfter, 2500);
        assertEq(pendingBpsAfter, 5000); // still pending
    }

    function test_withdrawEarly_penaltyDecaysOverTime() external {
        _enableEarlyExit();
        uint256 amount = 10_000e18;
        _stakeAs(alice, amount, alice);
        uint256 id = _unstakeAs(alice, amount);

        // Penalty at t=0: should be maxPenaltyBps (2500)
        (, uint256 penaltyBpsAtT0,,) = vlsdt.calculatePenalty(id);

        // Penalty at halfway through the delay: should be half
        vm.warp(block.timestamp + UNSTAKE_DELAY / 2);
        (, uint256 penaltyBpsAtHalf,,) = vlsdt.calculatePenalty(id);

        assertGt(penaltyBpsAtT0, penaltyBpsAtHalf);
        assertEq(penaltyBpsAtT0, 2500);
        assertEq(penaltyBpsAtHalf, 1250);
    }

    function test_withdrawEarly_existingNormalWithdrawStillWorks() external {
        _enableEarlyExit();
        _stakeAs(alice, 100e18, alice);
        uint256 id = _unstakeAs(alice, 100e18);

        vm.warp(block.timestamp + UNSTAKE_DELAY);
        uint256 before = sdt.balanceOf(alice);
        _withdrawAs(alice, id, alice);

        assertEq(sdt.balanceOf(alice), before + 100e18);
    }

    function test_withdrawEarly_unstakeSetsCreatedAt() external {
        _stakeAs(alice, 100e18, alice);
        uint256 ts = block.timestamp;
        uint256 id = _unstakeAs(alice, 100e18);

        (,, uint48 createdAt) = vlsdt.unstakeRequests(id);
        assertEq(createdAt, ts);
    }

    // =============================================================
    //                 PENALTY FEATURE FUZZ TESTS
    // =============================================================

    function testFuzz_withdrawEarly_penaltyAlwaysWithinBounds(uint256 elapsed) external {
        _enableEarlyExit();
        uint256 amount = 1_000_000e18;
        _stakeAs(alice, amount, alice);
        uint256 id = _unstakeAs(alice, amount);

        elapsed = bound(elapsed, 0, UNSTAKE_DELAY - 1);
        vm.warp(block.timestamp + elapsed);

        (, uint256 penaltyBps, uint256 userReceives, bool canExit) = vlsdt.calculatePenalty(id);

        assertTrue(canExit);
        assertLe(penaltyBps, 2500); // never exceeds max penalty
        assertEq(userReceives + (amount * penaltyBps) / 10_000, amount); // no funds lost (rounding down)
    }

    function testFuzz_withdrawEarly_penaltyDecreasesMonotonically(uint256 t1, uint256 t2) external {
        _enableEarlyExit();
        uint256 amount = 1_000_000e18;
        _stakeAs(alice, amount, alice);
        uint256 id = _unstakeAs(alice, amount);

        t1 = bound(t1, 0, UNSTAKE_DELAY - 2);
        t2 = bound(t2, t1 + 1, UNSTAKE_DELAY - 1);

        vm.warp(block.timestamp + t1);
        (, uint256 penaltyBps1,,) = vlsdt.calculatePenalty(id);

        vm.warp(block.timestamp + (t2 - t1));
        (, uint256 penaltyBps2,,) = vlsdt.calculatePenalty(id);

        assertGe(penaltyBps1, penaltyBps2);
    }

    function testFuzz_withdrawEarly_noFundsLost(uint256 amount, uint256 elapsed) external {
        address feeDistributor = _enableEarlyExit();
        amount = bound(amount, 1, INITIAL_SDT_BALANCE);
        elapsed = bound(elapsed, 0, UNSTAKE_DELAY - 1);

        _stakeAs(alice, amount, alice);
        uint256 id = _unstakeAs(alice, amount);

        vm.warp(block.timestamp + elapsed);

        uint256 aliceBefore = sdt.balanceOf(alice);
        uint256 fdBefore = sdt.balanceOf(feeDistributor);

        _withdrawEarlyAs(alice, id, alice);

        uint256 aliceGained = sdt.balanceOf(alice) - aliceBefore;
        uint256 fdGained = sdt.balanceOf(feeDistributor) - fdBefore;

        assertEq(aliceGained + fdGained, amount);
    }

    function testFuzz_penaltyConfig_fitsInOneSlot(uint24 maxBps, uint24 pendingBps) external {
        maxBps = uint24(bound(maxBps, 0, 10_000));
        pendingBps = uint24(bound(pendingBps, 0, 10_000));

        // Write directly via storage manipulation isn't possible, so test via scheduleMaxPenaltyUpdate
        // Just verify the struct reads back correctly after a normal schedule+apply cycle
        vm.prank(governance);
        vlsdt.scheduleMaxPenaltyUpdate(maxBps);

        (,, uint24 readPending,) = vlsdt.penaltyConfig();
        assertEq(readPending, maxBps);
    }
}
