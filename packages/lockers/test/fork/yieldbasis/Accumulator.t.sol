// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {YieldBasisLocker, YieldBasisProtocol} from "@address-book/src/YieldbasisEthereum.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";
import {DAO} from "@address-book/src/DaoEthereum.sol";

import {YieldBasisAccumulator} from "src/integrations/yieldbasis/Accumulator.sol";
import {AccumulatorBase} from "src/AccumulatorBase.sol";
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

    // YB LP tokens (reward tokens from FeeDistributor)
    address internal constant YB_WBTC = YieldBasisProtocol.YB_WBTC;
    address internal constant YB_CBBTC = YieldBasisProtocol.YB_CBBTC;
    address internal constant YB_TBTC = YieldBasisProtocol.YB_TBTC;

    /// @dev WBTC18 is used for gauge rewards to avoid precision loss with 8-decimal tokens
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

        // Deploy accumulator with YB LP tokens as reward tokens
        address[] memory extraRewardTokens = new address[](2);
        extraRewardTokens[0] = YB_CBBTC;
        extraRewardTokens[1] = YB_TBTC;
        accumulator = new YieldBasisAccumulator(GAUGE, LOCKER, governance, YB_WBTC, extraRewardTokens);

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

        // Note: WBTC18 is NOT registered as reward token - fees already charged on YB LP tokens
        // notifyReward(WBTC18) will skip fee charging and send full amount to gauge

        // Setup gauge to accept WBTC18 from locker (locker is the distributor, not accumulator)
        // Note: WBTC18 (18 decimals) is used instead of 8-decimal tokens to avoid precision loss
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
        vm.label(YB_WBTC, "yb-WBTC");
        vm.label(YB_CBBTC, "yb-cbBTC");
        vm.label(YB_TBTC, "yb-tBTC");
    }

    ////////////////////////////////////////////////////////////////
    /// --- SETUP VERIFICATION
    ////////////////////////////////////////////////////////////////

    function test_setup() public view {
        assertEq(accumulator.governance(), governance);
        assertEq(accumulator.locker(), LOCKER);
        assertEq(accumulator.gauge(), GAUGE);
        assertEq(accumulator.FEE_DISTRIBUTOR(), FEE_DISTRIBUTOR);

        // Verify reward tokens (YB LP tokens - fees charged on these)
        // Note: WBTC18 is NOT registered - it's the output token after swaps, no fees
        address[] memory tokens = accumulator.getRewardTokens();
        assertEq(tokens.length, 3);
        assertEq(tokens[0], YB_WBTC);
        assertEq(tokens[1], YB_CBBTC);
        assertEq(tokens[2], YB_TBTC);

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
        accumulator.removeRewardToken(YB_CBBTC);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.removeRewardToken(YB_CBBTC);

        // Governance can call
        vm.prank(governance);
        accumulator.removeRewardToken(YB_CBBTC);
        assertFalse(accumulator.isRewardToken(YB_CBBTC));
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
        deal(YB_WBTC, address(accumulator), 1000);

        vm.prank(randomUser);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.rescueERC20(YB_WBTC, 1000, randomUser);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.rescueERC20(YB_WBTC, 1000, operator);

        // Governance can call
        vm.prank(governance);
        accumulator.rescueERC20(YB_WBTC, 1000, governance);
        assertEq(IERC20(YB_WBTC).balanceOf(governance), 1000);
    }

    function test_approveTokenOnLocker_onlyGovernance() public {
        vm.prank(randomUser);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.approveTokenOnLocker(YB_CBBTC);

        vm.prank(operator);
        vm.expectRevert(AccumulatorBase.GOVERNANCE.selector);
        accumulator.approveTokenOnLocker(YB_CBBTC);

        // Governance can call
        vm.prank(governance);
        accumulator.approveTokenOnLocker(YB_CBBTC);
    }

    ////////////////////////////////////////////////////////////////
    /// --- ACCESS CONTROL: GOVERNANCE OR ALLOWED FUNCTIONS
    ////////////////////////////////////////////////////////////////

    function test_withdraw_onlyGovernanceOrAllowed() public {
        deal(YB_WBTC, address(accumulator), 1e18);

        vm.prank(randomUser);
        vm.expectRevert(YieldBasisAccumulator.NotAuthorized.selector);
        accumulator.withdraw(YB_WBTC, 1e18, randomUser);

        // Operator can call
        vm.prank(operator);
        accumulator.withdraw(YB_WBTC, 0.5e18, operator);
        assertEq(IERC20(YB_WBTC).balanceOf(operator), 0.5e18);

        // Governance can call
        vm.prank(governance);
        accumulator.withdraw(YB_WBTC, 0.5e18, governance);
        assertEq(IERC20(YB_WBTC).balanceOf(governance), 0.5e18);
    }

    function test_notifyReward_onlyGovernanceOrAllowed() public {
        // Use WBTC18 for gauge rewards (18 decimals to avoid precision loss)
        deal(WBTC18, address(accumulator), 1e18);

        vm.prank(randomUser);
        vm.expectRevert(YieldBasisAccumulator.NotAuthorized.selector);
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
        deal(YB_WBTC, LOCKER, 1e18);

        vm.prank(randomUser);
        accumulator.claimAndNotifyAll();

        // Verify tokens were claimed (accumulator has balance after fees)
        assertGt(IERC20(YB_WBTC).balanceOf(address(accumulator)), 0);
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM FLOW
    ////////////////////////////////////////////////////////////////

    function test_claimAndNotifyAll_chargesFees() public {
        deal(YB_WBTC, LOCKER, 1e18);
        deal(YB_CBBTC, LOCKER, 0.5e18);
        deal(YB_TBTC, LOCKER, 0.3e18);

        uint256 treasuryBefore = IERC20(YB_WBTC).balanceOf(DAO.TREASURY);
        uint256 liquidityBefore = IERC20(YB_WBTC).balanceOf(DAO.LIQUIDITY_FEES_RECIPIENT);

        accumulator.claimAndNotifyAll();

        // Verify fees charged (5% to treasury, 10% to liquidity)
        uint256 treasuryFee = IERC20(YB_WBTC).balanceOf(DAO.TREASURY) - treasuryBefore;
        uint256 liquidityFee = IERC20(YB_WBTC).balanceOf(DAO.LIQUIDITY_FEES_RECIPIENT) - liquidityBefore;

        // Fee ratios should be 5% and 10% of total claimed
        assertGt(treasuryFee, 0, "Treasury should receive fee");
        assertGt(liquidityFee, 0, "Liquidity should receive fee");
        // Allow 1 wei rounding difference
        assertApproxEqAbs(liquidityFee, treasuryFee * 2, 1, "Liquidity fee ~2x treasury fee");

        // Verify accumulator has remaining tokens (for operator to swap)
        assertGt(IERC20(YB_WBTC).balanceOf(address(accumulator)), 0);
        assertGt(IERC20(YB_CBBTC).balanceOf(address(accumulator)), 0);
        assertGt(IERC20(YB_TBTC).balanceOf(address(accumulator)), 0);
    }

    ////////////////////////////////////////////////////////////////
    /// --- REAL FEE DISTRIBUTOR CLAIM
    ////////////////////////////////////////////////////////////////

    /// @notice Test actual FeeDistributor.claim() with time warp
    function test_claimAndNotifyAll_realFeeDistributorClaim() public {
        IYbFeeDistributor feeDistributor = IYbFeeDistributor(FEE_DISTRIBUTOR);

        uint256 lastClaimedBefore = feeDistributor.last_claimed_for(LOCKER);
        uint256 fdYbWbtcBefore = IERC20(YB_WBTC).balanceOf(FEE_DISTRIBUTOR);
        uint256 fdYbCbbtcBefore = IERC20(YB_CBBTC).balanceOf(FEE_DISTRIBUTOR);
        uint256 fdYbTbtcBefore = IERC20(YB_TBTC).balanceOf(FEE_DISTRIBUTOR);

        // Warp to create claimable epoch
        vm.warp(block.timestamp + 1 weeks + 1);

        accumulator.claimAndNotifyAll();

        // Verify claim executed
        assertTrue(feeDistributor.last_claimed_for(LOCKER) > lastClaimedBefore, "last_claimed_for should increase");
        assertTrue(IERC20(YB_WBTC).balanceOf(FEE_DISTRIBUTOR) < fdYbWbtcBefore, "yb-WBTC claimed from FD");
        assertTrue(IERC20(YB_CBBTC).balanceOf(FEE_DISTRIBUTOR) < fdYbCbbtcBefore, "yb-cbBTC claimed from FD");
        assertTrue(IERC20(YB_TBTC).balanceOf(FEE_DISTRIBUTOR) < fdYbTbtcBefore, "yb-tBTC claimed from FD");

        // Verify accumulator received tokens
        assertGt(IERC20(YB_WBTC).balanceOf(address(accumulator)), 0);
        assertGt(IERC20(YB_CBBTC).balanceOf(address(accumulator)), 0);
        assertGt(IERC20(YB_TBTC).balanceOf(address(accumulator)), 0);
    }

    ////////////////////////////////////////////////////////////////
    /// --- E2E: CLAIM → WITHDRAW → SWAP → NOTIFY
    ////////////////////////////////////////////////////////////////

    function test_e2e_flow() public {
        // 1. Claim rewards (fee distributor pays YB LP tokens)
        deal(YB_WBTC, LOCKER, 1e18);
        deal(YB_CBBTC, LOCKER, 0.5e18);
        deal(YB_TBTC, LOCKER, 0.3e18);

        accumulator.claimAndNotifyAll();

        uint256 accYbWbtc = IERC20(YB_WBTC).balanceOf(address(accumulator));
        uint256 accYbCbbtc = IERC20(YB_CBBTC).balanceOf(address(accumulator));
        uint256 accYbTbtc = IERC20(YB_TBTC).balanceOf(address(accumulator));

        // 2. Operator withdraws all tokens for swapping to WBTC18
        vm.startPrank(operator);
        accumulator.withdraw(YB_WBTC, accYbWbtc, operator);
        accumulator.withdraw(YB_CBBTC, accYbCbbtc, operator);
        accumulator.withdraw(YB_TBTC, accYbTbtc, operator);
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
        vm.expectRevert(YieldBasisAccumulator.TOKEN_ALREADY_REGISTERED.selector);
        accumulator.addRewardToken(YB_WBTC);
    }

    function test_removeRewardToken_notRegistered() public {
        vm.prank(governance);
        vm.expectRevert(YieldBasisAccumulator.TOKEN_NOT_REGISTERED.selector);
        accumulator.removeRewardToken(Common.USDC);
    }
}
