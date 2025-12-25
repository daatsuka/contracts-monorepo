// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IMorpho, MarketParams} from "@shared/src/interfaces/IMorpho.sol";
import {IMorphoFlashLoanCallback} from "@shared/src/interfaces/IMorphoFlashLoanCallback.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title MorphoLeverageRouter
/// @notice Enables atomic leverage/deleverage operations using Morpho Blue's native flashloans
/// @dev Uses Enso Finance for swaps, requires user to authorize this contract on Morpho
contract MorphoLeverageRouter is IMorphoFlashLoanCallback {
    using SafeERC20 for IERC20;

    IMorpho public immutable MORPHO;

    /// @notice Callback context stored during flashloan execution
    struct FlashLoanContext {
        address user;
        MarketParams marketParams;
        bool isLeverage;
        uint256 initialCollateral;
        uint256 minCollateralOut;
        uint256 borrowAmount;
        uint256 debtToRepay;
        uint256 collateralToWithdraw;
        uint256 minLoanTokenOut;
        address swapTarget;
        bytes swapData;
    }

    FlashLoanContext private _context;

    error Unauthorized();
    error SlippageExceeded();
    error SwapFailed();

    constructor(address _morpho) {
        MORPHO = IMorpho(_morpho);
    }

    /// @notice Leverage: deposit collateral and borrow to increase exposure
    function leverage(
        MarketParams calldata marketParams,
        uint256 initialCollateral,
        uint256 flashLoanAmount,
        uint256 minCollateralOut,
        uint256 borrowAmount,
        address swapTarget,
        bytes calldata swapData
    ) external {
        if (initialCollateral > 0) {
            IERC20(marketParams.collateralToken).safeTransferFrom(
                msg.sender,
                address(this),
                initialCollateral
            );
        }

        _context = FlashLoanContext({
            user: msg.sender,
            marketParams: marketParams,
            isLeverage: true,
            initialCollateral: initialCollateral,
            minCollateralOut: minCollateralOut,
            borrowAmount: borrowAmount,
            debtToRepay: 0,
            collateralToWithdraw: 0,
            minLoanTokenOut: 0,
            swapTarget: swapTarget,
            swapData: swapData
        });

        MORPHO.flashLoan(marketParams.loanToken, flashLoanAmount, abi.encode(true));
    }

    /// @notice Deleverage: repay debt and withdraw collateral
    function deleverage(
        MarketParams calldata marketParams,
        uint256 flashLoanAmount,
        uint256 debtToRepay,
        uint256 collateralToWithdraw,
        uint256 minLoanTokenOut,
        address swapTarget,
        bytes calldata swapData
    ) external {
        _context = FlashLoanContext({
            user: msg.sender,
            marketParams: marketParams,
            isLeverage: false,
            initialCollateral: 0,
            minCollateralOut: 0,
            borrowAmount: 0,
            debtToRepay: debtToRepay,
            collateralToWithdraw: collateralToWithdraw,
            minLoanTokenOut: minLoanTokenOut,
            swapTarget: swapTarget,
            swapData: swapData
        });

        MORPHO.flashLoan(marketParams.loanToken, flashLoanAmount, abi.encode(false));
    }

    /// @notice Morpho flashloan callback
    function onMorphoFlashLoan(uint256 assets, bytes calldata) external {
        if (msg.sender != address(MORPHO)) revert Unauthorized();

        FlashLoanContext memory ctx = _context;

        if (ctx.isLeverage) {
            _executeLeverage(ctx, assets);
        } else {
            _executeDeleverage(ctx, assets);
        }

        IERC20(ctx.marketParams.loanToken).forceApprove(address(MORPHO), assets);
    }

    function _executeLeverage(FlashLoanContext memory ctx, uint256 flashLoanAmount) internal {
        IERC20 loanToken = IERC20(ctx.marketParams.loanToken);
        IERC20 collateralToken = IERC20(ctx.marketParams.collateralToken);

        loanToken.forceApprove(ctx.swapTarget, flashLoanAmount);
        (bool success,) = ctx.swapTarget.call(ctx.swapData);
        if (!success) revert SwapFailed();

        uint256 collateralReceived = collateralToken.balanceOf(address(this)) - ctx.initialCollateral;
        if (collateralReceived < ctx.minCollateralOut) revert SlippageExceeded();

        uint256 totalCollateral = ctx.initialCollateral + collateralReceived;

        collateralToken.forceApprove(address(MORPHO), totalCollateral);
        MORPHO.supplyCollateral(ctx.marketParams, totalCollateral, ctx.user, "");

        MORPHO.borrow(ctx.marketParams, ctx.borrowAmount, 0, ctx.user, address(this));
    }

    function _executeDeleverage(FlashLoanContext memory ctx, uint256 flashLoanAmount) internal {
        IERC20 loanToken = IERC20(ctx.marketParams.loanToken);
        IERC20 collateralToken = IERC20(ctx.marketParams.collateralToken);

        loanToken.forceApprove(address(MORPHO), ctx.debtToRepay);
        MORPHO.repay(ctx.marketParams, ctx.debtToRepay, 0, ctx.user, "");

        MORPHO.withdrawCollateral(ctx.marketParams, ctx.collateralToWithdraw, ctx.user, address(this));

        collateralToken.forceApprove(ctx.swapTarget, ctx.collateralToWithdraw);
        (bool success,) = ctx.swapTarget.call(ctx.swapData);
        if (!success) revert SwapFailed();

        uint256 loanTokenBalance = loanToken.balanceOf(address(this));
        if (loanTokenBalance < ctx.minLoanTokenOut) revert SlippageExceeded();

        if (loanTokenBalance > flashLoanAmount) {
            loanToken.safeTransfer(ctx.user, loanTokenBalance - flashLoanAmount);
        }
    }
}
