// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {RouterModuleBase} from "src/router/modules/RouterModuleBase.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";

contract RouterModuleMigrationCurve is RouterModuleBase {
    using SafeERC20 for ILiquidityGauge;

    string public constant name = type(RouterModuleMigrationCurve).name;
    string public constant version = "2.0.0";

    error VaultNotCompatible();

    /// @notice Migrates shares from a liquidity gauge to a reward vault
    /// @param from The address of the old vault
    /// @param to The address of the new reward vault
    /// @param shares The number of shares to migrate
    /// @dev The caller must have transferred the LP tokens to the router contract.
    ///      In order to do so, call the `RouterModuleERC20Manager` module beforehand.
    ///      Example:
    ///      ```solidity
    ///      RouterModuleERC20Manager.transferFrom(from, msg.sender, address(this), shares);
    ///      ```
    ///      Permit2 is supported.
    function migrate(address from, address to, uint256 shares) external onlyDelegateCall {
        address asset = IERC4626(to).asset();
        require(ILiquidityGauge(from).lp_token() == asset, VaultNotCompatible());

        // Withdraw the tokens in the old vault
        ILiquidityGauge(from).withdraw(shares);

        // Deposit the tokens in the reward vault
        ILiquidityGauge(asset).forceApprove(to, shares);
        IERC4626(to).deposit(shares, msg.sender);
    }
}
