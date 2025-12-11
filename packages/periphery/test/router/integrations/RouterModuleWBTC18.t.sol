// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {RouterModuleWBTC18} from "src/router/modules/RouterModuleWBTC18.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";
import {YieldBasisLocker} from "@address-book/src/YieldbasisEthereum.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";
import {BaseRouterTest, RouterModules} from "test/router/integrations/BaseRouterTest.sol";

contract RouterModuleWBTC18TestFork is BaseRouterTest {
    address constant WBTC18 = Common.WBTC18;
    address constant WBTC = Common.WBTC;
    address constant SDYB_GAUGE = YieldBasisLocker.GAUGE;

    // Real staker with gauge position (same as GaugePrecisionLoss tests)
    address constant STAKER = 0xb0e83C2D71A991017e0116d58c5765Abc57384af;

    function setUp() public override {
        // Fork at block where sdYB gauge exists with WBTC18 rewards
        vm.createSelectFork("mainnet", 23_967_408);
        super.setUp();

        // Deploy and register the WBTC18 module
        RouterModuleWBTC18 wbtc18Module = new RouterModuleWBTC18();
        _cheat_setModule(RouterIdentifierMapping.WBTC18, address(wbtc18Module), true);
    }

    /// @notice Test unwrapping WBTC18 that's already in the router
    function test_fork_unwrap() external {
        address user = makeAddr("user");
        uint256 wbtc18Amount = 1e18; // 1 WBTC18 (18 decimals)
        uint256 expectedWbtc = wbtc18Amount / 1e10; // 1e8 = 1 WBTC (8 decimals)

        // Wrap real WBTC to get WBTC18 (can't use deal for WBTC18)
        deal(WBTC, address(this), wbtc18Amount / 1e10);
        IERC20(WBTC).approve(WBTC18, wbtc18Amount / 1e10);
        IWBTC18(WBTC18).depositFor(address(router), wbtc18Amount / 1e10);

        // Build unwrap call
        bytes memory dataWBTC18Module = _craftModuleCall(
            RouterIdentifierMapping.WBTC18,
            abi.encodeWithSelector(RouterModuleWBTC18.unwrap.selector)
        );
        bytes[] memory calls = _craftRouterCall(dataWBTC18Module);

        // Execute
        vm.prank(user);
        router.execute(calls);

        // Verify
        assertEq(IERC20(WBTC18).balanceOf(address(router)), 0, "Router should have 0 WBTC18");
        assertEq(IERC20(WBTC).balanceOf(user), expectedWbtc, "User should receive WBTC");
    }

    /// @notice Test the full flow: claimFor on sdYB gauge + unwrap WBTC18
    function test_fork_claimForAndUnwrap() external {
        // Setup: add WBTC18 as reward token and deposit rewards
        uint256 rewardAmount = 1e8; // 1 WBTC
        address distributor = makeAddr("distributor");
        address gaugeAdmin = ILiquidityGauge(SDYB_GAUGE).admin();

        deal(WBTC, distributor, rewardAmount);
        vm.startPrank(distributor);
        IERC20(WBTC).approve(WBTC18, rewardAmount);
        IWBTC18(WBTC18).depositFor(distributor, rewardAmount);
        vm.stopPrank();

        uint256 wbtc18RewardAmount = IERC20(WBTC18).balanceOf(distributor);

        vm.prank(gaugeAdmin);
        ILiquidityGauge(SDYB_GAUGE).add_reward(WBTC18, distributor);

        vm.startPrank(distributor);
        IERC20(WBTC18).approve(SDYB_GAUGE, wbtc18RewardAmount);
        ILiquidityGauge(SDYB_GAUGE).deposit_reward_token(WBTC18, wbtc18RewardAmount);
        vm.stopPrank();

        // Skip time to accrue rewards
        skip(1 weeks);

        uint256 wbtc18BalanceBefore = IERC20(WBTC18).balanceOf(STAKER);
        uint256 wbtcBalanceBefore = IERC20(WBTC).balanceOf(STAKER);

        // Get claimable WBTC18 amount
        uint256 claimableWbtc18 = ILiquidityGauge(SDYB_GAUGE).claimable_reward(STAKER, WBTC18);
        assertGt(claimableWbtc18, 0, "Staker should have claimable WBTC18");

        // Set the router as the gauge claimer
        vm.prank(gaugeAdmin);
        ILiquidityGauge(SDYB_GAUGE).set_claimer(address(router));

        // Build composition: claimFor + unwrap
        bytes memory dataClaimFor = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(RouterModules.SDToken.claimFor.selector, SDYB_GAUGE)
        );
        bytes memory dataUnwrap = _craftModuleCall(
            RouterIdentifierMapping.WBTC18,
            abi.encodeWithSelector(RouterModuleWBTC18.unwrap.selector)
        );
        bytes[] memory calls = _craftRouterCall(dataClaimFor, dataUnwrap);

        // Execute as staker
        vm.prank(STAKER);
        router.execute(calls);

        // Verify: user gets WBTC, not WBTC18
        assertEq(IERC20(WBTC18).balanceOf(STAKER), wbtc18BalanceBefore, "User WBTC18 unchanged");
        assertEq(IERC20(WBTC18).balanceOf(address(router)), 0, "Router has no leftover WBTC18");
        assertGt(IERC20(WBTC).balanceOf(STAKER), wbtcBalanceBefore, "User received WBTC");
    }
}

interface IWBTC18 {
    function depositFor(address account, uint256 amount) external returns (bool);
}
