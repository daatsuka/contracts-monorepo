// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {StrategyWrapperLeverageRouter} from "src/lending/StrategyWrapperLeverageRouter.sol";
import {IMorpho, MarketParams} from "@shared/src/interfaces/IMorpho.sol";
import {IStrategyWrapper} from "src/lending/interfaces/IStrategyWrapper.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract StrategyWrapperLeverageRouterTest is Test {
    StrategyWrapperLeverageRouter public router;

    address constant MORPHO = 0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb;
    address constant ENSO = 0x80EbA3855878739F4710233A8a19d89Bdd2ffB8E;

    address user;

    function setUp() public {
        vm.createSelectFork(vm.envOr("ETH_RPC_URL", string("https://eth.llamarpc.com")));
        router = new StrategyWrapperLeverageRouter(MORPHO, ENSO);
        user = makeAddr("user");
    }

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    function test_constructorSetsImmutables() public view {
        assertEq(address(router.MORPHO()), MORPHO);
        assertEq(router.ENSO(), ENSO);
    }

    function test_constructorRevertsOnZeroMorpho() public {
        vm.expectRevert(StrategyWrapperLeverageRouter.ZeroAddress.selector);
        new StrategyWrapperLeverageRouter(address(0), ENSO);
    }

    function test_constructorRevertsOnZeroEnso() public {
        vm.expectRevert(StrategyWrapperLeverageRouter.ZeroAddress.selector);
        new StrategyWrapperLeverageRouter(MORPHO, address(0));
    }

    /*//////////////////////////////////////////////////////////////
                            CALLBACK
    //////////////////////////////////////////////////////////////*/

    function test_unauthorizedCallbackReverts() public {
        vm.expectRevert(StrategyWrapperLeverageRouter.Unauthorized.selector);
        router.onMorphoFlashLoan(1000, "");
    }

    /*//////////////////////////////////////////////////////////////
                            LEVERAGE
    //////////////////////////////////////////////////////////////*/

    function test_leverageRevertsOnZeroWrapper() public {
        MarketParams memory params;

        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.ZeroAddress.selector);
        router.leverage(IStrategyWrapper(address(0)), params, 0, 1000, 0, 1000, "");
    }

    function test_leverageRevertsOnInvalidWrapper() public {
        IStrategyWrapper wrapper = IStrategyWrapper(makeAddr("wrapper"));
        MarketParams memory params;
        params.collateralToken = makeAddr("wrongToken");

        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.InvalidWrapper.selector);
        router.leverage(wrapper, params, 0, 1000, 0, 1000, "");
    }

    /*//////////////////////////////////////////////////////////////
                            DELEVERAGE
    //////////////////////////////////////////////////////////////*/

    function test_deleverageRevertsOnZeroWrapper() public {
        MarketParams memory params;

        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.ZeroAddress.selector);
        router.deleverage(IStrategyWrapper(address(0)), params, 1000, 1000, 100, 900, "");
    }

    function test_deleverageRevertsOnZeroCollateral() public {
        IStrategyWrapper wrapper = IStrategyWrapper(makeAddr("wrapper"));
        MarketParams memory params;
        params.collateralToken = address(wrapper);

        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.ZeroAmount.selector);
        router.deleverage(wrapper, params, 1000, 1000, 0, 900, "");
    }

    function test_deleverageRevertsOnInvalidWrapper() public {
        IStrategyWrapper wrapper = IStrategyWrapper(makeAddr("wrapper"));
        MarketParams memory params;
        params.collateralToken = makeAddr("wrongToken");

        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.InvalidWrapper.selector);
        router.deleverage(wrapper, params, 1000, 1000, 100, 900, "");
    }

}
