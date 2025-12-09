// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {YieldBasisLocker} from "@address-book/src/YieldbasisEthereum.sol";
import {ILiquidityGauge} from "src/interfaces/ILiquidityGauge.sol";

interface ITransparentUpgradeableProxy {
    function upgradeToAndCall(address newImplementation, bytes calldata data) external;
}

/// @title GaugeLiquidityV4 Fork Test
/// @notice Tests the recover_reward_token function on the YieldBasis sdYB gauge
contract GaugeLiquidityV4Test is Test {
    uint256 internal constant BLOCK_NUMBER = 23_975_520;

    ILiquidityGauge public gauge = ILiquidityGauge(YieldBasisLocker.GAUGE);
    address public constant WBTC = 0x2260FAC5E5542a773Aa44fBCfeDf7C193bc2C599;

    /// @dev EIP-1967 admin slot
    bytes32 internal constant ADMIN_SLOT = 0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103;

    address public admin;
    address public proxyAdmin;

    function setUp() public {
        vm.createSelectFork(vm.rpcUrl("mainnet"), BLOCK_NUMBER);
        admin = gauge.admin();

        // Get proxy admin from EIP-1967 slot
        proxyAdmin = address(uint160(uint256(vm.load(address(gauge), ADMIN_SLOT))));

        // Deploy new implementation with recover_reward_token
        address newImpl = deployCode("GaugeLiquidityV4.vy");

        // Upgrade proxy to new implementation
        vm.prank(proxyAdmin);
        ITransparentUpgradeableProxy(address(gauge)).upgradeToAndCall(newImpl, "");

        vm.label(address(gauge), "sdYB_Gauge");
        vm.label(WBTC, "WBTC");
        vm.label(admin, "Gauge_Admin");
        vm.label(proxyAdmin, "Proxy_Admin");
        vm.label(newImpl, "New_Impl");
    }

    /// @notice Test that admin can recover reward token when integral is 0
    function test_recoverRewardToken_WhenIntegralZero() public {
        // Verify preconditions
        ILiquidityGauge.Reward memory rewardData = gauge.reward_data(WBTC);
        assertEq(rewardData.integral, 0, "integral should be 0 for this test");

        uint256 gaugeBalanceBefore = IERC20(WBTC).balanceOf(address(gauge));
        uint256 adminBalanceBefore = IERC20(WBTC).balanceOf(admin);

        assertGt(gaugeBalanceBefore, 0, "gauge should have WBTC balance");

        // Execute recovery as admin
        vm.prank(admin);
        uint256 recovered = gauge.recover_reward_token(WBTC);

        // Verify results
        assertEq(recovered, gaugeBalanceBefore, "should recover full balance");
        assertEq(IERC20(WBTC).balanceOf(address(gauge)), 0, "gauge balance should be 0");
        assertEq(IERC20(WBTC).balanceOf(admin), adminBalanceBefore + gaugeBalanceBefore, "admin should receive tokens");

        // Verify reward data is cleared
        ILiquidityGauge.Reward memory rewardDataAfter = gauge.reward_data(WBTC);
        assertEq(rewardDataAfter.distributor, address(0), "distributor should be cleared");
        assertEq(rewardDataAfter.rate, 0, "rate should be cleared");
        assertEq(rewardDataAfter.period_finish, 0, "period_finish should be cleared");
        assertEq(rewardDataAfter.last_update, 0, "last_update should be cleared");
        assertEq(rewardDataAfter.integral, 0, "integral should be cleared");
    }

    /// @notice Test that non-admin cannot recover reward token
    function test_recoverRewardToken_RevertWhen_NotAdmin() public {
        address notAdmin = makeAddr("notAdmin");

        vm.prank(notAdmin);
        vm.expectRevert();
        gauge.recover_reward_token(WBTC);
    }

    /// @notice Test that admin can recover and kill distribution even when integral > 0
    function test_recoverRewardToken_WhenIntegralNonZero() public {
        // Get SDT which is the default reward token (index 0)
        address sdt = gauge.reward_tokens(0);
        ILiquidityGauge.Reward memory sdtRewardData = gauge.reward_data(sdt);

        // Skip if SDT integral is 0 (need a token with integral > 0 for this test)
        if (sdtRewardData.integral == 0) {
            return;
        }

        uint256 integralBefore = sdtRewardData.integral;
        assertGt(integralBefore, 0, "integral should be > 0 for this test");

        uint256 gaugeBalanceBefore = IERC20(sdt).balanceOf(address(gauge));
        uint256 adminBalanceBefore = IERC20(sdt).balanceOf(admin);

        // Execute recovery as admin - should succeed even with integral > 0
        vm.prank(admin);
        uint256 recovered = gauge.recover_reward_token(sdt);

        // Verify results
        assertEq(recovered, gaugeBalanceBefore, "should recover full balance");
        assertEq(IERC20(sdt).balanceOf(address(gauge)), 0, "gauge balance should be 0");
        assertEq(IERC20(sdt).balanceOf(admin), adminBalanceBefore + gaugeBalanceBefore, "admin should receive tokens");

        // Verify all reward data is cleared including integral
        ILiquidityGauge.Reward memory rewardDataAfter = gauge.reward_data(sdt);
        assertEq(rewardDataAfter.distributor, address(0), "distributor should be cleared");
        assertEq(rewardDataAfter.rate, 0, "rate should be cleared");
        assertEq(rewardDataAfter.period_finish, 0, "period_finish should be cleared");
        assertEq(rewardDataAfter.last_update, 0, "last_update should be cleared");
        assertEq(rewardDataAfter.integral, 0, "integral should be cleared");
    }

    /// @notice Test recovering a token that was never added as reward returns 0
    function test_recoverRewardToken_TokenNotInRewards() public {
        address randomToken = makeAddr("randomToken");

        // Mock the token to have some balance on gauge
        vm.mockCall(randomToken, abi.encodeWithSelector(IERC20.balanceOf.selector, address(gauge)), abi.encode(0));

        vm.prank(admin);
        uint256 recovered = gauge.recover_reward_token(randomToken);

        assertEq(recovered, 0, "should return 0 for token not in rewards");
    }

    /// @notice Test that admin cannot recover staking token
    function test_recoverRewardToken_RevertWhen_StakingToken() public {
        address stakingToken = gauge.staking_token();

        vm.prank(admin);
        vm.expectRevert();
        gauge.recover_reward_token(stakingToken);
    }

    /// @notice Test that recovered token with integral > 0 cannot be re-added
    function test_addReward_RevertWhen_TokenKilled() public {
        // Get SDT which has integral > 0
        address sdt = gauge.reward_tokens(0);
        ILiquidityGauge.Reward memory sdtRewardData = gauge.reward_data(sdt);
        
        // Skip if SDT integral is 0
        if (sdtRewardData.integral == 0) {
            return;
        }

        // Recover SDT
        vm.prank(admin);
        gauge.recover_reward_token(sdt);

        // Verify reward_killed is set (because integral was > 0)
        assertTrue(gauge.reward_killed(sdt), "reward_killed should be true");

        // Try to re-add SDT as reward - should revert
        vm.prank(admin);
        vm.expectRevert();
        gauge.add_reward(sdt, admin);
    }

    /// @notice Test that recovered token with integral == 0 can be re-added
    function test_addReward_AllowedWhen_IntegralWasZero() public {
        // WBTC has integral == 0
        ILiquidityGauge.Reward memory rewardData = gauge.reward_data(WBTC);
        assertEq(rewardData.integral, 0, "integral should be 0 for this test");

        // Recover WBTC
        vm.prank(admin);
        gauge.recover_reward_token(WBTC);

        // Verify reward_killed is NOT set (because integral was 0)
        assertFalse(gauge.reward_killed(WBTC), "reward_killed should be false");

        // Can re-add WBTC as reward
        vm.prank(admin);
        gauge.add_reward(WBTC, admin);

        // Verify it was added
        ILiquidityGauge.Reward memory rewardDataAfter = gauge.reward_data(WBTC);
        assertEq(rewardDataAfter.distributor, admin, "distributor should be set");
    }
}
