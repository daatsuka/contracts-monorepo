// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

/// @notice Interface for vlSDT boost source.
interface IVlSDT {
    /// @notice Get boost balance for an account.
    /// @param account The account to check.
    /// @return Boost amount.
    function balanceOf(address account) external view returns (uint256);

    /// @notice Get total supply.
    /// @return Total supply.
    function totalSupply() external view returns (uint256);
}
