// SPDX-License-Identifier: MIT
pragma solidity ^0.8.7;

interface IFeeDistributor {
    function claim() external returns (uint256);

    function token() external view returns (address);

    function checkpoint_token() external;

    function checkpoint_total_supply() external;

    function recover_balance(address token) external;

    function kill_me() external;

    function emergency_return() external returns (address);

    function admin() external returns (address);
}

/// @notice Extended interface for FeeDistributor with all functions
/// @dev Use this for tests and direct interactions, use IFeeDistributor for selector-based calls
interface IFeeDistributorFull {
    function claim() external returns (uint256);

    function claim(address _addr) external returns (uint256);

    function claim_many(address[20] calldata _receivers) external returns (bool);

    function token() external view returns (address);

    function voting_escrow() external view returns (address);

    function start_time() external view returns (uint256);

    function time_cursor() external view returns (uint256);

    function last_token_time() external view returns (uint256);

    function tokens_per_week(uint256 week) external view returns (uint256);

    function checkpoint_token() external;

    function checkpoint_total_supply() external;

    function can_checkpoint_token() external view returns (bool);

    function toggle_allow_checkpoint_token() external;

    function recover_balance(address token) external;

    function kill_me() external;

    function is_killed() external view returns (bool);

    function emergency_return() external view returns (address);

    function admin() external view returns (address);

    function future_admin() external view returns (address);

    function commit_admin(address _addr) external;

    function accept_admin() external;
}
