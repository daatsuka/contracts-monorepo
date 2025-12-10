// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {YieldBasisLocker, YieldBasisProtocol} from "@address-book/src/YieldbasisEthereum.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";
import {DAO} from "@address-book/src/DaoEthereum.sol";

import {YieldBasisAccumulator} from "src/integrations/yieldbasis/Accumulator.sol";
import {AccumulatorBase} from "src/AccumulatorBase.sol";
import {AccumulatorSafeMultiToken} from "src/AccumulatorSafeMultiToken.sol";
import {ILiquidityGauge} from "src/interfaces/ILiquidityGauge.sol";
import {ISafe} from "src/interfaces/ISafe.sol";
import {IYbFeeDistributor} from "src/interfaces/IYbFeeDistributor.sol";

/// @title YieldBasisAccumulatorForkTest
/// @notice Fork tests for YieldBasis Accumulator
contract YieldBasisAccumulatorForkTest is Test {
    uint256 internal constant FORK_BLOCK = 23_946_328;

    // Contracts
    YieldBasisAccumulator internal accumulator;
    ILiquidityGauge internal gauge;
    ISafe internal locker;

    // Addresses from address book
    address internal constant LOCKER = YieldBasisLocker.LOCKER;
    address internal constant GAUGE = YieldBasisLocker.GAUGE;
    address internal constant FEE_DISTRIBUTOR = YieldBasisProtocol.FEE_DISTRIBUTOR;

    // Tokens
    address internal constant WBTC = Common.WBTC;
    address internal constant CBBTC = Common.CBBTC;
    address internal constant TBTC = Common.TBTC;
    /// @dev WBTC18 is used for gauge rewards to avoid precision loss with 8-decimal WBTC
    address internal constant WBTC18 = Common.WBTC18;

    // Test addresses
    address internal governance;
    address internal operator;
    address internal randomUser;

    function setUp() public {
        vm.createSelectFork(vm.rpcUrl("mainnet"), FORK_BLOCK);

        governance = makeAddr("governance");
        operator = makeAddr("operator");
        randomUser = makeAddr("randomUser");

        locker = ISafe(LOCKER);
        gauge = ILiquidityGauge(GAUGE);

        // Deploy accumulator with extra reward tokens
        address[] memory extraRewardTokens = new address[](2);
        extraRewardTokens[0] = CBBTC;
        extraRewardTokens[1] = TBTC;
        accumulator = new YieldBasisAccumulator(GAUGE, LOCKER, governance, WBTC, extraRewardTokens);

        // Enable accumulator as module on locker
        vm.prank(LOCKER);
        locker.enableModule(address(accumulator));

        // Setup operator
        vm.prank(governance);
        accumulator.allowAddress(operator);

        // Setup fee splits
        vm.startPrank(governance);
        AccumulatorBase.Split[] memory splits = new AccumulatorBase.Split[](2);
        splits[0] = AccumulatorBase.Split(DAO.TREASURY, 5e16); // 5%
        splits[1] = AccumulatorBase.Split(DAO.LIQUIDITY_FEES_RECIPIENT, 10e16); // 10%
        accumulator.setFeeSplit(splits);
        vm.stopPrank();

        // Note: WBTC18 is NOT registered as reward token - fees already charged on WBTC/CBBTC/TBTC
        // notifyReward(WBTC18) will skip fee charging and send full amount to gauge

        // Setup gauge to accept WBTC18 from locker (locker is the distributor, not accumulator)
        // Note: WBTC18 (18 decimals) is used instead of WBTC (8 decimals) to avoid precision loss
        vm.startPrank(gauge.admin());
        ILiquidityGauge.Reward memory rewardData = gauge.reward_data(WBTC18);
        if (rewardData.distributor == address(0)) {
            gauge.add_reward(WBTC18, LOCKER);
        } else {
            gauge.set_reward_distributor(WBTC18, LOCKER);
        }
        vm.stopPrank();

        // Approve gauge to spend WBTC18 from locker (must be done after module is enabled)
        vm.prank(governance);
        accumulator.approveTokenOnLocker(WBTC18);

        // Labels
        vm.label(address(accumulator), "accumulator");
        vm.label(LOCKER, "locker");
        vm.label(GAUGE, "gauge");
        vm.label(FEE_DISTRIBUTOR, "feeDistributor");
    }

    ////////////////////////////////////////////////////////////////
    /// --- SETUP VERIFICATION
    ////////////////////////////////////////////////////////////////

    function test_setup() public view {
        assertEq(accumulator.governance(), governance);
        assertEq(accumulator.locker(), LOCKER);
        assertEq(accumulator.gauge(), GAUGE);
        assertEq(accumulator.FEE_DISTRIBUTOR(), FEE_DISTRIBUTOR);

        // Verify reward tokens (WBTC, CBBTC, TBTC - fees charged on these)
        // Note: WBTC18 is NOT registered - it's the output token after swaps, no fees
        address[] memory tokens = accumulator.getRewardTokens();
        assertEq(tokens.length, 3);
        assertEq(tokens[0], WBTC);
        assertEq(tokens[1], CBBTC);
        assertEq(tokens[2], TBTC);

        // Verify operator
        assertTrue(accumulator.allowed(operator));
        assertFalse(accumulator.allowed(randomUser));

        // Verify fee split
        AccumulatorBase.Split[] memory splits = accumulator.getFeeSplit();
        assertEq(splits[0].receiver, DAO.TREASURY);
        assertEq(splits[0].fee, 5e16);
        assertEq(splits[1].receiver, DAO.LIQUIDITY_FEES_RECIPIENT);
        assertEq(splits[1].fee, 10e16);

        // Verify locker is the distributor on gauge for WBTC18 (not accumulator)
        ILiquidityGauge.Reward memory rewardData = gauge.reward_data(WBTC18);
        assertEq(rewardData.distributor, LOCKER, "Locker should be the distributor for WBTC18");
    }

    ////////////////////////////////////////////////////////////////
    /// --- ACCESS CONTROL: GOVERNANCE-ONLY FUNCTIONS
    ////////////////////////////////////////////////////////////////

    function test_allowAddress_onlyGovernance() public {
        vm.prank(randomUser);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.allowAddress(randomUser);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.allowAddress(randomUser);

        // Governance can call
        vm.prank(governance);
        accumulator.allowAddress(randomUser);
        assertTrue(accumulator.allowed(randomUser));
    }

    function test_disallowAddress_onlyGovernance() public {
        vm.prank(randomUser);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.disallowAddress(operator);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.disallowAddress(operator);

        // Governance can call
        vm.prank(governance);
        accumulator.disallowAddress(operator);
        assertFalse(accumulator.allowed(operator));
    }

    function test_addRewardToken_onlyGovernance() public {
        address newToken = Common.USDC;

        vm.prank(randomUser);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.addRewardToken(newToken);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.addRewardToken(newToken);

        // Governance can call
        vm.prank(governance);
        accumulator.addRewardToken(newToken);
        assertTrue(accumulator.isRewardToken(newToken));
    }

    function test_removeRewardToken_onlyGovernance() public {
        vm.prank(randomUser);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.removeRewardToken(CBBTC);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.removeRewardToken(CBBTC);

        // Governance can call
        vm.prank(governance);
        accumulator.removeRewardToken(CBBTC);
        assertFalse(accumulator.isRewardToken(CBBTC));
    }

    function test_setFeeSplit_onlyGovernance() public {
        AccumulatorBase.Split[] memory newSplits = new AccumulatorBase.Split[](1);
        newSplits[0] = AccumulatorBase.Split(randomUser, 1e16);

        vm.prank(randomUser);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.setFeeSplit(newSplits);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.setFeeSplit(newSplits);

        // Governance can call
        vm.prank(governance);
        accumulator.setFeeSplit(newSplits);
    }

    function test_setClaimerFee_onlyGovernance() public {
        vm.prank(randomUser);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.setClaimerFee(1e15);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.setClaimerFee(1e15);

        // Governance can call
        vm.prank(governance);
        accumulator.setClaimerFee(1e15);
        assertEq(accumulator.claimerFee(), 1e15);
    }

    function test_rescueERC20_onlyGovernance() public {
        deal(WBTC, address(accumulator), 1000);

        vm.prank(randomUser);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.rescueERC20(WBTC, 1000, randomUser);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.rescueERC20(WBTC, 1000, operator);

        // Governance can call
        vm.prank(governance);
        accumulator.rescueERC20(WBTC, 1000, governance);
        assertEq(IERC20(WBTC).balanceOf(governance), 1000);
    }

    function test_approveTokenOnLocker_onlyGovernance() public {
        vm.prank(randomUser);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.approveTokenOnLocker(CBBTC);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.approveTokenOnLocker(CBBTC);

        // Governance can call
        vm.prank(governance);
        accumulator.approveTokenOnLocker(CBBTC);
    }

    ////////////////////////////////////////////////////////////////
    /// --- ACCESS CONTROL: GOVERNANCE OR ALLOWED FUNCTIONS
    ////////////////////////////////////////////////////////////////

    function test_withdraw_onlyGovernanceOrAllowed() public {
        deal(WBTC, address(accumulator), 1e8);

        vm.prank(randomUser);
        vm.expectRevert(AccumulatorSafeMultiToken.NotAuthorized.selector);
        accumulator.withdraw(WBTC, 1e8, randomUser);

        // Operator can call
        vm.prank(operator);
        accumulator.withdraw(WBTC, 0.5e8, operator);
        assertEq(IERC20(WBTC).balanceOf(operator), 0.5e8);

        // Governance can call
        vm.prank(governance);
        accumulator.withdraw(WBTC, 0.5e8, governance);
        assertEq(IERC20(WBTC).balanceOf(governance), 0.5e8);
    }

    function test_notifyReward_onlyGovernanceOrAllowed() public {
        // Use WBTC18 for gauge rewards (18 decimals to avoid precision loss)
        deal(WBTC18, address(accumulator), 1e18);

        vm.prank(randomUser);
        vm.expectRevert(AccumulatorSafeMultiToken.NotAuthorized.selector);
        accumulator.notifyReward(WBTC18);

        // Operator can call
        uint256 gaugeBefore = IERC20(WBTC18).balanceOf(GAUGE);
        vm.prank(operator);
        accumulator.notifyReward(WBTC18);
        assertGt(IERC20(WBTC18).balanceOf(GAUGE), gaugeBefore);
    }

    ////////////////////////////////////////////////////////////////
    /// --- ACCESS CONTROL: PERMISSIONLESS FUNCTIONS
    ////////////////////////////////////////////////////////////////

    function test_claimAndNotifyAll_permissionless() public {
        // Anyone can call claimAndNotifyAll
        deal(WBTC, LOCKER, 1e8);

        vm.prank(randomUser);
        accumulator.claimAndNotifyAll();

        // Verify tokens were claimed (accumulator has balance after fees)
        assertGt(IERC20(WBTC).balanceOf(address(accumulator)), 0);
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM FLOW
    ////////////////////////////////////////////////////////////////

    function test_claimAndNotifyAll_chargesFees() public {
        deal(WBTC, LOCKER, 1e8);
        deal(CBBTC, LOCKER, 0.5e8);
        deal(TBTC, LOCKER, 0.3e18);

        uint256 treasuryBefore = IERC20(WBTC).balanceOf(DAO.TREASURY);
        uint256 liquidityBefore = IERC20(WBTC).balanceOf(DAO.LIQUIDITY_FEES_RECIPIENT);

        accumulator.claimAndNotifyAll();

        // Verify fees charged (5% to treasury, 10% to liquidity)
        uint256 treasuryFee = IERC20(WBTC).balanceOf(DAO.TREASURY) - treasuryBefore;
        uint256 liquidityFee = IERC20(WBTC).balanceOf(DAO.LIQUIDITY_FEES_RECIPIENT) - liquidityBefore;

        // Fee ratios should be 5% and 10% of total claimed
        assertGt(treasuryFee, 0, "Treasury should receive fee");
        assertGt(liquidityFee, 0, "Liquidity should receive fee");
        // Allow 1 wei rounding difference
        assertApproxEqAbs(liquidityFee, treasuryFee * 2, 1, "Liquidity fee ~2x treasury fee");

        // Verify accumulator has remaining tokens (for operator to swap)
        assertGt(IERC20(WBTC).balanceOf(address(accumulator)), 0);
        assertGt(IERC20(CBBTC).balanceOf(address(accumulator)), 0);
        assertGt(IERC20(TBTC).balanceOf(address(accumulator)), 0);
    }

    ////////////////////////////////////////////////////////////////
    /// --- REAL FEE DISTRIBUTOR CLAIM
    ////////////////////////////////////////////////////////////////

    /// @notice Test actual FeeDistributor.claim() with time warp
    function test_claimAndNotifyAll_realFeeDistributorClaim() public {
        IYbFeeDistributor feeDistributor = IYbFeeDistributor(FEE_DISTRIBUTOR);

        uint256 lastClaimedBefore = feeDistributor.last_claimed_for(LOCKER);
        uint256 fdWbtcBefore = IERC20(WBTC).balanceOf(FEE_DISTRIBUTOR);
        uint256 fdCbbtcBefore = IERC20(CBBTC).balanceOf(FEE_DISTRIBUTOR);
        uint256 fdTbtcBefore = IERC20(TBTC).balanceOf(FEE_DISTRIBUTOR);

        // Warp to create claimable epoch
        vm.warp(block.timestamp + 1 weeks + 1);

        accumulator.claimAndNotifyAll();

        // Verify claim executed
        assertTrue(feeDistributor.last_claimed_for(LOCKER) > lastClaimedBefore, "last_claimed_for should increase");
        assertTrue(IERC20(WBTC).balanceOf(FEE_DISTRIBUTOR) < fdWbtcBefore, "WBTC claimed from FD");
        assertTrue(IERC20(CBBTC).balanceOf(FEE_DISTRIBUTOR) < fdCbbtcBefore, "cbBTC claimed from FD");
        assertTrue(IERC20(TBTC).balanceOf(FEE_DISTRIBUTOR) < fdTbtcBefore, "tBTC claimed from FD");

        // Verify accumulator received tokens
        assertGt(IERC20(WBTC).balanceOf(address(accumulator)), 0);
        assertGt(IERC20(CBBTC).balanceOf(address(accumulator)), 0);
        assertGt(IERC20(TBTC).balanceOf(address(accumulator)), 0);
    }

    ////////////////////////////////////////////////////////////////
    /// --- E2E: CLAIM → WITHDRAW → SWAP → NOTIFY
    ////////////////////////////////////////////////////////////////

    function test_e2e_flow() public {
        // 1. Claim rewards (fee distributor pays WBTC/CBBTC/TBTC)
        deal(WBTC, LOCKER, 1e8);
        deal(CBBTC, LOCKER, 0.5e8);
        deal(TBTC, LOCKER, 0.3e18);

        accumulator.claimAndNotifyAll();

        uint256 accWbtc = IERC20(WBTC).balanceOf(address(accumulator));
        uint256 accCbbtc = IERC20(CBBTC).balanceOf(address(accumulator));
        uint256 accTbtc = IERC20(TBTC).balanceOf(address(accumulator));

        // 2. Operator withdraws all tokens for swapping to WBTC18
        vm.startPrank(operator);
        accumulator.withdraw(WBTC, accWbtc, operator);
        accumulator.withdraw(CBBTC, accCbbtc, operator);
        accumulator.withdraw(TBTC, accTbtc, operator);
        vm.stopPrank();

        // 3. Simulate swap result: all tokens swapped to WBTC18 (18 decimals)
        uint256 swappedWbtc18 = 1.5e18; // ~1.5 BTC worth in 18 decimals
        deal(WBTC18, operator, swappedWbtc18);
        vm.prank(operator);
        IERC20(WBTC18).transfer(address(accumulator), swappedWbtc18);

        // 4. Operator notifies gauge with WBTC18 (avoids precision loss)
        uint256 gaugeBefore = IERC20(WBTC18).balanceOf(GAUGE);
        vm.prank(operator);
        accumulator.notifyReward(WBTC18);

        // Verify WBTC18 sent to gauge
        assertGt(IERC20(WBTC18).balanceOf(GAUGE), gaugeBefore);
        assertEq(IERC20(WBTC18).balanceOf(address(accumulator)), 0);
    }

    ////////////////////////////////////////////////////////////////
    /// --- EDGE CASES
    ////////////////////////////////////////////////////////////////

    function test_addRewardToken_alreadyRegistered() public {
        vm.prank(governance);
        vm.expectRevert(AccumulatorSafeMultiToken.TOKEN_ALREADY_REGISTERED.selector);
        accumulator.addRewardToken(WBTC);
    }

    function test_removeRewardToken_notRegistered() public {
        vm.prank(governance);
        vm.expectRevert(AccumulatorSafeMultiToken.TOKEN_NOT_REGISTERED.selector);
        accumulator.removeRewardToken(Common.USDC);
    }
}
