// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {IERC20} from "forge-std/src/interfaces/IERC20.sol";
import {IFeeDistributorFull} from "src/interfaces/IFeeDistributor.sol";

import {console} from "forge-std/src/console.sol";

/// @title FeeDistributorUSDC Fork Tests
/// @notice Tests for deploying a new USDC FeeDistributor for veSDT holders
contract FeeDistributorUSDCTest is Test {
    // Mainnet addresses
    address constant VESDT = 0x0C30476f66034E11782938DF8e4384970B6c9e8a;
    address constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address constant ADMIN = 0xF930EBBd05eF8b25B1797b9b2109DDC9B0d43063;

    // Test user with significant veSDT balance (~289,962 veSDT)
    address constant TEST_USER = 0xFabc62fEb9B4221A072607d0273010d04FE69F23;

    // Fork block (Dec 22, 2025)
    uint256 constant FORK_BLOCK = 24068839;

    // Dec 18, 2025 00:00 UTC (Thursday) - most recent Thursday before fork block
    uint256 constant START_TIME = 1766016000;

    // One week in seconds
    uint256 constant WEEK = 7 days;

    // Distribution amount for tests (10,000 USDC)
    uint256 constant DISTRIBUTION_AMOUNT = 10_000e6;

    IFeeDistributorFull public feeDistributor;

    function setUp() public {
        // Fork mainnet at specific block
        vm.createSelectFork(vm.rpcUrl("mainnet"), FORK_BLOCK);

        // Deploy FeeDistributor using Foundry's deployCode for Vyper
        address deployed = deployCode(
            "FeeDistributor.vy",
            abi.encode(
                VESDT,      // _voting_escrow
                START_TIME, // _start_time (Dec 18, 2025 - Thursday)
                USDC,       // _token
                ADMIN,      // _admin
                ADMIN       // _emergency_return
            )
        );
        feeDistributor = IFeeDistributorFull(deployed);

        // Label addresses for better trace output
        vm.label(address(feeDistributor), "FeeDistributor_USDC");
        vm.label(VESDT, "veSDT");
        vm.label(USDC, "USDC");
        vm.label(ADMIN, "Admin");
        vm.label(TEST_USER, "TestUser");
    }

    /*//////////////////////////////////////////////////////////////////////////
                                  DEPLOYMENT TESTS
    //////////////////////////////////////////////////////////////////////////*/

    function test_deploy_with_deployCode() public view {
        // Verify contract was deployed
        assertTrue(address(feeDistributor) != address(0), "FeeDistributor not deployed");
        assertTrue(address(feeDistributor).code.length > 0, "No code at FeeDistributor address");
    }

    function test_constructor_parameters() public view {
        assertEq(feeDistributor.voting_escrow(), VESDT, "Wrong voting_escrow");
        assertEq(feeDistributor.token(), USDC, "Wrong token");
        assertEq(feeDistributor.admin(), ADMIN, "Wrong admin");
        assertEq(feeDistributor.emergency_return(), ADMIN, "Wrong emergency_return");
        assertEq(feeDistributor.start_time(), START_TIME, "Wrong start_time");
    }

    /*//////////////////////////////////////////////////////////////////////////
                                  CLAIM FLOW TESTS
    //////////////////////////////////////////////////////////////////////////*/

    function test_complete_claim_flow() public {
        // 1. Fund the FeeDistributor with USDC
        deal(USDC, address(feeDistributor), DISTRIBUTION_AMOUNT);
        assertEq(IERC20(USDC).balanceOf(address(feeDistributor)), DISTRIBUTION_AMOUNT);

        // 2. Warp to next week FIRST, then checkpoint
        // This ensures last_token_time is in week N+1, so week N tokens are claimable
        uint256 nextWeek = START_TIME + WEEK;
        vm.warp(nextWeek + 1);

        // 3. Admin calls checkpoint_token (now last_token_time = nextWeek+1)
        vm.prank(ADMIN);
        feeDistributor.checkpoint_token();

        // 4. Checkpoint total supply (populates ve_supply for all weeks up to now)
        feeDistributor.checkpoint_total_supply();

        // 5. User claims
        uint256 userBalanceBefore = IERC20(USDC).balanceOf(TEST_USER);

        vm.prank(TEST_USER);
        uint256 claimed = feeDistributor.claim();

        uint256 userBalanceAfter = IERC20(USDC).balanceOf(TEST_USER);


        console.log("User claimed USDC:", claimed);

        // 6. Verify claim
        assertGt(claimed, 0, "User should have claimed some USDC");
        assertEq(userBalanceAfter - userBalanceBefore, claimed, "Balance increase should match claimed amount");
    }

    function test_claim_amount_proportional_to_veSDT() public {
        // Fund distributor
        deal(USDC, address(feeDistributor), DISTRIBUTION_AMOUNT);

        // Warp to next week FIRST
        uint256 nextWeek = START_TIME + WEEK;
        vm.warp(nextWeek + 1);

        // Now checkpoint (last_token_time will be in week N+1)
        vm.prank(ADMIN);
        feeDistributor.checkpoint_token();
        feeDistributor.checkpoint_total_supply();

        // Get user's veSDT balance and total supply at claim time
        (bool success, bytes memory data) = VESDT.staticcall(abi.encodeWithSignature("balanceOf(address)", TEST_USER));
        require(success, "Failed to get veSDT balance");
        uint256 userVeSDT = abi.decode(data, (uint256));

        (success, data) = VESDT.staticcall(abi.encodeWithSignature("totalSupply()"));
        require(success, "Failed to get veSDT totalSupply");
        uint256 totalVeSDT = abi.decode(data, (uint256));

        // User claims
        vm.prank(TEST_USER);
        uint256 claimed = feeDistributor.claim();

        // The claimed amount should be approximately proportional to user's share
        uint256 expectedShare = (DISTRIBUTION_AMOUNT * userVeSDT) / totalVeSDT;

        // Within 50% tolerance due to time-weighted calculations
        assertApproxEqRel(claimed, expectedShare, 0.5e18, "Claimed amount should be proportional to veSDT share");
    }

    function test_no_claim_before_week_ends() public {
        // Fund and checkpoint
        deal(USDC, address(feeDistributor), DISTRIBUTION_AMOUNT);
        vm.prank(ADMIN);
        feeDistributor.checkpoint_token();

        // Don't warp time - still in same week (Dec 22 is between Dec 18-25)
        // Claim should return 0 or revert
        vm.prank(TEST_USER);
        try feeDistributor.claim() returns (uint256 claimed) {
            assertEq(claimed, 0, "Should not receive tokens before week ends");
        } catch {
            // Revert is also acceptable
            assertTrue(true);
        }
    }

    function test_checkpoint_token_updates_tokens_per_week() public {
        // Fund the distributor
        deal(USDC, address(feeDistributor), DISTRIBUTION_AMOUNT);

        // Checkpoint
        vm.prank(ADMIN);
        feeDistributor.checkpoint_token();

        // Check that tokens_per_week was updated for the current week
        uint256 tokensThisWeek = feeDistributor.tokens_per_week(START_TIME);

        assertGt(tokensThisWeek, 0, "tokens_per_week should be > 0 after checkpoint");
    }

    /*//////////////////////////////////////////////////////////////////////////
                                  ADMIN TESTS
    //////////////////////////////////////////////////////////////////////////*/

    function test_only_admin_can_toggle_checkpoint() public {
        // Non-admin cannot toggle
        vm.prank(TEST_USER);
        vm.expectRevert();
        feeDistributor.toggle_allow_checkpoint_token();

        // Admin can toggle
        vm.prank(ADMIN);
        feeDistributor.toggle_allow_checkpoint_token();
        assertTrue(feeDistributor.can_checkpoint_token(), "Should be able to checkpoint after toggle");
    }

    function test_anyone_can_checkpoint_when_allowed() public {
        // Admin enables public checkpointing
        vm.prank(ADMIN);
        feeDistributor.toggle_allow_checkpoint_token();

        // Fund distributor
        deal(USDC, address(feeDistributor), DISTRIBUTION_AMOUNT);

        // Wait 24 hours (required between checkpoints when public)
        vm.warp(block.timestamp + 1 days + 1);

        // Anyone can now checkpoint
        vm.prank(TEST_USER);
        feeDistributor.checkpoint_token();
    }
}
