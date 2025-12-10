// SPDX-License-Identifier: GPL-3.0
pragma solidity 0.8.28;

/// @title IYbFeeDistributor
/// @notice Interface for the YieldBasis Fee Distributor contract
/// @dev Vyper contract that distributes fee rewards to veYB holders
interface IYbFeeDistributor {
    /// @notice Claim fee rewards for a veYB holder
    /// @param receiver Address to receive rewards (must be veYB holder or escrow)
    /// @param epoch_count Number of epochs to claim (max 50)
    /// @param use_vest Whether receiver is a vesting escrow
    function claim(address receiver, uint256 epoch_count, bool use_vest) external;

    /// @notice Preview claimable amounts for a user (must be renamed to view in ABI)
    /// @param receiver User who will be receiving the claim
    /// @param epoch_count Number of epochs to claim
    /// @param use_vest Claim for a user in one of the vests
    /// @return tokens Array of token addresses
    /// @return amounts Array of amounts claimable
    function preview_claim(address receiver, uint256 epoch_count, bool use_vest)
        external
        returns (address[] memory tokens, uint256[] memory amounts);

    /// @notice Get the last claimed epoch for a user
    /// @param user User address
    /// @return epoch The last claimed epoch timestamp
    function last_claimed_for(address user) external view returns (uint256 epoch);

    /// @notice Get the initial epoch timestamp
    /// @return The initial epoch timestamp
    function INITIAL_EPOCH() external view returns (uint256);

    /// @notice Get the balances for a specific epoch and token
    /// @param epoch Epoch timestamp
    /// @param token Token address
    /// @return balance The balance for that epoch
    function balances_for_epoch(uint256 epoch, address token) external view returns (uint256 balance);

    /// @notice Check if the contract is killed
    /// @return killed True if killed
    function is_killed() external view returns (bool killed);
}
