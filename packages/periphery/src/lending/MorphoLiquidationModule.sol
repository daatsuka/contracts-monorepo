// SPDX-License-Identifier: MIT
pragma solidity >=0.8.28;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/interfaces/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {Lending} from "@address-book/src/SDEthereum.sol";
import {IMorpho, MarketParams, IPreLiquidation} from "@shared/src/interfaces/IMorpho.sol";
import {IStrategyWrapper} from "src/lending/interfaces/IStrategyWrapper.sol";
import {IMorphoLiquidationModule} from "src/lending/interfaces/IMorphoLiquidationModule.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";

/**
 * @title Morpho Blue Liquidation Module (Stake DAO)
 * @notice Helper for liquidators operating Stake DAO wrapper-collateral markets on Morpho Blue.
 *         - Initiates both standard liquidations (`liquidate`) and pre-liquidations (`preLiquidate` against a Morpho pre-liq contract).
 *         - Handles Morpho callbacks securely, measures seized wrapper via balance delta, and claims it via `StrategyWrapper.claimLiquidation`.
 *         - Default post-liquidation hook swaps unwrapped collateral for the loan asset. Override `_swapToLoanToken` to customize.
 *         - Supports Morpho seizedAssets or repaidShares input styles without off-chain price math.
 * @dev Assumptions and responsibilities:
 *      - The `collateralToken` of the market is an `IStrategyWrapper`.
 *      - Entrypoints encode the pre-callback wrapper balance; callbacks compute `seizedAssets = currentBalance - preBalance`.
 *      - Only `LIQUIDATOR_ROLE` may call entrypoints.
 *      - Only `DEFAULT_ADMIN_ROLE` may call `sweepToken`
 *      - Only Morpho may call `onMorphoLiquidate`.
 *      - Only the pre-liq contract that initiated the pre-liquidation flow can call `onPreLiquidate`.
 *      - This contract is configured for mainnet. Override `_morpho` for other networks.
 *      - Liquidators are trusted. Pre-liq params are not validated here.
 * @author Stake DAO
 * @custom:contact contact@stakedao.org
 */
contract MorphoLiquidationModule is AccessControl, ReentrancyGuard, IMorphoLiquidationModule {
    using SafeERC20 for IERC20;

    bytes32 public constant LIQUIDATOR_ROLE = keccak256("LIQUIDATOR_ROLE");

    address private transient expectPreLiquidationAddress;

    constructor(address _owner) {
        require(_owner != address(0), InvalidAddress());
        _grantRole(DEFAULT_ADMIN_ROLE, _owner);
        _grantRole(LIQUIDATOR_ROLE, _owner);
    }

    modifier onlyMorpho() {
        require(msg.sender == address(_morpho()), OnlyMorpho());
        _;
    }

    modifier onlyPreLiquidator() {
        require(msg.sender == expectPreLiquidationAddress, OnlyPreLiquidator());
        _;
        delete expectPreLiquidationAddress;
    }

    ///////////////////////////////////////////////////////////////
    // --- LIQUIDATIONS
    ///////////////////////////////////////////////////////////////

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
    function onMorphoLiquidate(uint256 repaidAssets, bytes calldata data) external onlyMorpho nonReentrant {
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

    ///////////////////////////////////////////////////////////////
    // --- PRE-LIQUIDATIONS
    ///////////////////////////////////////////////////////////////

    /**
     * @notice Pre-liquidate a position via a Morpho PreLiquidation contract.
     * @dev Only liquidators can call this. Sets transient storage so only the expected pre-liq contract may call `onPreLiquidate`.
     * @param preLiquidator The PreLiquidation contract address.
     * @param marketParams The market parameters of the position.
     * @param borrower The owner of the position.
     * @param seizedAssets The amount of collateral to seize (or 0 if repaidShares is set).
     * @param repaidShares The amount of borrow shares to repay (or 0 if seizedAssets is set).
     * @param swapData Encoded swap actions to convert seized collateral into loan token in the callback.
     * @return The amount of collateral seized.
     * @return The amount of shares repaid.
     */
    function preLiquidate(
        IPreLiquidation preLiquidator,
        MarketParams calldata marketParams,
        address borrower,
        uint256 seizedAssets,
        uint256 repaidShares,
        bytes calldata swapData
    ) external onlyRole(LIQUIDATOR_ROLE) returns (uint256, uint256) {
        uint256 preCollateralBalance = IERC20(marketParams.collateralToken).balanceOf(address(this));
        bytes memory data =
            abi.encode(marketParams.collateralToken, preCollateralBalance, marketParams.loanToken, borrower, swapData);

        // set transient storage
        expectPreLiquidationAddress = address(preLiquidator);

        return preLiquidator.preLiquidate(borrower, seizedAssets, repaidShares, data);
    }

    /**
     * @notice Callback invoked by the expected PreLiquidation contract after a pre-liquidation.
     * @dev Only the pre-liq contract set in `preLiquidate` may call this function.
     * @param repaidAssets The amount of debt (loan token) to repay; approved to the pre-liq contract.
     * @param data Encoded collateral address, pre-callback balance, loan token, victim, and swapData.
     */
    function onPreLiquidate(uint256 repaidAssets, bytes calldata data) external onlyPreLiquidator nonReentrant {
        (address collateral, uint256 preCollateralBalance, address loanToken, address victim, bytes memory swapData) =
            abi.decode(data, (address, uint256, address, address, bytes));

        // Calculate the amount of collateral seized
        uint256 seizedAssets = IERC20(collateral).balanceOf(address(this)) - preCollateralBalance;

        // Unwrap the collateral earned from the liquidation process for the Stake DAO LP tokens
        IStrategyWrapper(collateral).claimLiquidation(address(this), victim, seizedAssets);

        // Swap seized collateral for loan token
        _swapToLoanToken(swapData);
        IERC20(loanToken).approve(msg.sender, repaidAssets);
    }

    ///////////////////////////////////////////////////////////////
    // --- UTILS FUNCTIONS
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

    /// @notice Transfer a token held by this contract to an address
    /// @dev Only addresses with `DEFAULT_ADMIN_ROLE` can call this function
    /// @param token The address of the token to transfer. Must be 0 for native ETH sweep.
    /// @param to The address to transfer the token to
    /// @param amount The amount of the token to transfer
    function sweepToken(address token, address to, uint256 amount) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(to != address(0), InvalidAddress());
        if (token == address(0) || token == External.ETH_ERC20_PLACEHOLDER) to.call{value: amount}("");
        else IERC20(token).safeTransfer(to, amount);
    }

    function _morpho() internal view virtual returns (IMorpho) {
        return IMorpho(Lending.MORPHO_BLUE);
    }
}
