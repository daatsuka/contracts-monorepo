// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {RouterModuleWBTC18} from "src/router/modules/RouterModuleWBTC18.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";
import {YieldBasisLocker} from "@address-book/src/YieldbasisEthereum.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";
import {BaseRouterTest, RouterModules} from "test/router/integrations/BaseRouterTest.sol";
import {console} from "forge-std/src/console.sol";

contract RouterModuleWBTC18TestFork is BaseRouterTest {
    address constant WBTC18 = Common.WBTC18;
    address constant WBTC = Common.WBTC;
    address constant SDYB_GAUGE = YieldBasisLocker.GAUGE;

    function setUp() public override {
        // Fork at the same block as other router tests
        vm.createSelectFork("mainnet", 23_568_850);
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

        // Give router some WBTC18 (simulating claimFor result)
        deal(WBTC18, address(router), wbtc18Amount);

        // Build unwrap call
        bytes memory dataWBTC18Module = _craftModuleCall(
            RouterIdentifierMapping.WBTC18,
            abi.encodeWithSelector(RouterModuleWBTC18.unwrap.selector, wbtc18Amount)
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
        // Skip if gauge doesn't exist at this block
        if (SDYB_GAUGE.code.length == 0) {
            console.log("SKIP: sdYB gauge does not exist at fork block");
            return;
        }

        // Find a real sdYB gauge staker with claimable WBTC18 rewards
        // This may need adjustment based on actual gauge state at fork block
        address staker = _findStakerWithRewards();
        if (staker == address(0)) {
            console.log("SKIP: No staker with claimable WBTC18 rewards found");
            return;
        }

        uint256 wbtc18BalanceBefore = IERC20(WBTC18).balanceOf(staker);
        uint256 wbtcBalanceBefore = IERC20(WBTC).balanceOf(staker);

        // Get claimable WBTC18 amount
        uint256 claimableWbtc18 = ILiquidityGauge(SDYB_GAUGE).claimable_reward(staker, WBTC18);
        if (claimableWbtc18 == 0) {
            console.log("SKIP: Staker has no claimable WBTC18");
            return;
        }

        // Set the router as the Gauge claimer so claimFor works
        address gaugeAdmin = ILiquidityGauge(SDYB_GAUGE).admin();
        vm.prank(gaugeAdmin);
        ILiquidityGauge(SDYB_GAUGE).set_claimer(address(router));

        // Build composition: claimFor + unwrap
        bytes memory dataClaimFor = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(RouterModules.SDToken.claimFor.selector, SDYB_GAUGE)
        );
        bytes memory dataUnwrap = _craftModuleCall(
            RouterIdentifierMapping.WBTC18,
            abi.encodeWithSelector(RouterModuleWBTC18.unwrap.selector, claimableWbtc18)
        );
        bytes[] memory calls = _craftRouterCall(dataClaimFor, dataUnwrap);

        // Execute as staker
        vm.prank(staker);
        router.execute(calls);

        // Verify: user gets WBTC, not WBTC18
        assertEq(IERC20(WBTC18).balanceOf(staker), wbtc18BalanceBefore, "User WBTC18 unchanged");
        assertEq(IERC20(WBTC18).balanceOf(address(router)), 0, "Router has no leftover WBTC18");
        assertGt(IERC20(WBTC).balanceOf(staker), wbtcBalanceBefore, "User received WBTC");
    }

    /// @notice Helper to find a staker with claimable rewards
    function _findStakerWithRewards() internal view returns (address) {
        // Skip if gauge doesn't exist
        if (SDYB_GAUGE.code.length == 0) return address(0);

        // Known sdYB gauge stakers - update if needed
        address[] memory potentialStakers = new address[](3);
        potentialStakers[0] = YieldBasisLocker.LOCKER; // YB Locker
        potentialStakers[1] = address(0); // Add more known stakers
        potentialStakers[2] = address(0);

        for (uint256 i; i < potentialStakers.length; i++) {
            if (potentialStakers[i] == address(0)) continue;
            if (IERC20(SDYB_GAUGE).balanceOf(potentialStakers[i]) > 0) {
                uint256 claimable = ILiquidityGauge(SDYB_GAUGE).claimable_reward(potentialStakers[i], WBTC18);
                if (claimable > 0) return potentialStakers[i];
            }
        }
        return address(0);
    }
}
