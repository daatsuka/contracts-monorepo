// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

/// @notice Delegation record.
struct Delegation {
    address delegator;
    address delegatee;
    uint256 amount;
    uint256 expiry;
}

/// @notice Interface for vlSDT boost delegation registry.
interface IBoostRegistry {
    // Events
    event DelegationCreated(uint256 indexed id, address indexed delegator, address indexed delegatee, uint256 amount, uint256 expiry);
    event OperatorSet(address indexed delegator, address indexed operator, bool approved);

    // Errors
    error ZERO_ADDRESS();
    error ZERO_AMOUNT();
    error INVALID_EXPIRY();
    error INSUFFICIENT_BALANCE();
    error NOT_OPERATOR();
    error AUTH_GOVERNANCE_ONLY();

    /// @notice Create a boost delegation.
    function boost(address delegator, uint256 amount, uint256 endtime, address recipient) external;

    /// @notice Get delegable balance for an account.
    function delegableBalance(address account) external view returns (uint256);

    /// @notice Check if an address is approved operator for delegator.
    function isOperator(address delegator, address operator) external view returns (bool);

    /// @notice Set operator approval.
    function setOperator(address operator, bool approved) external;

    /// @notice Get total amount delegated out by user (active delegations only).
    function delegatedOut(address user) external returns (uint256);

    /// @notice Get total amount delegated in to user (active delegations only).
    function delegatedIn(address user) external returns (uint256);

    /// @notice Get delegation by ID.
    function getDelegation(uint256 id) external view returns (Delegation memory);

    /// @notice Get active delegation IDs where user is delegator.
    function getDelegationsFrom(address user) external returns (uint256[] memory);

    /// @notice Get active delegation IDs where user is delegatee.
    function getDelegationsTo(address user) external returns (uint256[] memory);
}
