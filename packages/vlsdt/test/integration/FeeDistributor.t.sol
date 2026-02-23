// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {Core} from "@address-book/src/SDEthereum.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {FeeDistributor} from "src/FeeDistributor.sol";
import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {vlSDT} from "src/vlSDT.sol";

contract VlSDTFeeDistributorTest is Test {
    ////////////////////////////////////////////////////////////////
    /// --- CONTRACTS & ACCOUNTS
    ////////////////////////////////////////////////////////////////

    FeeDistributor internal feeDistributor;
    vlSDT internal vlsdt;
    IERC20 internal sdt;
    IERC20 internal rewardToken;

    address internal alice;
    address internal bob;
    address internal charlie;
    address internal governance;
    address internal emergencyAddress;

    uint256 internal constant INITIAL_SDT_BALANCE = 1_000_000e18;
    uint256 internal constant INITIAL_REWARD_BALANCE = 100_000e18;
    uint256 internal constant EPOCH_DURATION = 7 days;
    uint256 internal constant TOKEN_CHECKPOINT_DEADLINE = 1 days;
    uint256 internal constant MAX_CLAIM_EPOCHS = 50;
    uint256 internal constant MAX_CHECKPOINT_EPOCHS = 20;

    ////////////////////////////////////////////////////////////////
    /// --- TEST SETUP
    ////////////////////////////////////////////////////////////////

    function setUp() external {
        vm.createSelectFork("mainnet", 24_190_376);

        // 1. Setup test accounts
        alice = makeAddr("alice");
        bob = makeAddr("bob");
        charlie = makeAddr("charlie");
        governance = Core.GOVERNANCE;
        emergencyAddress = makeAddr("emergencyAddress");

        // 2. Get SDT token (used for both staking and rewards in this test)
        sdt = IERC20(Core.SDT);
        rewardToken = sdt;

        // 3. Deploy vlSDT
        address boostRegistry = makeAddr("boostRegistry");
        vm.mockCall(boostRegistry, abi.encodeWithSelector(IBoostRegistry.delegatedOut.selector), abi.encode(uint256(0)));
        vlsdt = new vlSDT(governance, boostRegistry);

        // 4. Deploy FeeDistributor
        feeDistributor = new FeeDistributor(address(vlsdt), address(rewardToken), governance, emergencyAddress);

        // 5. Fund test accounts with SDT
        deal(address(sdt), alice, INITIAL_SDT_BALANCE, true);
        deal(address(sdt), bob, INITIAL_SDT_BALANCE, true);
        deal(address(sdt), charlie, INITIAL_SDT_BALANCE, true);

        // 6. Fund for reward deposits
        deal(address(rewardToken), address(this), INITIAL_REWARD_BALANCE, true);

        // 7. Approvals
        vm.prank(alice);
        sdt.approve(address(vlsdt), type(uint256).max);
        vm.prank(bob);
        sdt.approve(address(vlsdt), type(uint256).max);
        vm.prank(charlie);
        sdt.approve(address(vlsdt), type(uint256).max);
        rewardToken.approve(address(feeDistributor), type(uint256).max);

        // 8. Label addresses
        vm.label(alice, "alice");
        vm.label(bob, "bob");
        vm.label(charlie, "charlie");
        vm.label(governance, "governance");
        vm.label(emergencyAddress, "emergencyAddress");
        vm.label(address(vlsdt), "vlSDT");
        vm.label(address(feeDistributor), "FeeDistributor");
        vm.label(address(sdt), "SDT");
    }

    ////////////////////////////////////////////////////////////////
    /// --- HELPER FUNCTIONS
    ////////////////////////////////////////////////////////////////

    function _stakeAs(address user, uint256 amount) internal {
        vm.prank(user);
        vlsdt.stake(amount, user);
    }

    function _deposit(uint256 amount) internal {
        feeDistributor.deposit(amount);
    }

    function _claimFor(address user) internal returns (uint256) {
        vm.prank(user);
        return feeDistributor.claim();
    }

    function _warpToNextEpoch() internal {
        uint256 current = feeDistributor.currentEpoch();
        vm.warp(current + EPOCH_DURATION);
    }

    function _roundDownToEpoch(uint256 timestamp) internal pure returns (uint256) {
        return (timestamp / EPOCH_DURATION) * EPOCH_DURATION;
    }

    function _roundUpToEpoch(uint256 timestamp) internal pure returns (uint256) {
        return ((timestamp + EPOCH_DURATION - 1) / EPOCH_DURATION) * EPOCH_DURATION;
    }

    ////////////////////////////////////////////////////////////////
    /// --- CONSTRUCTOR TESTS
    ////////////////////////////////////////////////////////////////

    function test_constructor_setsImmutableValues() external view {
        assertEq(address(feeDistributor.VLSDT()), address(vlsdt));
        assertEq(address(feeDistributor.REWARD_TOKEN()), address(rewardToken));
        assertEq(feeDistributor.emergencyAddress(), emergencyAddress);
    }

    function test_constructor_startTimeIsRoundedUp() external view {
        // START_TIME should be next epoch boundary (rounded UP from deployment block.timestamp)
        uint256 expectedStartTime = _roundUpToEpoch(block.timestamp);
        assertEq(feeDistributor.START_TIME(), expectedStartTime);
    }

    function test_constructor_lastTokenTimeInitializedToStartTime() external view {
        assertEq(feeDistributor.lastTokenTime(), feeDistributor.START_TIME());
    }

    function test_constructor_emergencyAddressSetCorrectly() external view {
        assertEq(feeDistributor.emergencyAddress(), emergencyAddress);
    }

    function test_constructor_revertsWithZeroVlSDT() external {
        vm.expectRevert(FeeDistributor.ZeroAddress.selector);
        new FeeDistributor(address(0), address(rewardToken), governance, emergencyAddress);
    }

    function test_constructor_revertsWithZeroRewardToken() external {
        vm.expectRevert(FeeDistributor.ZeroAddress.selector);
        new FeeDistributor(address(vlsdt), address(0), governance, emergencyAddress);
    }

    function test_constructor_revertsWithZeroEmergencyAddress() external {
        vm.expectRevert(FeeDistributor.ZeroAddress.selector);
        new FeeDistributor(address(vlsdt), address(rewardToken), governance, address(0));
    }

    ////////////////////////////////////////////////////////////////
    /// --- CHECKPOINT TOKEN TESTS
    ////////////////////////////////////////////////////////////////

    function test_checkpointToken_canBeCalledByAnyone() external {
        // Warp to START_TIME
        vm.warp(feeDistributor.START_TIME());

        // Non-owner calls checkpoint
        vm.prank(alice);
        feeDistributor.checkpointToken();

        // Should succeed (no revert)
        assertEq(feeDistributor.lastTokenTime(), block.timestamp);
    }

    function test_checkpointToken_distributesTokensToCurrentEpoch() external {
        vm.warp(feeDistributor.START_TIME());

        // Transfer reward tokens directly to contract
        uint256 amount = 1000e18;
        rewardToken.transfer(address(feeDistributor), amount);

        // Call checkpointToken
        feeDistributor.checkpointToken();

        // Assert tokensPerEpoch[currentEpoch] increased
        uint256 currentEpoch = feeDistributor.currentEpoch();
        assertEq(feeDistributor.getTokensForEpoch(currentEpoch), amount);
    }

    function test_checkpointToken_distributesTokensProportionallyAcrossEpochs() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Initial checkpoint to set lastTokenTime
        feeDistributor.checkpointToken();

        // Warp to 2 epochs + 3 days later
        uint256 epoch1 = startTime;
        uint256 epoch2 = epoch1 + EPOCH_DURATION;
        uint256 epoch3 = epoch2 + EPOCH_DURATION;
        uint256 warpTime = epoch3 + 3 days;
        vm.warp(warpTime);

        // Transfer tokens and checkpoint
        uint256 totalAmount = 17e18; // 17 days worth of tokens
        rewardToken.transfer(address(feeDistributor), totalAmount);
        feeDistributor.checkpointToken();

        // Check distribution: 7 days, 7 days, 3 days = 17 days total
        // epoch1 gets 7/17, epoch2 gets 7/17, epoch3 gets 3/17
        uint256 tokensEpoch1 = feeDistributor.getTokensForEpoch(epoch1);
        uint256 tokensEpoch2 = feeDistributor.getTokensForEpoch(epoch2);
        uint256 tokensEpoch3 = feeDistributor.getTokensForEpoch(epoch3);

        // Allow for small rounding errors
        assertApproxEqAbs(tokensEpoch1, (totalAmount * 7) / 17, 1);
        assertApproxEqAbs(tokensEpoch2, (totalAmount * 7) / 17, 1);
        assertApproxEqAbs(tokensEpoch3, (totalAmount * 3) / 17, 1);
    }

    function test_checkpointToken_calledTwiceInSameBlock() external {
        vm.warp(feeDistributor.START_TIME());

        // First checkpoint with tokens
        uint256 amount1 = 500e18;
        rewardToken.transfer(address(feeDistributor), amount1);
        feeDistributor.checkpointToken();

        uint256 currentEpoch = feeDistributor.currentEpoch();
        assertEq(feeDistributor.getTokensForEpoch(currentEpoch), amount1);

        // Second checkpoint in same block with more tokens
        uint256 amount2 = 300e18;
        rewardToken.transfer(address(feeDistributor), amount2);
        feeDistributor.checkpointToken();

        // Tokens should be added correctly (edge case handling)
        assertEq(feeDistributor.getTokensForEpoch(currentEpoch), amount1 + amount2);
    }

    function test_checkpointToken_noNewTokensToDistribute() external {
        vm.warp(feeDistributor.START_TIME());

        // Checkpoint with no new tokens
        feeDistributor.checkpointToken();

        // lastTokenTime should be updated
        assertEq(feeDistributor.lastTokenTime(), block.timestamp);

        // No tokens distributed
        assertEq(feeDistributor.getTokensForEpoch(feeDistributor.currentEpoch()), 0);
    }

    function test_checkpointToken_updatesLastTokenTime() external {
        vm.warp(feeDistributor.START_TIME());

        uint256 before = feeDistributor.lastTokenTime();
        vm.warp(block.timestamp + 1 days);

        feeDistributor.checkpointToken();

        assertEq(feeDistributor.lastTokenTime(), block.timestamp);
        assertGt(feeDistributor.lastTokenTime(), before);
    }

    function test_checkpointToken_emitsEvent() external {
        vm.warp(feeDistributor.START_TIME());

        uint256 amount = 1000e18;
        rewardToken.transfer(address(feeDistributor), amount);

        vm.expectEmit(true, false, false, true);
        emit FeeDistributor.CheckpointToken(block.timestamp, amount);
        feeDistributor.checkpointToken();
    }

    function test_checkpointToken_revertsWhenKilled() external {
        vm.prank(governance);
        feeDistributor.kill();

        vm.expectRevert(FeeDistributor.ContractKilled.selector);
        feeDistributor.checkpointToken();
    }

    function test_checkpointToken_maxEpochsLimit() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);
        feeDistributor.checkpointToken();

        // Warp forward 25 epochs
        vm.warp(startTime + 25 * EPOCH_DURATION);

        // Transfer tokens and checkpoint
        uint256 amount = 2500e18;
        rewardToken.transfer(address(feeDistributor), amount);
        feeDistributor.checkpointToken();

        // lastTokenTime should be at 20th epoch boundary (not block.timestamp)
        // Because MAX_CHECKPOINT_EPOCHS = 20
        uint256 expected20thEpoch = startTime + 20 * EPOCH_DURATION;
        assertEq(feeDistributor.lastTokenTime(), expected20thEpoch);

        // Call again to process remaining epochs
        feeDistributor.checkpointToken();
        assertEq(feeDistributor.lastTokenTime(), block.timestamp);

        // Verify no tokens are lost: sum of all epoch buckets == deposited amount
        uint256 totalDistributed;
        for (uint256 i = 0; i < 25; i++) {
            totalDistributed += feeDistributor.getTokensForEpoch(startTime + i * EPOCH_DURATION);
        }
        assertApproxEqAbs(totalDistributed, amount, 1);
    }

    function test_checkpointToken_resumesDistributionAfterMaxEpochs() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);
        feeDistributor.checkpointToken();

        // 25-epoch gap with 2500 tokens
        vm.warp(startTime + 25 * EPOCH_DURATION);
        uint256 amount = 2500e18;
        rewardToken.transfer(address(feeDistributor), amount);

        // First checkpoint: processes 20 epochs
        feeDistributor.checkpointToken();

        // tokenLastBalance should be less than full balance (partial distribution)
        uint256 tokenBalance = rewardToken.balanceOf(address(feeDistributor));
        assertLt(
            feeDistributor.tokenLastBalance(),
            tokenBalance,
            "tokenLastBalance should be partial after hitting max epochs"
        );

        // Second checkpoint: processes remaining 5 epochs
        feeDistributor.checkpointToken();

        // Verify all 25 epoch buckets have the correct proportional share (~100e18 each)
        uint256 totalDistributed;
        for (uint256 i = 0; i < 25; i++) {
            uint256 epochTokens = feeDistributor.getTokensForEpoch(startTime + i * EPOCH_DURATION);
            assertApproxEqAbs(epochTokens, 100e18, 1, "Each epoch should get ~100e18");
            totalDistributed += epochTokens;
        }

        // Total across all buckets must equal the deposited amount (nothing lost)
        assertApproxEqAbs(totalDistributed, amount, 1, "No tokens should be lost");
    }

    function test_checkpointToken_emitsPartialDistributedAmount() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);
        feeDistributor.checkpointToken();

        // 25-epoch gap
        vm.warp(startTime + 25 * EPOCH_DURATION);
        uint256 amount = 2500e18;
        rewardToken.transfer(address(feeDistributor), amount);

        // First checkpoint: should emit distributed < toDistribute (only 20/25 epochs)
        uint256 expectedDistributed = (amount * 20 * EPOCH_DURATION) / (25 * EPOCH_DURATION);
        vm.expectEmit(true, false, false, true);
        emit FeeDistributor.CheckpointToken(block.timestamp, expectedDistributed);
        feeDistributor.checkpointToken();
    }

    ////////////////////////////////////////////////////////////////
    /// --- DEPOSIT TESTS
    ////////////////////////////////////////////////////////////////

    function test_deposit_transfersTokensFromCaller() external {
        vm.warp(feeDistributor.START_TIME());

        // Need stakers for deposit to succeed
        _stakeAs(alice, 1000e18);

        uint256 amount = 1000e18;
        uint256 balanceBefore = rewardToken.balanceOf(address(this));
        uint256 contractBefore = rewardToken.balanceOf(address(feeDistributor));

        _deposit(amount);

        assertEq(rewardToken.balanceOf(address(this)), balanceBefore - amount);
        assertEq(rewardToken.balanceOf(address(feeDistributor)), contractBefore + amount);
    }

    function test_deposit_triggersCheckpoint() external {
        vm.warp(feeDistributor.START_TIME());

        // Need stakers for deposit to succeed
        _stakeAs(alice, 1000e18);

        uint256 amount = 1000e18;
        _deposit(amount);

        // tokensPerEpoch should be updated
        uint256 currentEpoch = feeDistributor.currentEpoch();
        assertEq(feeDistributor.getTokensForEpoch(currentEpoch), amount);
    }

    function test_deposit_emitsDepositedEvent() external {
        vm.warp(feeDistributor.START_TIME());

        // Need stakers for deposit to succeed
        _stakeAs(alice, 1000e18);

        uint256 amount = 1000e18;

        vm.expectEmit(true, false, false, true);
        emit FeeDistributor.Deposited(address(this), amount);
        _deposit(amount);
    }

    function test_deposit_revertsWithZeroAmount() external {
        vm.expectRevert(FeeDistributor.ZeroAmount.selector);
        feeDistributor.deposit(0);
    }

    function test_deposit_revertsWhenKilled() external {
        vm.prank(governance);
        feeDistributor.kill();

        vm.expectRevert(FeeDistributor.ContractKilled.selector);
        feeDistributor.deposit(100e18);
    }

    function test_deposit_revertsWhenNoStakers() external {
        // No one has staked, totalSupply == 0
        vm.expectRevert(FeeDistributor.NoStakers.selector);
        feeDistributor.deposit(100e18);
    }

    function test_deposit_succeedsWhenStakersExist() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Alice stakes first
        _stakeAs(alice, 1000e18);

        // Now deposit should succeed
        uint256 amount = 100e18;
        _deposit(amount);

        // Verify tokens were deposited
        assertEq(feeDistributor.getTokensForEpoch(feeDistributor.currentEpoch()), amount);
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM (SINGLE USER) TESTS
    ////////////////////////////////////////////////////////////////

    function test_claim_sendsRewardsToUser() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Alice stakes
        _stakeAs(alice, 1000e18);

        // Warp to next epoch
        _warpToNextEpoch();

        // Deposit rewards
        uint256 rewardAmount = 100e18;
        _deposit(rewardAmount);

        // Warp to next epoch so alice has claimable
        _warpToNextEpoch();

        uint256 aliceBalanceBefore = rewardToken.balanceOf(alice);

        // Alice calls claim
        vm.prank(alice);
        uint256 claimed = feeDistributor.claim();
        assertGt(claimed, 0);

        // Alice should have received tokens
        assertEq(rewardToken.balanceOf(alice), aliceBalanceBefore + claimed);
    }

    function test_claim_onlyClaimsForMsgSender() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Bob calls claim but he has no stake, gets nothing
        vm.prank(bob);
        uint256 bobClaimed = feeDistributor.claim();
        assertEq(bobClaimed, 0);

        // Alice's rewards are untouched
        uint256 aliceClaimed = _claimFor(alice);
        assertGt(aliceClaimed, 0);
        assertGt(rewardToken.balanceOf(alice), 0);
    }

    function test_claim_autoCheckpointsAfterDeadline() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();

        // Deposit tokens (triggers checkpoint)
        _deposit(100e18);

        // Warp past TOKEN_CHECKPOINT_DEADLINE
        vm.warp(block.timestamp + TOKEN_CHECKPOINT_DEADLINE + 1);

        // Transfer more tokens (not checkpointed yet)
        rewardToken.transfer(address(feeDistributor), 50e18);

        // Claim should auto-checkpoint
        _warpToNextEpoch();
        vm.warp(block.timestamp + TOKEN_CHECKPOINT_DEADLINE + 1);

        uint256 claimed = _claimFor(alice);

        // User should receive tokens from both deposits
        assertGt(claimed, 0);
    }

    function test_claim_updatesLastClaimedEpoch() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        assertEq(feeDistributor.lastClaimedEpoch(alice), 0);

        _claimFor(alice);

        assertGt(feeDistributor.lastClaimedEpoch(alice), 0);
    }

    function test_claim_emitsClaimedEvent() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Check the event is emitted (we can't predict exact values easily)
        vm.expectEmit(true, false, false, false);
        emit FeeDistributor.Claimed(alice, alice, 0, 0);
        _claimFor(alice);
    }

    function test_claim_returnsCorrectAmount() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        uint256 balanceBefore = rewardToken.balanceOf(alice);
        uint256 claimed = _claimFor(alice);
        uint256 balanceAfter = rewardToken.balanceOf(alice);

        assertEq(claimed, balanceAfter - balanceBefore);
    }

    function test_claim_returnsZeroForUserWithNoBalance() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Alice stakes
        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Bob never staked
        uint256 claimed = _claimFor(bob);
        assertEq(claimed, 0);
    }

    function test_claim_returnsZeroWhenNothingToClaim() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // First claim
        _claimFor(alice);

        // Second claim immediately (nothing new)
        uint256 secondClaim = _claimFor(alice);
        assertEq(secondClaim, 0);
    }

    function test_claim_revertsWhenKilled() external {
        vm.prank(governance);
        feeDistributor.kill();

        vm.prank(alice);
        vm.expectRevert(FeeDistributor.ContractKilled.selector);
        feeDistributor.claim();
    }

    function test_claim_maxClaimEpochsLimit() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);

        // Deposit rewards over many epochs, ensuring tokens are actually checkpointed
        // We need to call checkpoint multiple times since MAX_CHECKPOINT_EPOCHS = 20
        for (uint256 i = 0; i < 60; i++) {
            _warpToNextEpoch();
            // Deposit and checkpoint each epoch to ensure tokens are distributed
            _deposit(10e18);
        }

        _warpToNextEpoch();

        // First claim processes MAX_CLAIM_EPOCHS (50) epochs
        uint256 firstClaim = _claimFor(alice);
        assertGt(firstClaim, 0, "First claim should get tokens");

        // Verify that we only claimed 50 epochs worth
        // Total deposited: 600e18 over 60 epochs
        // First claim should get ~500e18 (50 epochs)
        assertLt(firstClaim, 600e18, "First claim should be less than total");

        // Second claim gets remaining ~10 epochs
        uint256 secondClaim = _claimFor(alice);
        assertGt(secondClaim, 0, "Second claim should get remaining tokens");

        // Total should be approximately 600e18
        assertApproxEqAbs(firstClaim + secondClaim, 600e18, 1e15);
    }

    function test_claim_firstTimeClaimerOptimization() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Bob stakes at epoch 0 to enable deposits
        _stakeAs(bob, 1000e18);

        // Deposit rewards for several epochs where Bob is the only staker
        for (uint256 i = 0; i < 5; i++) {
            _deposit(100e18);
            _warpToNextEpoch();
        }
        // Now at epoch 5, 500e18 deposited to epochs 0-4 (all go to Bob)

        // Alice stakes at epoch 5 start
        _stakeAs(alice, 1000e18);

        // Warp to epoch 6, deposit rewards both can claim
        _warpToNextEpoch();
        _deposit(100e18);

        // Warp to epoch 7, deposit more
        _warpToNextEpoch();
        _deposit(100e18);

        // Warp to epoch 8 to finalize
        _warpToNextEpoch();

        // Alice should only get rewards from epochs where she had balance
        // NOT from epochs 0-4 (she wasn't staked yet)
        uint256 aliceClaimed = _claimFor(alice);

        // Alice's start epoch is 5 (rounded up from her first checkpoint)
        // She earns 50% of epoch 5, 6, 7 rewards (shares with Bob)
        // Epochs 0-4 rewards go entirely to Bob
        assertGt(aliceClaimed, 0, "Alice should get some rewards");

        // Bob gets epochs 0-4 entirely + 50% of epochs 5-7
        uint256 bobClaimed = _claimFor(bob);
        assertGt(bobClaimed, aliceClaimed, "Bob should get more (was staked longer)");
    }

    function test_claim_firstTimeClaimerRoundsUpStartEpoch() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Alice stakes mid-epoch (3 days into epoch 0)
        vm.warp(startTime + 3 days);
        _stakeAs(alice, 1000e18);

        // Alice's checkpoint timestamp is startTime + 3 days
        // roundUpToEpoch(startTime + 3 days) = startTime + 7 days = epoch 1
        // So Alice earns from epoch 1 onwards (not epoch 0)

        // Warp to epoch 1 and deposit
        vm.warp(startTime + EPOCH_DURATION);
        _deposit(100e18); // Distributes to epoch 0 (lastTokenTime was startTime)

        // Warp to epoch 2 and deposit
        _warpToNextEpoch();
        _deposit(100e18); // Distributes to epoch 1

        // Warp to epoch 3 to finalize
        _warpToNextEpoch();

        uint256 claimed = _claimFor(alice);

        // Alice's start epoch = roundUp(startTime + 3 days) = epoch 1
        // Epoch 0: has 100e18 tokens but Alice starts from epoch 1, so she skips epoch 0
        // Epoch 1: has 100e18 tokens, Alice has balance
        // Alice should get ~100e18
        assertApproxEqAbs(claimed, 100e18, 1e15);
    }

    function test_claim_returningClaimerContinuesFromLastEpoch() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();

        // First deposit and claim
        _deposit(100e18);
        _warpToNextEpoch();
        _claimFor(alice);

        uint256 lastClaimedAfterFirst = feeDistributor.lastClaimedEpoch(alice);

        // More epochs pass with rewards
        _deposit(200e18);
        _warpToNextEpoch();
        _warpToNextEpoch();

        // Second claim
        uint256 secondClaim = _claimFor(alice);
        uint256 lastClaimedAfterSecond = feeDistributor.lastClaimedEpoch(alice);

        assertGt(secondClaim, 0);
        // Second claim should process epochs after the first claim
        // The exact epoch depends on when deposits are checkpointed
        assertGt(lastClaimedAfterSecond, lastClaimedAfterFirst);
    }

    ////////////////////////////////////////////////////////////////
    /// --- VLSDT OPERATOR MANAGEMENT TESTS
    ////////////////////////////////////////////////////////////////

    function test_setOperatorAuthorization_onlyOwner() external {
        address operator = makeAddr("operator");

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        vlsdt.setOperatorAuthorization(operator, true);
    }

    function test_setOperatorAuthorization_setsTrue() external {
        address operator = makeAddr("operator");

        assertFalse(vlsdt.operators(operator));
        assertFalse(vlsdt.isOperator(operator));

        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        assertTrue(vlsdt.operators(operator));
        assertTrue(vlsdt.isOperator(operator));
    }

    function test_setOperatorAuthorization_setsFalse() external {
        address operator = makeAddr("operator");

        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);
        assertTrue(vlsdt.operators(operator));

        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, false);
        assertFalse(vlsdt.operators(operator));
        assertFalse(vlsdt.isOperator(operator));
    }

    function test_setOperatorAuthorization_emitsEvent() external {
        address operator = makeAddr("operator");

        vm.expectEmit(true, false, false, true);
        emit vlSDT.OperatorAuthorizationSet(operator, true);

        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);
    }

    function test_isOperator_returnsFalseForUnknown() external view {
        assertFalse(vlsdt.isOperator(address(0xdead)));
    }

    ////////////////////////////////////////////////////////////////
    /// --- OPERATOR CLAIM TESTS
    ////////////////////////////////////////////////////////////////

    function test_operatorClaim_revertsWhenNotOperator() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Bob is not an operator
        vm.expectRevert(FeeDistributor.OnlyOperator.selector);
        vm.prank(bob);
        feeDistributor.claim(alice, alice);
    }

    function test_operatorClaim_claimsForUser() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Setup operator
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        // Alice stakes and earns rewards
        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        uint256 aliceBalanceBefore = rewardToken.balanceOf(alice);

        // Operator claims for Alice
        vm.prank(operator);
        uint256 claimed = feeDistributor.claim(alice, alice);

        assertGt(claimed, 0);
        assertEq(rewardToken.balanceOf(alice), aliceBalanceBefore + claimed);
    }

    function test_operatorClaim_tokensGoToUser() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Setup operator
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        // Alice stakes and earns rewards
        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        uint256 operatorBalanceBefore = rewardToken.balanceOf(operator);
        uint256 aliceBalanceBefore = rewardToken.balanceOf(alice);

        // Operator claims for Alice
        vm.prank(operator);
        uint256 claimed = feeDistributor.claim(alice, alice);

        // Tokens should go to Alice, not operator
        assertEq(rewardToken.balanceOf(operator), operatorBalanceBefore);
        assertEq(rewardToken.balanceOf(alice), aliceBalanceBefore + claimed);
    }

    function test_operatorClaim_updatesLastClaimedEpoch() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Setup operator
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        assertEq(feeDistributor.lastClaimedEpoch(alice), 0);

        vm.prank(operator);
        feeDistributor.claim(alice, alice);

        assertGt(feeDistributor.lastClaimedEpoch(alice), 0);
    }

    function test_operatorClaim_emitsClaimedEvent() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Setup operator
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        vm.expectEmit(true, false, false, false);
        emit FeeDistributor.Claimed(alice, alice, 0, 0);

        vm.prank(operator);
        feeDistributor.claim(alice, alice);
    }

    function test_operatorClaim_revertsWithZeroUser() external {
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        vm.expectRevert(FeeDistributor.ZeroAddress.selector);
        vm.prank(operator);
        feeDistributor.claim(address(0), alice);
    }

    function test_operatorClaim_revertsWhenKilled() external {
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        vm.prank(governance);
        feeDistributor.kill();

        vm.expectRevert(FeeDistributor.ContractKilled.selector);
        vm.prank(operator);
        feeDistributor.claim(alice, alice);
    }

    function test_operatorClaim_autoCheckpointsAfterDeadline() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Setup operator
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();

        // Deposit tokens (triggers checkpoint)
        _deposit(100e18);

        // Warp past TOKEN_CHECKPOINT_DEADLINE
        vm.warp(block.timestamp + TOKEN_CHECKPOINT_DEADLINE + 1);

        // Transfer more tokens (not checkpointed yet)
        rewardToken.transfer(address(feeDistributor), 50e18);

        // Operator claim should auto-checkpoint
        _warpToNextEpoch();
        vm.warp(block.timestamp + TOKEN_CHECKPOINT_DEADLINE + 1);

        vm.prank(operator);
        uint256 claimed = feeDistributor.claim(alice, alice);

        // User should receive tokens from both deposits
        assertGt(claimed, 0);
    }

    function test_operatorClaim_canClaimForMultipleUsers() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Setup operator
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        // Multiple users stake
        _stakeAs(alice, 500e18);
        _stakeAs(bob, 500e18);

        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Operator claims for both
        vm.startPrank(operator);
        uint256 aliceClaimed = feeDistributor.claim(alice, alice);
        uint256 bobClaimed = feeDistributor.claim(bob, bob);
        vm.stopPrank();

        // Both should have received rewards
        assertGt(aliceClaimed, 0);
        assertGt(bobClaimed, 0);
        assertApproxEqAbs(aliceClaimed, bobClaimed, 1e15); // Equal stakes = equal rewards
    }

    function test_operatorClaim_revokedOperatorCannotClaim() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Setup operator
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Operator can claim
        vm.prank(operator);
        feeDistributor.claim(alice, alice);

        // Revoke operator
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, false);

        // More rewards accumulate
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Operator can no longer claim
        vm.expectRevert(FeeDistributor.OnlyOperator.selector);
        vm.prank(operator);
        feeDistributor.claim(alice, alice);
    }

    function test_userCanStillClaimWhenOperatorExists() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Setup operator
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Alice can still claim directly
        uint256 claimed = _claimFor(alice);
        assertGt(claimed, 0);
    }

    function test_operatorClaim_operatorRevokedInVlSDT_cannotClaim() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Setup operator via vlSDT
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Operator can claim successfully
        vm.prank(operator);
        uint256 claimed = feeDistributor.claim(alice, alice);
        assertGt(claimed, 0);

        // Revoke operator in vlSDT
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, false);
        assertFalse(vlsdt.isOperator(operator));

        // More rewards accumulate
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Revoked operator can no longer claim via FeeDistributor
        vm.expectRevert(FeeDistributor.OnlyOperator.selector);
        vm.prank(operator);
        feeDistributor.claim(alice, alice);
    }

    ////////////////////////////////////////////////////////////////
    /// --- OPERATOR CLAIM WITH CUSTOM RECEIVER TESTS
    ////////////////////////////////////////////////////////////////

    function test_operatorClaim_sendsToCustomReceiver() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        address receiver = makeAddr("receiver");

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        uint256 aliceBalanceBefore = rewardToken.balanceOf(alice);
        uint256 receiverBalanceBefore = rewardToken.balanceOf(receiver);

        vm.prank(operator);
        uint256 claimed = feeDistributor.claim(alice, receiver);

        assertGt(claimed, 0);
        assertEq(rewardToken.balanceOf(alice), aliceBalanceBefore, "User balance should not change");
        assertEq(rewardToken.balanceOf(receiver), receiverBalanceBefore + claimed, "Receiver should get tokens");
    }

    function test_operatorClaim_revertsWithZeroReceiver() external {
        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        vm.expectRevert(FeeDistributor.ZeroAddress.selector);
        vm.prank(operator);
        feeDistributor.claim(alice, address(0));
    }

    function test_operatorClaim_emitsClaimedEventWithCustomReceiver() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        address receiver = makeAddr("receiver");

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        vm.expectEmit(true, true, false, false);
        emit FeeDistributor.Claimed(alice, receiver, 0, 0);

        vm.prank(operator);
        feeDistributor.claim(alice, receiver);
    }

    function test_operatorClaim_customReceiverUpdatesLastClaimedEpoch() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        address receiver = makeAddr("receiver");

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        assertEq(feeDistributor.lastClaimedEpoch(alice), 0);

        vm.prank(operator);
        feeDistributor.claim(alice, receiver);

        assertGt(feeDistributor.lastClaimedEpoch(alice), 0, "User's lastClaimedEpoch should be updated");
    }

    function test_operatorClaim_userCanClaimRemainingAfterOperatorClaimsToReceiver() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        address operator = makeAddr("operator");
        vm.prank(governance);
        vlsdt.setOperatorAuthorization(operator, true);

        address receiver = makeAddr("receiver");

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Operator claims for alice, sends to receiver
        vm.prank(operator);
        uint256 operatorClaimed = feeDistributor.claim(alice, receiver);
        assertGt(operatorClaimed, 0);

        // Alice tries to claim directly (nothing left for the same epochs)
        uint256 aliceClaimed = _claimFor(alice);
        assertEq(aliceClaimed, 0, "No rewards left to claim for same epochs");

        // New rewards accumulate
        _deposit(200e18);
        _warpToNextEpoch();

        // Alice can claim new rewards directly
        uint256 aliceBalanceBefore = rewardToken.balanceOf(alice);
        uint256 aliceNewClaimed = _claimFor(alice);
        assertGt(aliceNewClaimed, 0, "Alice should claim new rewards");
        assertEq(
            rewardToken.balanceOf(alice), aliceBalanceBefore + aliceNewClaimed, "Alice receives new rewards directly"
        );
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIMABLE (VIEW) TESTS
    ////////////////////////////////////////////////////////////////

    function test_claimable_returnsCorrectAmount() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        uint256 claimable = feeDistributor.claimable(alice);
        uint256 claimed = _claimFor(alice);

        assertEq(claimable, claimed);
    }

    function test_claimable_returnsZeroForNewUser() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Bob never staked
        uint256 claimable = feeDistributor.claimable(bob);
        assertEq(claimable, 0);
    }

    function test_claimable_returnsZeroAfterClaiming() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        _claimFor(alice);

        uint256 claimable = feeDistributor.claimable(alice);
        assertEq(claimable, 0);
    }

    function test_claimable_doesNotTriggerCheckpoint() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);

        // Transfer more tokens without checkpoint
        _warpToNextEpoch();
        rewardToken.transfer(address(feeDistributor), 50e18);

        uint256 tokenLastBalanceBefore = feeDistributor.tokenLastBalance();

        // Call claimable (view function)
        feeDistributor.claimable(alice);

        // tokenLastBalance should not change
        assertEq(feeDistributor.tokenLastBalance(), tokenLastBalanceBefore);
    }

    function test_claimable_mayReturnLessThanClaim() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Transfer more tokens without checkpoint
        rewardToken.transfer(address(feeDistributor), 50e18);

        // Warp past checkpoint deadline
        vm.warp(block.timestamp + TOKEN_CHECKPOINT_DEADLINE + 1);

        uint256 claimable = feeDistributor.claimable(alice);

        // claim() will auto-checkpoint
        uint256 claimed = _claimFor(alice);

        // claimed may be more than claimable (auto-checkpoint adds more)
        assertGe(claimed, claimable);
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTION TESTS
    ////////////////////////////////////////////////////////////////

    function test_currentEpoch_returnsCorrectTimestamp() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime + 3 days);

        uint256 currentEpoch = feeDistributor.currentEpoch();
        assertEq(currentEpoch, _roundDownToEpoch(block.timestamp));
    }

    function test_epochAt_returnsEpochForTimestamp() external view {
        uint256 startTime = feeDistributor.START_TIME();

        // Timestamp at epoch boundary returns itself
        assertEq(feeDistributor.epochAt(startTime), startTime);

        // Timestamp mid-epoch returns epoch start
        assertEq(feeDistributor.epochAt(startTime + 3 days), startTime);

        // Timestamp in next epoch returns next epoch start
        assertEq(feeDistributor.epochAt(startTime + EPOCH_DURATION + 1 days), startTime + EPOCH_DURATION);
    }

    function test_getTokensForEpoch_returnsCorrectTokens() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Need stakers for deposit to succeed
        _stakeAs(alice, 1000e18);

        uint256 amount = 1000e18;
        _deposit(amount);

        assertEq(feeDistributor.getTokensForEpoch(startTime), amount);
    }

    ////////////////////////////////////////////////////////////////
    /// --- ADMIN FUNCTION TESTS
    ////////////////////////////////////////////////////////////////

    function test_kill_onlyOwner() external {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        feeDistributor.kill();
    }

    function test_kill_setsIsKilled() external {
        assertFalse(feeDistributor.isKilled());

        vm.prank(governance);
        feeDistributor.kill();

        assertTrue(feeDistributor.isKilled());
    }

    function test_kill_transfersAllTokensToEmergency() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Need stakers for deposit to succeed
        _stakeAs(alice, 1000e18);

        _deposit(1000e18);

        uint256 contractBalance = rewardToken.balanceOf(address(feeDistributor));
        uint256 emergencyBefore = rewardToken.balanceOf(emergencyAddress);

        vm.prank(governance);
        feeDistributor.kill();

        assertEq(rewardToken.balanceOf(address(feeDistributor)), 0);
        assertEq(rewardToken.balanceOf(emergencyAddress), emergencyBefore + contractBalance);
    }

    function test_kill_emitsKilledEvent() external {
        vm.expectEmit(false, false, false, false);
        emit FeeDistributor.Killed();

        vm.prank(governance);
        feeDistributor.kill();
    }

    function test_recoverToken_onlyOwner() external {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        feeDistributor.recoverToken(address(sdt));
    }

    function test_recoverToken_recoversNonRewardTokens() external {
        // Deploy a random token
        address randomToken = makeAddr("randomToken");
        vm.mockCall(randomToken, abi.encodeWithSelector(IERC20.balanceOf.selector), abi.encode(100e18));
        vm.mockCall(randomToken, abi.encodeWithSelector(IERC20.transfer.selector), abi.encode(true));

        vm.expectEmit(true, true, false, true);
        emit FeeDistributor.Recovered(emergencyAddress, randomToken, 100e18);

        vm.prank(governance);
        feeDistributor.recoverToken(randomToken);
    }

    function test_recoverToken_revertsForRewardToken() external {
        vm.expectRevert(FeeDistributor.CannotRecoverRewardToken.selector);
        vm.prank(governance);
        feeDistributor.recoverToken(address(rewardToken));
    }

    function test_setEmergencyAddress_onlyOwner() external {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        feeDistributor.setEmergencyAddress(alice);
    }

    function test_setEmergencyAddress_updatesAddress() external {
        address newEmergency = makeAddr("newEmergency");

        vm.prank(governance);
        feeDistributor.setEmergencyAddress(newEmergency);

        assertEq(feeDistributor.emergencyAddress(), newEmergency);
    }

    function test_setEmergencyAddress_revertsWithZeroAddress() external {
        vm.expectRevert(FeeDistributor.ZeroAddress.selector);
        vm.prank(governance);
        feeDistributor.setEmergencyAddress(address(0));
    }

    function test_setEmergencyAddress_emitsEvent() external {
        address newEmergency = makeAddr("newEmergency");

        vm.expectEmit(true, false, false, false);
        emit FeeDistributor.EmergencyAddressUpdated(newEmergency);

        vm.prank(governance);
        feeDistributor.setEmergencyAddress(newEmergency);
    }

    ////////////////////////////////////////////////////////////////
    /// --- DISTRIBUTION FORMULA TESTS
    ////////////////////////////////////////////////////////////////

    function test_distribution_proportionalToBalance() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Alice stakes 75%, Bob stakes 25%
        _stakeAs(alice, 750e18);
        _stakeAs(bob, 250e18);

        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        uint256 aliceClaimed = _claimFor(alice);
        uint256 bobClaimed = _claimFor(bob);

        // Alice should get ~75%, Bob should get ~25%
        assertApproxEqAbs(aliceClaimed, 75e18, 1e15);
        assertApproxEqAbs(bobClaimed, 25e18, 1e15);
    }

    function test_distribution_multipleUsersCorrectShares() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Alice 50%, Bob 30%, Charlie 20%
        _stakeAs(alice, 500e18);
        _stakeAs(bob, 300e18);
        _stakeAs(charlie, 200e18);

        _warpToNextEpoch();
        _deposit(1000e18);
        _warpToNextEpoch();

        uint256 aliceClaimed = _claimFor(alice);
        uint256 bobClaimed = _claimFor(bob);
        uint256 charlieClaimed = _claimFor(charlie);

        assertApproxEqAbs(aliceClaimed, 500e18, 1e15);
        assertApproxEqAbs(bobClaimed, 300e18, 1e15);
        assertApproxEqAbs(charlieClaimed, 200e18, 1e15);
    }

    function test_distribution_userShareFormula() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        uint256 aliceStake = 400e18;
        uint256 bobStake = 600e18;
        uint256 totalStaked = aliceStake + bobStake;

        _stakeAs(alice, aliceStake);
        _stakeAs(bob, bobStake);

        _warpToNextEpoch();

        uint256 rewardAmount = 1000e18;
        _deposit(rewardAmount);

        _warpToNextEpoch();

        uint256 aliceClaimed = _claimFor(alice);
        uint256 bobClaimed = _claimFor(bob);

        // Verify formula: userShare = (userBalance * tokensPerEpoch) / totalSupply
        uint256 expectedAlice = (aliceStake * rewardAmount) / totalStaked;
        uint256 expectedBob = (bobStake * rewardAmount) / totalStaked;

        assertEq(aliceClaimed, expectedAlice);
        assertEq(bobClaimed, expectedBob);
    }

    ////////////////////////////////////////////////////////////////
    /// --- EDGE CASE TESTS
    ////////////////////////////////////////////////////////////////

    function test_zeroSupplyEpoch_tokensStuck() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Epoch 0: Alice stakes and we deposit
        _stakeAs(alice, 1000e18);
        _deposit(100e18);

        // Epoch 1 start: Alice unstakes everything
        _warpToNextEpoch();
        vm.prank(alice);
        vlsdt.unstake(1000e18);

        // Now totalSupply = 0, can't deposit directly (NoStakers)
        vm.expectRevert(FeeDistributor.NoStakers.selector);
        feeDistributor.deposit(100e18);

        // Epoch 2: Bob stakes, enabling deposits again
        _warpToNextEpoch();
        _stakeAs(bob, 1000e18);

        // Deposit - but this distributes retroactively across epochs 0, 1, 2
        // Tokens allocated to epoch 1 (when totalSupply was 0) are STUCK
        _deposit(210e18); // 21 days elapsed, distributes ~10/day per epoch

        _warpToNextEpoch();

        // Bob claims - he only gets epoch 2 rewards (his start epoch)
        uint256 bobClaimed = _claimFor(bob);

        // Alice claims epoch 0 (she had balance there)
        uint256 aliceClaimed = _claimFor(alice);

        // Total claimed should be less than total deposited (310e18)
        // because epoch 1's share (~70e18) is stuck
        uint256 totalClaimed = aliceClaimed + bobClaimed;
        assertLt(totalClaimed, 310e18, "Some tokens should be stuck in zero-supply epoch");
        assertGt(totalClaimed, 0, "Should have claimed something");
    }

    function test_midEpochStake_noRewardsForCurrentEpoch() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Bob stakes at epoch start (required for deposit)
        _stakeAs(bob, 1000e18);

        // Deposit rewards at epoch start
        _deposit(100e18);

        // Alice stakes mid-epoch
        vm.warp(startTime + 3 days);
        _stakeAs(alice, 1000e18);

        // Warp to next epoch
        _warpToNextEpoch();

        // Alice should have 0 claimable (no balance at epoch START)
        // Bob gets all the rewards for this epoch
        uint256 claimable = feeDistributor.claimable(alice);
        assertEq(claimable, 0);
    }

    function test_userUnstakes_affectsNextEpoch() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Both Alice and Bob stake at epoch 0
        _stakeAs(alice, 1000e18);
        _stakeAs(bob, 1000e18);

        _warpToNextEpoch(); // Now at epoch 1

        // Deposit rewards (distributes to epoch 0)
        _deposit(200e18); // Split 50/50 between Alice and Bob for epoch 0

        // Alice unstakes mid-epoch 1 (6 days into epoch 1)
        // She still had balance at epoch 1 START, so she earns epoch 1 rewards
        vm.warp(block.timestamp + 6 days);
        vm.prank(alice);
        vlsdt.unstake(1000e18);

        _warpToNextEpoch(); // Now at epoch 2

        // Deposit rewards (distributes to epoch 1)
        _deposit(200e18); // Split 50/50 between Alice and Bob for epoch 1

        // Deposit more for epoch 2 (only Bob has balance at epoch 2 start)
        _warpToNextEpoch(); // Now at epoch 3
        _deposit(100e18); // 100% to Bob for epoch 2

        _warpToNextEpoch(); // Now at epoch 4

        // Alice claims: gets epoch 0 (50%) and epoch 1 (50%) rewards
        // She does NOT earn epoch 2 rewards (balance was 0 at epoch 2 start)
        uint256 aliceClaimed = _claimFor(alice);

        // Alice gets ~200e18 (50% of 200 from epoch 0 + 50% of 200 from epoch 1)
        assertApproxEqAbs(aliceClaimed, 200e18, 1e15);

        // Bob claims: gets epoch 0 (50%), epoch 1 (50%), and epoch 2 (100%)
        // = 100 + 100 + 100 = 300
        uint256 bobClaimed = _claimFor(bob);
        assertApproxEqAbs(bobClaimed, 300e18, 1e15);
        assertGt(bobClaimed, aliceClaimed, "Bob should get more (stayed staked)");
    }

    function test_depositDuringEpoch_distributedByTime() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Need stakers for deposit to succeed
        _stakeAs(alice, 1000e18);

        // Initial checkpoint
        feeDistributor.checkpointToken();

        // Warp to mid-epoch
        vm.warp(startTime + 3 days);

        // Deposit mid-epoch
        _deposit(70e18); // 7 days worth at 10/day

        // Check distribution
        uint256 tokensEpoch = feeDistributor.getTokensForEpoch(startTime);

        // All tokens should be in current epoch (since lastTokenTime was startTime)
        // 3 days elapsed, so 3/3 = 100% goes to current epoch
        assertEq(tokensEpoch, 70e18);
    }

    function test_longGapWithoutClaims_multipleClaimCalls() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);

        // Warp 60 epochs
        for (uint256 i = 0; i < 60; i++) {
            _warpToNextEpoch();
            _deposit(10e18);
        }

        _warpToNextEpoch();

        // First claim gets 50 epochs
        uint256 firstClaim = _claimFor(alice);
        assertGt(firstClaim, 0);

        // Second claim gets remaining 10
        uint256 secondClaim = _claimFor(alice);
        assertGt(secondClaim, 0);

        // Total should be ~600e18
        assertApproxEqAbs(firstClaim + secondClaim, 600e18, 1e15);
    }

    function test_claimableVsClaimDiscrepancy() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);
        _warpToNextEpoch();
        _deposit(100e18);
        _warpToNextEpoch();

        // Transfer more without checkpoint
        rewardToken.transfer(address(feeDistributor), 50e18);

        // Warp past deadline
        vm.warp(block.timestamp + TOKEN_CHECKPOINT_DEADLINE + 1);

        uint256 claimable = feeDistributor.claimable(alice);
        uint256 claimed = _claimFor(alice);

        // claim > claimable when checkpoint pending
        assertGe(claimed, claimable);
    }

    ////////////////////////////////////////////////////////////////
    /// --- INTEGRATION TESTS
    ////////////////////////////////////////////////////////////////

    function test_fullFlowSingleUser() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Alice stakes
        _stakeAs(alice, 1000e18);

        // Warp to next epoch
        _warpToNextEpoch();

        // Deposit rewards
        _deposit(100e18);

        // Warp to next epoch
        _warpToNextEpoch();

        // Alice claims
        uint256 claimed = _claimFor(alice);

        assertEq(claimed, 100e18);
    }

    function test_fullFlowMultipleUsers() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Multiple users stake different amounts
        _stakeAs(alice, 500e18);
        _stakeAs(bob, 300e18);
        _stakeAs(charlie, 200e18);

        // Multiple reward deposits across epochs
        _warpToNextEpoch();
        _deposit(100e18);

        _warpToNextEpoch();
        _deposit(200e18);

        _warpToNextEpoch();

        // All users claim
        uint256 aliceClaimed = _claimFor(alice);
        uint256 bobClaimed = _claimFor(bob);
        uint256 charlieClaimed = _claimFor(charlie);

        // Verify proportional distribution (50%, 30%, 20%)
        uint256 totalRewards = 300e18;
        assertApproxEqAbs(aliceClaimed, (totalRewards * 50) / 100, 1e15);
        assertApproxEqAbs(bobClaimed, (totalRewards * 30) / 100, 1e15);
        assertApproxEqAbs(charlieClaimed, (totalRewards * 20) / 100, 1e15);
    }

    function test_fullFlowWithUnstaking() external {
        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        // Alice and Bob stake (Bob stays staked throughout to enable deposits)
        _stakeAs(alice, 1000e18);
        _stakeAs(bob, 1000e18);

        // Epoch 1: Deposit distributes to epoch 0
        _warpToNextEpoch();
        _deposit(200e18); // Epoch 0: Alice 50%, Bob 50%

        // Epoch 2: Alice unstakes, deposit distributes to epoch 1
        _warpToNextEpoch();
        vm.prank(alice);
        vlsdt.unstake(1000e18);
        _deposit(200e18); // Epoch 1: Alice 50%, Bob 50% (Alice had balance at epoch 1 START)

        // Epoch 3: Deposit distributes to epoch 2 (only Bob has balance)
        _warpToNextEpoch();
        // Alice re-stakes
        deal(address(sdt), alice, 1000e18, true);
        vm.prank(alice);
        sdt.approve(address(vlsdt), 1000e18);
        _stakeAs(alice, 1000e18);
        _deposit(100e18); // Epoch 2: Bob 100% (Alice had 0 at epoch 2 start)

        // Epoch 4: Deposit distributes to epoch 3 (both have balance)
        _warpToNextEpoch();
        _deposit(200e18); // Epoch 3: Alice 50%, Bob 50%

        _warpToNextEpoch();

        uint256 aliceClaimed = _claimFor(alice);

        // Alice: epoch 0 (50%) + epoch 1 (50%) + epoch 3 (50%) = 100 + 100 + 100 = 300
        // She does NOT get epoch 2 (was unstaked at epoch 2 start)
        assertApproxEqAbs(aliceClaimed, 300e18, 1e15);

        // Bob: epoch 0 (50%) + epoch 1 (50%) + epoch 2 (100%) + epoch 3 (50%) = 100 + 100 + 100 + 100 = 400
        uint256 bobClaimed = _claimFor(bob);
        assertApproxEqAbs(bobClaimed, 400e18, 1e15);
    }

    ////////////////////////////////////////////////////////////////
    /// --- FUZZ TESTS
    ////////////////////////////////////////////////////////////////

    function testFuzz_claim_anyValidAmount(uint256 stakeAmount, uint256 rewardAmount) external {
        stakeAmount = bound(stakeAmount, 1e18, INITIAL_SDT_BALANCE);
        rewardAmount = bound(rewardAmount, 1e18, INITIAL_REWARD_BALANCE);

        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, stakeAmount);
        _warpToNextEpoch();
        _deposit(rewardAmount);
        _warpToNextEpoch();

        uint256 claimed = _claimFor(alice);
        assertEq(claimed, rewardAmount);
    }

    function testFuzz_distribution_proportional(uint256 aliceStake, uint256 bobStake, uint256 reward) external {
        aliceStake = bound(aliceStake, 1e18, INITIAL_SDT_BALANCE / 2);
        bobStake = bound(bobStake, 1e18, INITIAL_SDT_BALANCE / 2);
        reward = bound(reward, 1e18, INITIAL_REWARD_BALANCE);

        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, aliceStake);
        _stakeAs(bob, bobStake);
        _warpToNextEpoch();
        _deposit(reward);
        _warpToNextEpoch();

        uint256 aliceClaimed = _claimFor(alice);
        uint256 bobClaimed = _claimFor(bob);

        uint256 totalStaked = aliceStake + bobStake;
        uint256 expectedAlice = (aliceStake * reward) / totalStaked;
        uint256 expectedBob = (bobStake * reward) / totalStaked;

        assertEq(aliceClaimed, expectedAlice);
        assertEq(bobClaimed, expectedBob);
    }

    function testFuzz_multipleEpochs(uint256 numEpochs) external {
        numEpochs = bound(numEpochs, 1, 20);

        uint256 startTime = feeDistributor.START_TIME();
        vm.warp(startTime);

        _stakeAs(alice, 1000e18);

        uint256 totalDeposited = 0;
        for (uint256 i = 0; i < numEpochs; i++) {
            _warpToNextEpoch();
            _deposit(10e18);
            totalDeposited += 10e18;
        }

        _warpToNextEpoch();

        uint256 claimed = _claimFor(alice);
        assertEq(claimed, totalDeposited);
    }
}
