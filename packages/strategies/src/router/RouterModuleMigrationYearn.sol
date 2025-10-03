// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IRouterModule} from "src/interfaces/IRouterModule.sol";
import {IPermit2, ISignatureTransfer} from "@interfaces/IPermit2.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";

contract RouterModuleMigrationYearn is IRouterModule {
    using SafeERC20 for IYearnVault;

    string public constant name = type(RouterModuleMigrationYearn).name;
    string public constant version = "1.1.0";

    error VaultNotCompatible();

    /// @notice Migrates shares from yearn to a reward vault
    /// @dev The account must have approved the token to the router contract
    /// @param from The address of the old vault
    /// @param to The address of the new reward vault
    /// @param shares The number of shares to migrate
    function migrate(address from, address to, uint256 shares) external {
        address asset = IERC4626(to).asset();
        require(IYearnVault(from).token() == asset, VaultNotCompatible());

        // 1. Transfer the token of the user to the router contract
        IYearnVault(from).safeTransferFrom(msg.sender, address(this), shares);

        _migrate(from, to, asset, shares);
    }

    /// @notice Migrates shares from yearn to a reward vault using Permit2
    /// @param from The address of the old vault
    /// @param to The address of the new reward vault
    /// @param shares The number of shares to migrate
    /// @param nonce The nonce of the permit message
    /// @param deadline The deadline of the permit message
    /// @param signature The signature to verify
    function migrate(
        address from,
        address to,
        uint256 shares,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) external {
        address asset = IERC4626(to).asset();
        require(IYearnVault(from).token() == asset, VaultNotCompatible());

        IPermit2(CommonUniversal.PERMIT2).permitTransferFrom(
            ISignatureTransfer.PermitTransferFrom({
                permitted: ISignatureTransfer.TokenPermissions({
                    token: from,
                    amount: shares
                }),
                nonce: nonce,
                deadline: deadline
            }),
            ISignatureTransfer.SignatureTransferDetails({
                to: address(this),
                requestedAmount: shares
            }),
            msg.sender,
            signature
        );

        _migrate(from, to, asset, shares);
    }

    function _migrate(
        address from,
        address to,
        address asset,
        uint256 shares
    ) internal {
        // Withdraw the tokens in the old vault
        IYearnVault(from).withdraw(shares);

        // Deposit the tokens in the reward vault
        IYearnVault(asset).forceApprove(to, shares);
        IERC4626(to).deposit(shares, msg.sender);
    }
}

interface IYearnVault is IERC20 {
    function withdraw(uint256 maxShares) external returns (uint256);
    function token() external view returns (address);
    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) external returns (bool);
}
