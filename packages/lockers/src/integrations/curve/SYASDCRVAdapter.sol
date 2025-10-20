// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {CurveLocker} from "@address-book/src/CurveEthereum.sol";
import {IDepositor} from "src/interfaces/IDepositor.sol";
import {SafeTransferLib} from "solady/src/utils/SafeTransferLib.sol";
import {IStandardizedYieldAdapter} from "@pendle/v2-sy/../interfaces/IStandardizedYieldAdapter.sol";

contract SYASDCRVAdapter is IStandardizedYieldAdapter {
    address public constant PIVOT_TOKEN = CurveLocker.SDTOKEN;

    constructor() {
        SafeTransferLib.safeApprove(CurveLocker.TOKEN, CurveLocker.DEPOSITOR, type(uint256).max);
    }

    ///////////////////////////////////////////////////////////////
    // --- DEPOSIT
    ///////////////////////////////////////////////////////////////

    function getAdapterTokensDeposit() external pure returns (address[] memory tokens) {
        tokens = new address[](1);
        tokens[0] = CurveLocker.TOKEN;
    }

    function previewConvertToDeposit(
        address,
        /*tokenIn*/
        uint256 amountIn
    )
        external
        view
        returns (uint256)
    {
        return _calculatePivotTokensMinted(amountIn);
    }

    function convertToDeposit(
        address,
        /*tokenIn*/
        uint256 amountTokenIn
    )
        external
        returns (uint256 amountOut)
    {
        amountOut = _calculatePivotTokensMinted(amountTokenIn);
        IDepositor(CurveLocker.DEPOSITOR).deposit(amountTokenIn, true, false, msg.sender);
    }

    function _calculatePivotTokensMinted(uint256 amountTokenIn) internal view returns (uint256) {
        return amountTokenIn + IDepositor(CurveLocker.DEPOSITOR).incentiveToken();
    }

    ///////////////////////////////////////////////////////////////
    // --- REDEEM
    ///////////////////////////////////////////////////////////////

    function getAdapterTokensRedeem() external pure override returns (address[] memory tokens) {
        tokens = new address[](0);
    }

    function previewConvertToRedeem(
        address,
        /*tokenOut*/
        uint256 /*amountIn*/
    )
        external
        pure
        returns (uint256)
    {
        return 0;
    }

    function convertToRedeem(
        address,
        /*tokenOut*/
        uint256 /*amountYieldTokenIn*/
    )
        external
        pure
        returns (uint256)
    {
        revert("REDEEM_NOT_SUPPORTED");
    }
}
