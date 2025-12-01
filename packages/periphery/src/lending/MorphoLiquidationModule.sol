// SPDX-License-Identifier: MIT
pragma solidity >=0.8.28;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/interfaces/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";
import {IMorpho, MarketParams} from "@shared/src/interfaces/IMorpho.sol";
import {IStrategyWrapper} from "src/lending/interfaces/IStrategyWrapper.sol";
import {IMorphoLiquidationModule} from "src/lending/interfaces/IMorphoLiquidationModule.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";

/**
 * @title Morpho Blue Liquidation Module (Stake DAO)
 * @notice Abstract helper for liquidators operating Stake DAO wrapper-collateral markets on Morpho Blue.
 *         - Initiates liquidations on Morpho Blue.
 *         - Handles the `onMorphoLiquidate` callback securely (callable only by Morpho),
 *           measures the exact seized wrapper amount using a balance delta, and claims it via
 *           `StrategyWrapper.claimLiquidation` to realign reward accounting.
 *         - Contains a default implementation of the post-liquidation hook that swaps the unwrapped version
 *           of the collateral for the loan asset in order to repay the debt.
 *         - Supports both Morpho liquidation input styles (seizedAssets or repaidShares) without relying on
 *           price math, avoiding rounding mismatches.
 * @dev Assumptions and responsibilities:
 *      - The `collateralToken` of the market is a `IStrategyWrapper` (Stake DAO StrategyWrapper for Morpho).
 *      - `liquidate` encodes this contract's pre-callback wrapper balance; in the callback we compute
 *        `seizedAssets = currentBalance - preBalance` to determine the exact seized amount.
 *      - Inheritors is free to override `_swapToLoanToken` (e.g., swap unwrapped collateral for the loan token) to
 *        implement a custom liquidation swap logic.
 *      - Only addresses with `LIQUIDATOR_ROLE` may call `liquidate`; only addresses with `DEFAULT_ADMIN_ROLE`
 *        may call `sweepToken`. Only Morpho Blue may call `onMorphoLiquidate`.
 *      - This contract is configured for mainnet. If you want to use it on a different network, you need to override the `_morpho` function.
 * @author Stake DAO
 * @custom:contact contact@stakedao.org
 */
contract MorphoLiquidationModule is AccessControl, ReentrancyGuard, IMorphoLiquidationModule {
    using SafeERC20 for IERC20;

    bytes32 public constant LIQUIDATOR_ROLE = keccak256("LIQUIDATOR_ROLE");

    constructor(address _owner) {
        require(_owner != address(0), InvalidAddress());
        _grantRole(DEFAULT_ADMIN_ROLE, _owner);
        _grantRole(LIQUIDATOR_ROLE, _owner);
    }

    modifier onlyMorphoBlue() {
        require(msg.sender == address(_morpho()), OnlyMorphoBlue());
        _;
    }

    /// @notice Liquidate a position on Morpho
    /// @dev Only liquidators can call this function
    /// @param marketParams The market parameters of the position
    /// @param borrower The owner of the position
    /// @param seizedAssets The amount of collateral to seize
    /// @param repaidShares The amount of shares to repay
    /// @return The amount of collateral seized
    /// @return The amount of shares repaid
    function liquidate(
        MarketParams calldata marketParams,
        address borrower,
        uint256 seizedAssets,
        uint256 repaidShares,
        bytes calldata swapData
    ) external onlyRole(LIQUIDATOR_ROLE) returns (uint256, uint256) {
        uint256 preCollateralBalance = IERC20(marketParams.collateralToken).balanceOf(address(this));
        bytes memory data =
            abi.encode(marketParams.collateralToken, preCollateralBalance, marketParams.loanToken, borrower, swapData);
        return _morpho().liquidate(marketParams, borrower, seizedAssets, repaidShares, data);
    }

    /// @notice Callback function called by Morpho Blue after a liquidation event. It automatically claims the
    ////        liquidated amount of the Stake DAO LP tokens and receive the unwrapped version of the collateral.
    /// @dev Only Morpho Blue can call this function
    /// @param repaidAssets The amount of debt to repay in loan asset. Pulled by Morpho Blue after calling this function.
    /// @param data The data passed to the liquidation event
    function onMorphoLiquidate(uint256 repaidAssets, bytes calldata data) external onlyMorphoBlue nonReentrant {
        (address collateral, uint256 preCollateralBalance, address loanToken, address victim, bytes memory swapData) =
            abi.decode(data, (address, uint256, address, address, bytes));

        // Calculate the amount of collateral seized
        uint256 seizedAssets = IERC20(collateral).balanceOf(address(this)) - preCollateralBalance;

        // Unwrap the collateral earned from the liquidation process for the Stake DAO LP tokens
        IStrategyWrapper(collateral).claimLiquidation(address(this), victim, seizedAssets);

        // Swap seized collateral for loan token
        _swapToLoanToken(swapData);
        IERC20(loanToken).approve(address(_morpho()), repaidAssets);
    }

    /// @notice Transfer a token held by this contract to an address
    /// @dev Only addresses with `DEFAULT_ADMIN_ROLE` can call this function
    /// @param token The address of the token to transfer. Must be 0 for native ETH sweep.
    /// @param to The address to transfer the token to
    /// @param amount The amount of the token to transfer
    function sweepToken(address token, address to, uint256 amount) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(to != address(0), InvalidAddress());
        if (token == address(0) || token == Common.ETH_ERC20_PLACEHOLDER) to.call{value: amount}("");
        else IERC20(token).safeTransfer(to, amount);
    }

    ///////////////////////////////////////////////////////////////
    // --- VIRTUAL FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Swaps the unwrapped collateral for the loan asset in order to repay the debt.
    /// @param swapData Each element of the array represents a swap action. Itis an encoded
    ///                 tuple of the target address and the data to call the target.
    function _swapToLoanToken(bytes memory swapData) internal virtual {
        bytes[] memory transactions = abi.decode(swapData, (bytes[]));
        for (uint256 i; i < transactions.length; i++) {
            (address target, bytes memory data) = abi.decode(transactions[i], (address, bytes));
            Address.functionCall(target, data);
        }
    }

    function _morpho() internal view virtual returns (IMorpho) {
        return IMorpho(Common.MORPHO_BLUE);
    }
}
