// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

/// @notice Interface for vlSDT boost delegation registry.
/// @dev Uses aggregated accounting - individual delegations tracked via events only.
interface IBoostRegistry {
    // Events
    event Boost(address indexed delegator, address indexed recipient, uint256 amount, uint256 expiry);
    event OperatorSet(address indexed delegator, address indexed operator, bool approved);

    // Errors
    error ZERO_ADDRESS();
    error ZERO_AMOUNT();
    error INVALID_EXPIRY();
    error INSUFFICIENT_BALANCE();
    error NOT_OPERATOR();
    error AUTH_GOVERNANCE_ONLY();

    /// @notice Create a boost delegation.
    /// @param delegator Address delegating the boost.
    /// @param amount Amount of boost to delegate.
    /// @param endtime End timestamp (will be rounded down to week boundary).
    /// @param recipient Address receiving the boost.
    function boost(address delegator, uint256 amount, uint256 endtime, address recipient) external;

    /// @notice Get delegable balance for an account (voting power - active delegated out).
    /// @param account The account to check.
    /// @return Available balance for delegation.
    function delegableBalance(address account) external view returns (uint256);

    /// @notice Check if an address is approved operator for delegator.
    /// @param delegator The delegator address.
    /// @param operator The operator address.
    /// @return True if operator is approved.
    function isOperator(address delegator, address operator) external view returns (bool);

    /// @notice Set operator approval.
    /// @param operator The operator address.
    /// @param approved Whether to approve or revoke.
    function setOperator(address operator, bool approved) external;

    /// @notice Get total active amount delegated out by user.
    /// @param user The user address.
    /// @return Total active delegated out amount.
    function delegatedOut(address user) external view returns (uint256);

    /// @notice Get total active amount delegated in to user.
    /// @param user The user address.
    /// @return Total active received amount.
    function delegatedIn(address user) external view returns (uint256);
}
