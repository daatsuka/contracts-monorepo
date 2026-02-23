// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {RouterModuleWBTC18} from "src/router/modules/RouterModuleWBTC18.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {BaseRouterTest, RouterModules} from "test/router/integrations/BaseRouterTest.sol";

contract RouterModuleWBTC18TestFork is BaseRouterTest {
    address constant WBTC18 = External.WBTC18;
    address constant WBTC = External.WBTC;

    function setUp() public override {
        vm.createSelectFork("mainnet", 23_967_408);
        super.setUp();

        RouterModuleWBTC18 wbtc18Module = new RouterModuleWBTC18();
        _cheat_setModule(RouterIdentifierMapping.WBTC18, address(wbtc18Module), true);
    }

    /// @notice Test wrapping WBTC to WBTC18
    function test_fork_wrap() external {
        address user = makeAddr("user");
        uint256 wbtcAmount = 1e8; // 1 WBTC (8 decimals)
        uint256 expectedWbtc18 = wbtcAmount * 1e10; // 1e18 = 1 WBTC18 (18 decimals)

        deal(WBTC, address(router), wbtcAmount);

        bytes memory data = _craftModuleCall(
            RouterIdentifierMapping.WBTC18,
            abi.encodeWithSelector(RouterModuleWBTC18.wrap.selector, user, wbtcAmount)
        );
        bytes[] memory calls = _craftRouterCall(data);

        vm.prank(user);
        router.execute(calls);

        assertEq(IERC20(WBTC).balanceOf(address(router)), 0, "Router should have 0 WBTC");
        assertEq(IERC20(WBTC18).balanceOf(user), expectedWbtc18, "User should receive WBTC18");
    }

    /// @notice Test unwrapping WBTC18 to WBTC
    function test_fork_unwrap() external {
        address user = makeAddr("user");
        uint256 wbtcAmount = 1e8;
        uint256 wbtc18Amount = wbtcAmount * 1e10;

        // Wrap WBTC to get WBTC18 in router (can't use deal for WBTC18)
        deal(WBTC, address(this), wbtcAmount);
        IERC20(WBTC).approve(WBTC18, wbtcAmount);
        IWBTC18(WBTC18).depositFor(address(router), wbtcAmount);

        bytes memory data = _craftModuleCall(
            RouterIdentifierMapping.WBTC18,
            abi.encodeWithSelector(RouterModuleWBTC18.unwrap.selector, user, wbtc18Amount)
        );
        bytes[] memory calls = _craftRouterCall(data);

        vm.prank(user);
        router.execute(calls);

        assertEq(IERC20(WBTC18).balanceOf(address(router)), 0, "Router should have 0 WBTC18");
        assertEq(IERC20(WBTC).balanceOf(user), wbtcAmount, "User should receive WBTC");
    }

    /// @notice Test chained flow: claimFor (simulated) + unwrap
    /// @dev claimFor sends WBTC18 to router, then unwrap sends WBTC to user
    function test_fork_claimFor_then_unwrap() external {
        address user = makeAddr("user");
        uint256 wbtcAmount = 1e8;
        uint256 wbtc18Amount = wbtcAmount * 1e10;

        // Simulate claimFor: WBTC18 rewards land in router
        deal(WBTC, address(this), wbtcAmount);
        IERC20(WBTC).approve(WBTC18, wbtcAmount);
        IWBTC18(WBTC18).depositFor(address(router), wbtcAmount);

        // User unwraps router's WBTC18 to themselves
        bytes memory unwrapCall = _craftModuleCall(
            RouterIdentifierMapping.WBTC18,
            abi.encodeWithSelector(RouterModuleWBTC18.unwrap.selector, user, wbtc18Amount)
        );
        bytes[] memory calls = _craftRouterCall(unwrapCall);

        vm.prank(user);
        router.execute(calls);

        assertEq(IERC20(WBTC).balanceOf(user), wbtcAmount, "User should receive WBTC");
        assertEq(IERC20(WBTC18).balanceOf(address(router)), 0, "Router should have 0 WBTC18");
    }
}

interface IWBTC18 {
    function depositFor(address account, uint256 amount) external returns (bool);
}
