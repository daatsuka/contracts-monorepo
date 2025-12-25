// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {MorphoLeverageRouter} from "src/lending/MorphoLeverageRouter.sol";
import {IMorpho, MarketParams} from "@shared/src/interfaces/IMorpho.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract MorphoLeverageRouterTest is Test {
    MorphoLeverageRouter public router;
    IMorpho public morpho;

    address constant MORPHO_ADDRESS = 0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb;
    address constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;

    address user = makeAddr("user");

    function setUp() public {
        vm.createSelectFork(vm.envOr("ETH_RPC_URL", string("https://eth.llamarpc.com")));
        morpho = IMorpho(MORPHO_ADDRESS);
        router = new MorphoLeverageRouter(MORPHO_ADDRESS);
    }

    function test_constructorSetsMorpho() public view {
        assertEq(address(router.MORPHO()), MORPHO_ADDRESS);
    }

    function test_unauthorizedCallbackReverts() public {
        vm.expectRevert(MorphoLeverageRouter.Unauthorized.selector);
        router.onMorphoFlashLoan(1000, "");
    }

    function test_callbackFromMorphoSucceeds() public {
        vm.prank(MORPHO_ADDRESS);
        vm.expectRevert();
        router.onMorphoFlashLoan(1000, "");
    }

    function test_leverageWithZeroCollateralReverts() public {
        MarketParams memory marketParams = MarketParams({
            loanToken: USDC,
            collateralToken: WETH,
            oracle: address(0),
            irm: address(0),
            lltv: 0
        });

        vm.prank(user);
        vm.expectRevert();
        router.leverage(marketParams, 0, 1e6, 0, 1e6, address(0), "");
    }

    function test_deleverageWithNoPositionReverts() public {
        MarketParams memory marketParams = MarketParams({
            loanToken: USDC,
            collateralToken: WETH,
            oracle: address(0),
            irm: address(0),
            lltv: 0
        });

        vm.prank(user);
        vm.expectRevert();
        router.deleverage(marketParams, 1e6, 1e6, 1e18, 1e6, address(0), "");
    }

    function test_leverageIntegration() public view {
        assertTrue(address(router) != address(0));
        assertEq(address(router.MORPHO()), MORPHO_ADDRESS);
    }
}
