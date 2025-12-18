// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {Test, console2} from "forge-std/src/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {YieldBasisLocker} from "@address-book/src/YieldbasisEthereum.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";
import {ILiquidityGauge} from "src/interfaces/ILiquidityGauge.sol";

interface IWBTC18 is IERC20 {
    function depositFor(address account, uint256 amount) external returns (bool);
    function withdrawTo(address account, uint256 amount) external returns (bool);
}

/// @title GaugePrecisionLossTest
/// @notice Demonstrates precision loss: WBTC (8 decimals) vs WBTC18 (18 decimals)
/// @dev WBTC direct = 0 rewards (100% loss), WBTC18 = full rewards
contract GaugePrecisionLossTest is Test {
    uint256 internal constant BTC_PRICE_USD = 100_000;
    uint256 internal constant FORK_BLOCK = 23_967_408;

    address internal constant GAUGE = YieldBasisLocker.GAUGE;
    address internal constant WBTC = Common.WBTC;
    address internal constant WBTC18 = Common.WBTC18;

    ILiquidityGauge internal gauge;
    address internal gaugeAdmin;
    address internal distributor;

    // 0.19343617 WBTC
    uint256 internal constant REWARD_AMOUNT = 19_343_617;

    // Real staker (6.72% share)
    address internal constant USER = 0xb0e83C2D71A991017e0116d58c5765Abc57384af;

    function setUp() public {
        vm.createSelectFork(vm.rpcUrl("mainnet"), FORK_BLOCK);

        gauge = ILiquidityGauge(GAUGE);
        gaugeAdmin = gauge.admin();
        distributor = makeAddr("distributor");

        vm.label(GAUGE, "gauge");
        vm.label(WBTC, "WBTC");
        vm.label(WBTC18, "WBTC18");
        vm.label(USER, "user");
    }

    /// @notice WBTC hourly claims = 0 rewards (100% loss)
    function test_wbtc_hourlyClaims() public {
        // Setup WBTC as reward token
        ILiquidityGauge.Reward memory existing = gauge.reward_data(WBTC);
        if (existing.distributor != address(0)) {
            vm.prank(gaugeAdmin);
            gauge.set_reward_distributor(WBTC, distributor);
        } else {
            vm.prank(gaugeAdmin);
            gauge.add_reward(WBTC, distributor);
        }

        deal(WBTC, distributor, REWARD_AMOUNT);
        vm.startPrank(distributor);
        IERC20(WBTC).approve(GAUGE, REWARD_AMOUNT);
        gauge.deposit_reward_token(WBTC, REWARD_AMOUNT);
        vm.stopPrank();

        uint256 wbtcBefore = IERC20(WBTC).balanceOf(USER);

        // Claim every hour for 1 week
        for (uint256 hour = 1; hour <= 168; hour++) {
            skip(1 hours);
            vm.prank(USER);
            gauge.claim_rewards();
        }

        uint256 received = IERC20(WBTC).balanceOf(USER) - wbtcBefore;

        console2.log("WBTC direct (168 hourly claims):");
        console2.log("  received:", received, "satoshis");

        assertEq(received, 0, "100% precision loss");
    }

    /// @notice WBTC18 hourly claims + batch unwrap = full rewards
    function test_wbtc18_hourlyClaims_thenUnwrap() public {
        // Wrap WBTC to WBTC18
        deal(WBTC, distributor, REWARD_AMOUNT);
        vm.startPrank(distributor);
        IERC20(WBTC).approve(WBTC18, REWARD_AMOUNT);
        IWBTC18(WBTC18).depositFor(distributor, REWARD_AMOUNT);
        vm.stopPrank();

        uint256 wbtc18Amount = IERC20(WBTC18).balanceOf(distributor);

        // Setup WBTC18 as reward token
        vm.prank(gaugeAdmin);
        gauge.add_reward(WBTC18, distributor);

        vm.startPrank(distributor);
        IERC20(WBTC18).approve(GAUGE, wbtc18Amount);
        gauge.deposit_reward_token(WBTC18, wbtc18Amount);
        vm.stopPrank();

        uint256 wbtcBefore = IERC20(WBTC).balanceOf(USER);

        // Claim every hour for 1 week
        for (uint256 hour = 1; hour <= 168; hour++) {
            skip(1 hours);
            vm.prank(USER);
            gauge.claim_rewards();
        }

        // Batch unwrap
        uint256 wbtc18Claimed = IERC20(WBTC18).balanceOf(USER);
        vm.prank(USER);
        IWBTC18(WBTC18).withdrawTo(USER, wbtc18Claimed);

        uint256 wbtcReceived = IERC20(WBTC).balanceOf(USER) - wbtcBefore;
        uint256 usdValue = (wbtcReceived * BTC_PRICE_USD) / 1e8;

        console2.log("WBTC18 (168 hourly claims + batch unwrap):");
        console2.log("  received:", wbtcReceived, "satoshis");
        console2.log("  USD: $", usdValue);

        assertGt(wbtcReceived, 0);
        assertEq(IERC20(WBTC18).balanceOf(USER), 0, "no dust");
    }

    /// @notice WBTC18 hourly claims + hourly unwraps = minimal rounding loss
    function test_wbtc18_hourlyClaimsAndUnwraps() public {
        // Wrap WBTC to WBTC18
        deal(WBTC, distributor, REWARD_AMOUNT);
        vm.startPrank(distributor);
        IERC20(WBTC).approve(WBTC18, REWARD_AMOUNT);
        IWBTC18(WBTC18).depositFor(distributor, REWARD_AMOUNT);
        vm.stopPrank();

        uint256 wbtc18Amount = IERC20(WBTC18).balanceOf(distributor);

        // Setup WBTC18 as reward token
        vm.prank(gaugeAdmin);
        gauge.add_reward(WBTC18, distributor);

        vm.startPrank(distributor);
        IERC20(WBTC18).approve(GAUGE, wbtc18Amount);
        gauge.deposit_reward_token(WBTC18, wbtc18Amount);
        vm.stopPrank();

        uint256 wbtcBefore = IERC20(WBTC).balanceOf(USER);
        uint256 totalWbtc18Claimed;
        uint256 zeroUnwrapCount;

        // Claim AND unwrap every hour for 1 week
        for (uint256 hour = 1; hour <= 168; hour++) {
            skip(1 hours);

            vm.prank(USER);
            gauge.claim_rewards();

            uint256 wbtc18Balance = IERC20(WBTC18).balanceOf(USER);
            if (wbtc18Balance > 0) {
                totalWbtc18Claimed += wbtc18Balance;

                uint256 wbtcBeforeUnwrap = IERC20(WBTC).balanceOf(USER);
                vm.prank(USER);
                IWBTC18(WBTC18).withdrawTo(USER, wbtc18Balance);

                if (IERC20(WBTC).balanceOf(USER) == wbtcBeforeUnwrap) {
                    zeroUnwrapCount++;
                }
            }
        }

        uint256 finalWbtc = IERC20(WBTC).balanceOf(USER) - wbtcBefore;
        uint256 expectedWbtc = totalWbtc18Claimed / 1e10;
        uint256 lostToRounding = expectedWbtc - finalWbtc;

        console2.log("WBTC18 (168 hourly claims + hourly unwraps):");
        console2.log("  received:", finalWbtc, "satoshis");
        console2.log("  expected:", expectedWbtc, "satoshis");
        console2.log("  rounding loss:", lostToRounding, "satoshis");
        console2.log("  zero unwraps:", zeroUnwrapCount, "/ 168");

        assertGt(finalWbtc, 0);
    }

    /// @notice Side-by-side: WBTC vs WBTC18
    function test_comparison() public {
        // Setup WBTC
        ILiquidityGauge.Reward memory existing = gauge.reward_data(WBTC);
        if (existing.distributor != address(0)) {
            vm.prank(gaugeAdmin);
            gauge.set_reward_distributor(WBTC, distributor);
        } else {
            vm.prank(gaugeAdmin);
            gauge.add_reward(WBTC, distributor);
        }
        deal(WBTC, distributor, REWARD_AMOUNT);
        vm.startPrank(distributor);
        IERC20(WBTC).approve(GAUGE, REWARD_AMOUNT);
        gauge.deposit_reward_token(WBTC, REWARD_AMOUNT);
        vm.stopPrank();

        // Setup WBTC18
        deal(WBTC, distributor, REWARD_AMOUNT);
        vm.startPrank(distributor);
        IERC20(WBTC).approve(WBTC18, REWARD_AMOUNT);
        IWBTC18(WBTC18).depositFor(distributor, REWARD_AMOUNT);
        vm.stopPrank();
        uint256 wbtc18Amount = IERC20(WBTC18).balanceOf(distributor);

        vm.prank(gaugeAdmin);
        gauge.add_reward(WBTC18, distributor);
        vm.startPrank(distributor);
        IERC20(WBTC18).approve(GAUGE, wbtc18Amount);
        gauge.deposit_reward_token(WBTC18, wbtc18Amount);
        vm.stopPrank();

        uint256 wbtcBefore = IERC20(WBTC).balanceOf(USER);

        // Claim hourly for 1 week
        for (uint256 hour = 1; hour <= 168; hour++) {
            skip(1 hours);
            vm.prank(USER);
            gauge.claim_rewards();
        }

        uint256 wbtcDirect = IERC20(WBTC).balanceOf(USER) - wbtcBefore;

        // Unwrap WBTC18
        uint256 wbtc18Claimed = IERC20(WBTC18).balanceOf(USER);
        if (wbtc18Claimed > 0) {
            vm.prank(USER);
            IWBTC18(WBTC18).withdrawTo(USER, wbtc18Claimed);
        }

        uint256 wbtcFromWrapped = IERC20(WBTC).balanceOf(USER) - wbtcBefore - wbtcDirect;

        console2.log("Comparison (168 hourly claims):");
        console2.log("  WBTC direct:", wbtcDirect, "satoshis");
        console2.log("  WBTC18:", wbtcFromWrapped, "satoshis");
        console2.log("  loss:", wbtcFromWrapped - wbtcDirect, "satoshis");

        assertEq(wbtcDirect, 0, "WBTC = 0");
        assertGt(wbtcFromWrapped, 0, "WBTC18 > 0");
    }

    /// @notice Test unwrap all balance pattern
    /// @dev WBTC18 (ERC20Wrapper) doesn't support type(uint256).max natively
    ///      Users should query balance and pass it, or use a helper that does:
    ///      if (amount == type(uint256).max) amount = balanceOf(msg.sender);
    function test_wbtc18_unwrapAll_pattern() public {
        // Wrap WBTC to WBTC18
        deal(WBTC, distributor, REWARD_AMOUNT);
        vm.startPrank(distributor);
        IERC20(WBTC).approve(WBTC18, REWARD_AMOUNT);
        IWBTC18(WBTC18).depositFor(distributor, REWARD_AMOUNT);
        vm.stopPrank();

        uint256 wbtc18Amount = IERC20(WBTC18).balanceOf(distributor);

        // Setup WBTC18 as reward token
        vm.prank(gaugeAdmin);
        gauge.add_reward(WBTC18, distributor);

        vm.startPrank(distributor);
        IERC20(WBTC18).approve(GAUGE, wbtc18Amount);
        gauge.deposit_reward_token(WBTC18, wbtc18Amount);
        vm.stopPrank();

        uint256 wbtcBefore = IERC20(WBTC).balanceOf(USER);

        // Claim every hour for 1 week
        for (uint256 hour = 1; hour <= 168; hour++) {
            skip(1 hours);
            vm.prank(USER);
            gauge.claim_rewards();
        }

        // Get WBTC18 balance before unwrap
        uint256 wbtc18Claimed = IERC20(WBTC18).balanceOf(USER);
        assertGt(wbtc18Claimed, 0, "Should have claimed WBTC18");

        // Pattern for "unwrap all": query balance first, then unwrap
        // This is what a helper/router would do internally:
        // if (amount == type(uint256).max) { amount = IERC20(WBTC18).balanceOf(msg.sender); }
        uint256 amountToUnwrap = IERC20(WBTC18).balanceOf(USER);
        vm.prank(USER);
        IWBTC18(WBTC18).withdrawTo(USER, amountToUnwrap);

        uint256 wbtcReceived = IERC20(WBTC).balanceOf(USER) - wbtcBefore;
        uint256 wbtc18Remaining = IERC20(WBTC18).balanceOf(USER);
        uint256 usdValue = (wbtcReceived * BTC_PRICE_USD) / 1e8;

        console2.log("WBTC18 unwrap all (query balance pattern):");
        console2.log("  WBTC18 claimed:", wbtc18Claimed);
        console2.log("  WBTC received:", wbtcReceived, "satoshis");
        console2.log("  WBTC18 remaining:", wbtc18Remaining);
        console2.log("  USD: $", usdValue);

        assertGt(wbtcReceived, 0, "Should receive WBTC");
        assertEq(wbtc18Remaining, 0, "Should have no WBTC18 remaining");
    }

    /// @notice Demonstrates that type(uint256).max doesn't work with vanilla WBTC18
    /// @dev This test shows the revert - proving why a helper pattern is needed
    function test_RevertWhen_wbtc18_unwrapMax() public {
        // Give user some WBTC18 directly
        deal(WBTC, USER, 1e8);
        vm.startPrank(USER);
        IERC20(WBTC).approve(WBTC18, 1e8);
        IWBTC18(WBTC18).depositFor(USER, 1e8);

        // This will revert: "ERC20: burn amount exceeds balance"
        // because type(uint256).max is passed directly without conversion
        vm.expectRevert("ERC20: burn amount exceeds balance");
        IWBTC18(WBTC18).withdrawTo(USER, type(uint256).max);
        vm.stopPrank();
    }
}
