// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

/// @notice Assumed interface for vlSDT boost delegation registry.
/// @dev To be implemented separately. Marketplace depends on this.
interface IBoostRegistry {
    /// @notice Create a boost delegation.
    /// @param delegator Address delegating the boost (must have approved caller as operator).
    /// @param amount Amount of vlSDT boost to delegate.
    /// @param endtime End timestamp (must be week-aligned).
    /// @param recipient Address receiving the boost.
    function boost(address delegator, uint256 amount, uint256 endtime, address recipient) external;

    /// @notice Get delegable balance for an account.
    /// @param account The account to check.
    /// @return Available boost amount that can be delegated.
    function delegableBalance(address account) external view returns (uint256);

    /// @notice Check if an address is approved operator for delegator.
    /// @param delegator The boost owner.
    /// @param operator The potential operator.
    /// @return True if operator is approved.
    function isOperator(address delegator, address operator) external view returns (bool);
}
