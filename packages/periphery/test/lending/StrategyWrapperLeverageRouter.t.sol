// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {StrategyWrapperLeverageRouter} from "src/lending/StrategyWrapperLeverageRouter.sol";
import {IMorpho, MarketParams, Id, MarketParamsLib} from "@shared/src/interfaces/IMorpho.sol";
import {IStrategyWrapper} from "src/lending/interfaces/IStrategyWrapper.sol";

contract StrategyWrapperLeverageRouterTest is Test {
    using MarketParamsLib for MarketParams;

    StrategyWrapperLeverageRouter public router;

    IMorpho constant MORPHO = IMorpho(0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb);
    address constant ENSO = 0x80EbA3855878739F4710233A8a19d89Bdd2ffB8E;
    bytes32 constant MARKET_ID = 0xa67cfcdf2a2637c78fd6e1879e27448be7abe90c6ef1be4a1ca4337db886c8e3;
    address constant COLLATERAL = 0xF7dAf52958690F1dc89CD377d638e9Fc94E76ACF;

    IStrategyWrapper wrapper;
    MarketParams marketParams;
    address user;

    function setUp() public {
        vm.createSelectFork("mainnet", 24_189_504);
        router = new StrategyWrapperLeverageRouter(address(MORPHO), ENSO);
        marketParams = MORPHO.idToMarketParams(Id.wrap(MARKET_ID));
        wrapper = IStrategyWrapper(COLLATERAL);
        user = makeAddr("user");
    }

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    function test_constructorSetsImmutables() public view {
        assertEq(address(router.MORPHO()), address(MORPHO));
        assertEq(router.ENSO(), ENSO);
    }

    function test_constructorRevertsOnZeroMorpho() public {
        vm.expectRevert(StrategyWrapperLeverageRouter.ZeroAddress.selector);
        new StrategyWrapperLeverageRouter(address(0), ENSO);
    }

    function test_constructorRevertsOnZeroEnso() public {
        vm.expectRevert(StrategyWrapperLeverageRouter.ZeroAddress.selector);
        new StrategyWrapperLeverageRouter(address(MORPHO), address(0));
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
        MarketParams memory params;
        params.collateralToken = makeAddr("wrongToken");

        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.InvalidWrapper.selector);
        router.leverage(wrapper, params, 0, 1000, 0, 1000, "");
    }

    function test_leverageRevertsOnMarketMismatch() public {
        MarketParams memory badParams = marketParams;
        badParams.lltv = 1; // Different LLTV → different market ID
        badParams.collateralToken = address(wrapper);

        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.MarketMismatch.selector);
        router.leverage(wrapper, badParams, 0, 1000, 0, 1000, "");
    }

    /*//////////////////////////////////////////////////////////////
                        LEVERAGE WITH TOKEN
    //////////////////////////////////////////////////////////////*/

    function test_leverageWithTokenRevertsOnZeroInputToken() public {
        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.ZeroAddress.selector);
        router.leverageWithToken(wrapper, marketParams, address(0), 1000, 5000, 0, 5000, "", "");
    }

    function test_leverageWithTokenRevertsOnZeroInputAmount() public {
        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.ZeroAmount.selector);
        router.leverageWithToken(wrapper, marketParams, marketParams.loanToken, 0, 5000, 0, 5000, "", "");
    }

    function test_leverageWithTokenRevertsOnMissingInputSwapData() public {
        address randomToken = makeAddr("WETH");

        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.MissingInputSwapData.selector);
        router.leverageWithToken(wrapper, marketParams, randomToken, 1000, 5000, 0, 5000, "", "");
    }

    function test_leverageWithTokenAllowsEmptyInputSwapDataForLoanToken() public {
        // Should NOT revert with MissingInputSwapData when inputToken == loanToken
        // Will revert later (no approval/balance), but the validation passes
        vm.prank(user);
        try router.leverageWithToken(wrapper, marketParams, marketParams.loanToken, 1000, 5000, 0, 5000, "", "") {
            // If it succeeds, that's fine too
        } catch (bytes memory reason) {
            // It should revert on safeTransferFrom or later, NOT on MissingInputSwapData
            assertFalse(
                keccak256(reason) == keccak256(abi.encodeWithSelector(StrategyWrapperLeverageRouter.MissingInputSwapData.selector)),
                "Should not revert with MissingInputSwapData for loan token"
            );
        }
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
        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.ZeroAmount.selector);
        router.deleverage(wrapper, marketParams, 1000, 1000, 0, 900, "");
    }

    function test_deleverageRevertsOnInvalidWrapper() public {
        MarketParams memory params;
        params.collateralToken = makeAddr("wrongToken");

        vm.prank(user);
        vm.expectRevert(StrategyWrapperLeverageRouter.InvalidWrapper.selector);
        router.deleverage(wrapper, params, 1000, 1000, 100, 900, "");
    }
}
