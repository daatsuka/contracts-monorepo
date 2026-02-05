// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

/// @notice Point struct for linear decay tracking.
struct Point {
    uint256 bias;   // Value at last checkpoint
    uint256 slope;  // Decay rate (per second)
    uint256 ts;     // Last checkpoint timestamp
}

/// @notice Interface for vlSDT boost delegation registry.
interface IBoostRegistry {
    // Events - updated to include slope/bias
    event Boost(
        address indexed delegator,
        address indexed recipient,
        uint256 bias,
        uint256 slope,
        uint256 start
    );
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

    /// @notice Get total active amount delegated out by user.
    function delegatedOut(address user) external view returns (uint256);

    /// @notice Get total active amount delegated in to user.
    function delegatedIn(address user) external view returns (uint256);

    /// @notice Checkpoint a user's delegated and received points.
    function checkpointUser(address user) external;
}
