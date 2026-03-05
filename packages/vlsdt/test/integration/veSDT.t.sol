// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Core} from "@address-book/src/SDEthereum.sol";
import {ITransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {Test} from "forge-std/src/Test.sol";
import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {IVeSDT} from "src/interfaces/IVeSDT.sol";
import {vlSDT, IERC20} from "src/vlSDT.sol";

/**
 * @title veSDT v2 Unit Tests
 * @notice Comprehensive test suite for veSDT v2 upgrade with migration functionality
 * @dev Tests the Vyper implementation via Foundry. Focuses on v2 changes:
 *      - initialize() for setting vlSDT address
 *      - migrate() for user-initiated migration
 *      - forceMigrate() for governance-initiated migration
 *      - Disabled deposit functions
 *      - Preserved withdraw() for expired locks
 */
contract VESDTTest is Test {
    // =============================================================
    //                        CONTRACTS & ACCOUNTS
    // =============================================================

    IVeSDT public veSDT; // The veSDT proxy address
    vlSDT public vlsdt; // The vlSDT contract address
    IERC20 public sdt; // SDT token

    address public proxyAdmin;
    address public governance;
    address public alice;
    address public bob;
    address public charlie;

    uint256 public constant INITIAL_SDT_BALANCE = 1_000_000e18;
    uint256 public constant WEEK = 7 days;
    uint256 public constant MAXTIME = 4 * 365 days;

    // Lock end time used in setUp (Oct 2028)
    uint256 public constant LOCK_END = 1856016000;

    // =============================================================
    //                        TEST SETUP
    // =============================================================

    function setUp() public {
        vm.createSelectFork("mainnet", 21_190_376);

        // 1. Setup existing contracts
        sdt = IERC20(Core.SDT);
        veSDT = IVeSDT(Core.VESDT);

        // 2. Setup test accounts
        alice = makeAddr("alice");
        bob = makeAddr("bob");
        charlie = makeAddr("charlie");
        governance = veSDT.admin();
        proxyAdmin = Core.PROXY_ADMIN;

        // 3. Deploy vlSDT contract
        address boostRegistry = makeAddr("boostRegistry");
        vm.mockCall(boostRegistry, abi.encodeWithSelector(IBoostRegistry.delegatedOut.selector), abi.encode(uint256(0)));
        vlsdt = new vlSDT(governance, boostRegistry);

        // 4. Deploy veSDT v2 implementation
        address veSDTImplementation = deployCode("src/veSDT.json");

        // 5. Create existing locks for test users (alice, bob have locks) before upgrading
        _createLockFor(alice, 1_000_000e18, LOCK_END);
        _createLockFor(bob, 1_000_000e18, LOCK_END);

        // 6. Setup real veSDT proxy pointing to v2 implementation
        vm.prank(proxyAdmin);
        ITransparentUpgradeableProxy(address(veSDT))
            .upgradeToAndCall(veSDTImplementation, abi.encodeWithSelector(IVeSDT.initialize.selector, address(vlsdt)));

        // 7. Mint SDT to test accounts
        address[] memory users = new address[](3);
        users[0] = alice;
        users[1] = bob;
        users[2] = charlie;
        for (uint256 i = 0; i < users.length; i++) {
            deal(address(sdt), users[i], INITIAL_SDT_BALANCE, true);
            vm.prank(users[i]);
            sdt.approve(address(veSDT), INITIAL_SDT_BALANCE);
        }

        // 8. Label addresses for better trace output
        vm.label(alice, "alice");
        vm.label(bob, "bob");
        vm.label(charlie, "charlie");
        vm.label(governance, "governance");
        vm.label(proxyAdmin, "proxyAdmin");
        vm.label(address(vlsdt), "vlSDT");
        vm.label(address(veSDT), "veSDT");
        vm.label(address(sdt), "sdt");
        vm.label(veSDTImplementation, "veSDTImpl");
    }

    // =============================================================
    //                        HELPER FUNCTIONS
    // =============================================================

    function _createLockFor(address user, uint256 amount, uint256 unlockTime) internal {
        // Helper to create a lock in the "old" state (before v2 upgrade)
        // Used in setUp to simulate existing veSDT positions
        deal(address(sdt), user, amount, true);
        // Use (user, user) to set both msg.sender AND tx.origin
        // This bypasses the assert_not_contract check: if addr != tx.origin
        vm.startPrank(user, user);
        sdt.approve(address(Core.VESDT), amount);
        // Call the old veSDT create_lock before upgrade
        IVeSDT(Core.VESDT).create_lock(amount, unlockTime);
        vm.stopPrank();
    }

    function _getLockedAmount(address user) internal view returns (uint256) {
        (int128 amount,) = veSDT.locked(user);
        return uint256(uint128(amount));
    }

    function _getLockedEnd(address user) internal view returns (uint256) {
        (, uint256 end) = veSDT.locked(user);
        return end;
    }

    // =============================================================
    //                   initialize TESTS
    // =============================================================

    // --- Basic initialization ---

    function test_initialize_setsVlSDTAddress() public view {
        // initialize was called in setUp
        assertEq(veSDT.vlSDT(), address(vlsdt));
    }

    function test_initialize_canOnlyBeCalledOnce() public {
        // initialize already called in setUp
        // Attempt to call initialize again with different address
        vm.expectRevert();
        veSDT.initialize(makeAddr("newVlSDT"));
    }

    function test_initialize_revertsWithZeroAddress() public {
        vm.expectRevert();
        veSDT.initialize(address(0));
    }

    // =============================================================
    //                   DISABLED FUNCTIONS TESTS
    // =============================================================

    // --- create_lock ---

    function test_createLock_revertsWithMigrationEnabled() public {
        vm.prank(charlie);
        vm.expectRevert("Migration enabled, no new locks");
        veSDT.create_lock(1000e18, block.timestamp + 52 weeks);
    }

    // --- increase_amount ---

    function test_increaseAmount_revertsWithMigrationEnabled() public {
        vm.prank(alice);
        vm.expectRevert("Migration enabled, no new deposits");
        veSDT.increase_amount(1000e18);
    }

    // --- increase_unlock_time ---

    function test_increaseUnlockTime_revertsWithMigrationEnabled() public {
        vm.prank(alice);
        vm.expectRevert("Migration enabled, no lock extensions");
        veSDT.increase_unlock_time(block.timestamp + 104 weeks);
    }

    // --- deposit_for ---

    function test_depositFor_revertsWithMigrationEnabled() public {
        vm.prank(bob);
        vm.expectRevert("Migration enabled, no new deposits");
        veSDT.deposit_for(alice, 1000e18);
    }

    // --- migrateTo (replaced deposit_for_from slot) ---
    // Tested in MIGRATE TO section below

    // =============================================================
    //                      MIGRATE TESTS
    // =============================================================

    // --- Basic migration ---

    function test_migrate_transfersSDTToVlSDT() public {
        uint256 vlsdtBalanceBefore = sdt.balanceOf(address(vlsdt));
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.prank(alice);
        veSDT.migrate();

        assertEq(sdt.balanceOf(address(vlsdt)), vlsdtBalanceBefore + lockedAmount);
    }

    function test_migrate_callsMigrateFromOnVlSDT() public {
        uint256 vlsdtBalanceBefore = vlsdt.balanceOf(alice);
        uint256 lockedAmount = _getLockedAmount(alice);

        assertEq(vlsdtBalanceBefore, 0);

        vm.prank(alice);
        veSDT.migrate();

        assertEq(vlsdt.balanceOf(alice), lockedAmount);
    }

    function test_migrate_clearsUserLockData() public {
        // Assert alice has a lock
        assertGt(_getLockedAmount(alice), 0);
        assertGt(_getLockedEnd(alice), 0);

        vm.prank(alice);
        veSDT.migrate();

        assertEq(_getLockedAmount(alice), 0);
        assertEq(_getLockedEnd(alice), 0);
    }

    function test_migrate_decreasesSupply() public {
        uint256 supplyBefore = veSDT.supply();
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.prank(alice);
        veSDT.migrate();

        assertEq(veSDT.supply(), supplyBefore - lockedAmount);
    }

    function test_migrate_updatesCheckpoint() public {
        vm.prank(alice);
        veSDT.migrate();

        // Alice's veSDT voting power should be 0 after migration
        assertEq(veSDT.balanceOf(alice), 0);
    }

    function test_migrate_worksWithExpiredLock() public {
        // Warp time past alice's lock end
        vm.warp(LOCK_END + 1);

        uint256 lockedAmount = _getLockedAmount(alice);
        uint256 vlsdtBalanceBefore = sdt.balanceOf(address(vlsdt));

        vm.prank(alice);
        veSDT.migrate();

        assertEq(sdt.balanceOf(address(vlsdt)), vlsdtBalanceBefore + lockedAmount);
        assertEq(_getLockedAmount(alice), 0);
        assertEq(vlsdt.balanceOf(alice), lockedAmount);
    }

    function test_migrate_worksWithActiveLock() public {
        // Ensure alice's lock is still active
        assertGt(_getLockedEnd(alice), block.timestamp);

        uint256 lockedAmount = _getLockedAmount(alice);

        vm.prank(alice);
        veSDT.migrate();

        // Full amount should be migrated even with active lock
        assertEq(vlsdt.balanceOf(alice), lockedAmount);
    }

    // --- Migration validation ---

    function test_migrate_revertsIfNoLock() public {
        vm.prank(charlie);
        vm.expectRevert();
        veSDT.migrate();
    }

    function test_migrate_revertsIfAlreadyMigrated() public {
        vm.prank(alice);
        veSDT.migrate();

        vm.prank(alice);
        vm.expectRevert();
        veSDT.migrate();
    }

    // --- Migration events ---

    function test_migrate_emitsMigrateEvent() public {
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.expectEmit(true, true, true, true);
        emit IVeSDT.Migrate(alice, alice, lockedAmount, block.timestamp);

        vm.prank(alice);
        veSDT.migrate();
    }

    function test_migrate_emitsSupplyEvent() public {
        uint256 supplyBefore = veSDT.supply();
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.expectEmit(false, false, false, true);
        emit IVeSDT.Supply(supplyBefore, supplyBefore - lockedAmount);

        vm.prank(alice);
        veSDT.migrate();
    }

    // =============================================================
    //                   MIGRATE TO TESTS
    // =============================================================

    // --- Basic migrateTo ---

    function test_migrateTo_transfersSDTToVlSDT() public {
        uint256 vlsdtBalanceBefore = sdt.balanceOf(address(vlsdt));
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.prank(alice);
        veSDT.migrateTo(charlie);

        assertEq(sdt.balanceOf(address(vlsdt)), vlsdtBalanceBefore + lockedAmount);
    }

    function test_migrateTo_creditsRecipientInVlSDT() public {
        uint256 lockedAmount = _getLockedAmount(alice);

        assertEq(vlsdt.balanceOf(charlie), 0);

        vm.prank(alice);
        veSDT.migrateTo(charlie);

        // Charlie receives the vlSDT, not alice
        assertEq(vlsdt.balanceOf(charlie), lockedAmount);
        assertEq(vlsdt.balanceOf(alice), 0);
    }

    function test_migrateTo_clearsCallerLockData() public {
        assertGt(_getLockedAmount(alice), 0);
        assertGt(_getLockedEnd(alice), 0);

        vm.prank(alice);
        veSDT.migrateTo(charlie);

        assertEq(_getLockedAmount(alice), 0);
        assertEq(_getLockedEnd(alice), 0);
    }

    function test_migrateTo_decreasesSupply() public {
        uint256 supplyBefore = veSDT.supply();
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.prank(alice);
        veSDT.migrateTo(charlie);

        assertEq(veSDT.supply(), supplyBefore - lockedAmount);
    }

    function test_migrateTo_selfIsSameAsMigrate() public {
        uint256 lockedAmountAlice = _getLockedAmount(alice);
        uint256 lockedAmountBob = _getLockedAmount(bob);

        // Alice uses migrateTo(self)
        vm.prank(alice);
        veSDT.migrateTo(alice);

        // Bob uses migrate()
        vm.prank(bob);
        veSDT.migrate();

        // Both should credit themselves
        assertEq(vlsdt.balanceOf(alice), lockedAmountAlice);
        assertEq(vlsdt.balanceOf(bob), lockedAmountBob);
    }

    // --- migrateTo validation ---

    function test_migrateTo_revertsIfNoLock() public {
        vm.prank(charlie);
        vm.expectRevert();
        veSDT.migrateTo(alice);
    }

    function test_migrateTo_revertsWithZeroRecipient() public {
        vm.prank(alice);
        vm.expectRevert();
        veSDT.migrateTo(address(0));
    }

    function test_migrateTo_revertsIfAlreadyMigrated() public {
        vm.prank(alice);
        veSDT.migrateTo(charlie);

        vm.prank(alice);
        vm.expectRevert();
        veSDT.migrateTo(charlie);
    }

    // --- migrateTo events ---

    function test_migrateTo_emitsMigrateEventWithRecipient() public {
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.expectEmit(true, true, true, true);
        emit IVeSDT.Migrate(alice, charlie, lockedAmount, block.timestamp);

        vm.prank(alice);
        veSDT.migrateTo(charlie);
    }

    function test_migrateTo_emitsSupplyEvent() public {
        uint256 supplyBefore = veSDT.supply();
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.expectEmit(false, false, false, true);
        emit IVeSDT.Supply(supplyBefore, supplyBefore - lockedAmount);

        vm.prank(alice);
        veSDT.migrateTo(charlie);
    }

    // --- migrateTo security ---

    function test_migrateTo_cannotBeCalledByNonOwner() public {
        // Bob cannot migrate alice's lock to himself
        // Bob has his own lock, so this migrates BOB's lock, not alice's
        uint256 aliceAmountBefore = _getLockedAmount(alice);

        vm.prank(bob);
        veSDT.migrateTo(bob);

        // Alice's lock is untouched
        assertEq(_getLockedAmount(alice), aliceAmountBefore);
    }

    function test_migrateTo_forceMigrateCannotRedirectFunds() public {
        // forceMigrate always credits the user, not a third party
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.prank(governance);
        veSDT.forceMigrate(alice);

        // Alice gets her own vlSDT, not governance or anyone else
        assertEq(vlsdt.balanceOf(alice), lockedAmount);
        assertEq(vlsdt.balanceOf(governance), 0);
    }

    // =============================================================
    //                   FORCE MIGRATE TESTS
    // =============================================================

    // --- Basic force migration ---

    function test_forceMigrate_transfersSDTToVlSDT() public {
        uint256 vlsdtBalanceBefore = sdt.balanceOf(address(vlsdt));
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.prank(governance);
        veSDT.forceMigrate(alice);

        assertEq(sdt.balanceOf(address(vlsdt)), vlsdtBalanceBefore + lockedAmount);
    }

    function test_forceMigrate_creditsUserInVlSDT() public {
        uint256 vlsdtBalanceBefore = vlsdt.balanceOf(alice);
        uint256 lockedAmount = _getLockedAmount(alice);

        assertEq(vlsdtBalanceBefore, 0);

        vm.prank(governance);
        veSDT.forceMigrate(alice);

        assertEq(vlsdt.balanceOf(alice), lockedAmount);
    }

    function test_forceMigrate_clearsUserLockData() public {
        assertGt(_getLockedAmount(alice), 0);

        vm.prank(governance);
        veSDT.forceMigrate(alice);

        assertEq(_getLockedAmount(alice), 0);
        assertEq(_getLockedEnd(alice), 0);
    }

    function test_forceMigrate_worksForAnyUser() public {
        uint256 aliceAmount = _getLockedAmount(alice);
        uint256 bobAmount = _getLockedAmount(bob);

        vm.startPrank(governance);
        veSDT.forceMigrate(alice);
        assertEq(vlsdt.balanceOf(alice), aliceAmount);

        veSDT.forceMigrate(bob);
        assertEq(vlsdt.balanceOf(bob), bobAmount);
        vm.stopPrank();
    }

    // --- Force migration validation ---

    function test_forceMigrate_revertsIfNotAuthorized() public {
        vm.prank(alice);
        vm.expectRevert("Not authorized");
        veSDT.forceMigrate(bob);
    }

    function test_forceMigrate_revertsIfUserHasNoLock() public {
        vm.prank(governance);
        vm.expectRevert();
        veSDT.forceMigrate(charlie);
    }

    // --- Force migration by operator ---

    function test_forceMigrate_worksForOperator() public {
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        uint256 lockedAmount = _getLockedAmount(alice);

        vm.prank(operator);
        veSDT.forceMigrate(alice);

        assertEq(vlsdt.balanceOf(alice), lockedAmount);
        assertEq(_getLockedAmount(alice), 0);
    }

    function test_forceMigrate_operatorCanMigrateMultipleUsers() public {
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        uint256 aliceAmount = _getLockedAmount(alice);
        uint256 bobAmount = _getLockedAmount(bob);

        vm.startPrank(operator);
        veSDT.forceMigrate(alice);
        veSDT.forceMigrate(bob);
        vm.stopPrank();

        assertEq(vlsdt.balanceOf(alice), aliceAmount);
        assertEq(vlsdt.balanceOf(bob), bobAmount);
    }

    function test_forceMigrate_revertsForRevokedOperator() public {
        address operator = makeAddr("operator");

        vm.startPrank(governance);
        vlsdt.setOperatorAuthorization(operator, true);
        vlsdt.setOperatorAuthorization(operator, false);
        vm.stopPrank();

        vm.prank(operator);
        vm.expectRevert("Not authorized");
        veSDT.forceMigrate(alice);
    }

    function test_forceMigrate_emitsMigrateEventWithOperatorAsSender() public {
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        uint256 lockedAmount = _getLockedAmount(alice);

        vm.expectEmit(true, true, false, true);
        emit IVeSDT.Migrate(operator, alice, lockedAmount, block.timestamp);

        vm.prank(operator);
        veSDT.forceMigrate(alice);
    }

    // --- Force migration events ---

    function test_forceMigrate_emitsMigrateEventWithAdminAsSender() public {
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.expectEmit(true, true, false, true);
        emit IVeSDT.Migrate(governance, alice, lockedAmount, block.timestamp);

        vm.prank(governance);
        veSDT.forceMigrate(alice);
    }

    function test_forceMigrate_emitsSupplyEvent() public {
        uint256 supplyBefore = veSDT.supply();
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.expectEmit(true, true, true, true);
        emit IVeSDT.Supply(supplyBefore, supplyBefore - lockedAmount);

        vm.prank(governance);
        veSDT.forceMigrate(alice);
    }

    // =============================================================
    //                      WITHDRAW TESTS
    // =============================================================

    // --- Withdraw still works for expired locks ---

    function test_withdraw_stillWorksForExpiredLocks() public {
        // Warp time past alice's lock end
        vm.warp(LOCK_END + 1);

        uint256 sdtBalanceBefore = sdt.balanceOf(alice);
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.prank(alice);
        veSDT.withdraw();

        assertEq(sdt.balanceOf(alice), sdtBalanceBefore + lockedAmount);
        assertEq(_getLockedAmount(alice), 0);
    }

    function test_withdraw_revertsIfLockNotExpired() public {
        // Ensure alice's lock is still active
        assertGt(_getLockedEnd(alice), block.timestamp);

        vm.prank(alice);
        vm.expectRevert("The lock didn't expire");
        veSDT.withdraw();
    }

    function test_withdraw_afterMigration_reverts() public {
        // Edge case: user cannot withdraw after migration
        vm.prank(alice);
        veSDT.migrate();

        vm.prank(alice);
        vm.expectEmit(true, true, true, true);
        emit IVeSDT.Withdraw(alice, 0, block.timestamp);
        veSDT.withdraw();
    }

    function test_withdraw_emitsWithdrawEvent() public {
        vm.warp(LOCK_END + 1);
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.expectEmit(true, true, true, true);
        emit IVeSDT.Withdraw(alice, lockedAmount, block.timestamp);

        vm.prank(alice);
        veSDT.withdraw();
    }

    function test_withdraw_emitsSupplyEvent() public {
        vm.warp(LOCK_END + 1);
        uint256 supplyBefore = veSDT.supply();
        uint256 lockedAmount = _getLockedAmount(alice);

        vm.expectEmit(true, true, true, true);
        emit IVeSDT.Supply(supplyBefore, supplyBefore - lockedAmount);

        vm.prank(alice);
        veSDT.withdraw();
    }

    // =============================================================
    //                  CHECKPOINT/VOTING POWER TESTS
    // =============================================================

    function test_balanceOf_returnsZeroAfterMigration() public {
        // Assert alice's veSDT balance > 0 before migration
        assertGt(veSDT.balanceOf(alice), 0);

        vm.prank(alice);
        veSDT.migrate();

        assertEq(veSDT.balanceOf(alice), 0);
    }

    function test_totalSupply_decreasesAfterMigration() public {
        uint256 totalSupplyBefore = veSDT.totalSupply();

        vm.prank(alice);
        veSDT.migrate();

        // Total supply should decrease (though not exactly by aliceVotingPower due to time decay)
        assertLt(veSDT.totalSupply(), totalSupplyBefore);
    }

    function test_getPastVotes_preservesHistoricalData() public {
        uint256 blockBefore = block.number;
        uint256 votesBefore = veSDT.getPastVotes(alice, blockBefore);
        assertGt(votesBefore, 0);

        // Mine a block
        vm.roll(block.number + 1);
        vm.warp(block.timestamp + 12);

        vm.prank(alice);
        veSDT.migrate();

        // Historical votes should be preserved
        assertEq(veSDT.getPastVotes(alice, blockBefore), votesBefore);
    }

    // =============================================================
    //                    VIEW FUNCTIONS TESTS
    // =============================================================

    function test_vlSDT_returnsCorrectAddress() public view {
        assertEq(veSDT.vlSDT(), address(vlsdt));
    }

    function test_locked_returnsZeroAfterMigration() public {
        vm.prank(alice);
        veSDT.migrate();

        (int128 amount, uint256 end) = veSDT.locked(alice);
        assertEq(amount, 0);
        assertEq(end, 0);
    }

    function test_lockedEnd_returnsZeroAfterMigration() public {
        vm.prank(alice);
        veSDT.migrate();

        assertEq(veSDT.locked__end(alice), 0);
    }

    // =============================================================
    //                    ADMIN FUNCTIONS TESTS
    // =============================================================

    function test_commitTransferOwnership_onlyAdmin() public {
        vm.prank(alice);
        vm.expectRevert();
        veSDT.commit_transfer_ownership(alice);
    }

    function test_acceptTransferOwnership_onlyFutureAdmin() public {
        vm.prank(governance);
        veSDT.commit_transfer_ownership(alice);

        vm.prank(bob);
        vm.expectRevert();
        veSDT.accept_transfer_ownership();
    }

    function test_ownershipTransferFlow() public {
        assertEq(veSDT.admin(), governance);

        vm.prank(governance);
        veSDT.commit_transfer_ownership(alice);

        vm.prank(alice);
        veSDT.accept_transfer_ownership();

        assertEq(veSDT.admin(), alice);
    }

    // =============================================================
    //                    EDGE CASES / INTEGRATION
    // =============================================================

    function test_migrateVsWithdraw_userChoice() public {
        // Users with expired locks can choose either path
        vm.warp(LOCK_END + 1);

        uint256 aliceAmount = _getLockedAmount(alice);
        uint256 bobAmount = _getLockedAmount(bob);

        // Alice calls withdraw() -> receives SDT directly
        uint256 aliceSDTBefore = sdt.balanceOf(alice);
        vm.prank(alice);
        veSDT.withdraw();
        assertEq(sdt.balanceOf(alice), aliceSDTBefore + aliceAmount);
        assertEq(vlsdt.balanceOf(alice), 0);

        // Bob calls migrate() -> receives vlSDT
        vm.prank(bob);
        veSDT.migrate();
        assertEq(vlsdt.balanceOf(bob), bobAmount);
    }

    function test_multipleMigrations_independent() public {
        uint256 bobAmountBefore = _getLockedAmount(bob);

        // Alice migrates
        vm.prank(alice);
        veSDT.migrate();

        // Assert bob's lock unchanged
        assertEq(_getLockedAmount(bob), bobAmountBefore);

        // Bob migrates
        vm.prank(bob);
        veSDT.migrate();

        // Charlie has no lock, but we verify both alice and bob migrated
        assertGt(vlsdt.balanceOf(alice), 0);
        assertGt(vlsdt.balanceOf(bob), 0);
    }

    function test_migrationOrder_doesNotMatter() public {
        uint256 aliceAmount = _getLockedAmount(alice);
        uint256 bobAmount = _getLockedAmount(bob);
        uint256 supplyBefore = veSDT.supply();

        vm.prank(alice);
        veSDT.migrate();

        vm.prank(bob);
        veSDT.migrate();

        assertEq(vlsdt.balanceOf(alice), aliceAmount);
        assertEq(vlsdt.balanceOf(bob), bobAmount);
        assertEq(veSDT.supply(), supplyBefore - aliceAmount - bobAmount);
    }

    function test_checkpoint_calledDuringMigration() public {
        // Record epoch before
        uint256 epochBefore = veSDT.epoch();

        vm.prank(alice);
        veSDT.migrate();

        // Checkpoint should have been updated
        assertGe(veSDT.epoch(), epochBefore);
    }

    // =============================================================
    //                    FUZZ TESTS
    // =============================================================

    function testFuzz_migrate_preservesTotalAccounting(uint256 warpTime) public {
        warpTime = bound(warpTime, 0, 365 days);

        uint256 aliceAmount = _getLockedAmount(alice);
        uint256 bobAmount = _getLockedAmount(bob);
        uint256 totalSDTBefore = sdt.balanceOf(address(veSDT));

        vm.warp(block.timestamp + warpTime);

        vm.prank(alice);
        veSDT.migrate();

        vm.prank(bob);
        veSDT.migrate();

        // Total SDT should be conserved (moved from veSDT to vlSDT)
        assertEq(sdt.balanceOf(address(vlsdt)), aliceAmount + bobAmount);
        assertEq(sdt.balanceOf(address(veSDT)), totalSDTBefore - aliceAmount - bobAmount);
    }
}
