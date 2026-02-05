// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

/// @notice Interface for voting power source (vlSDT or similar).
interface IVotingPower {
    /// @notice Get voting power for an account.
    /// @param account The account to check.
    /// @return Voting power amount.
    function votingPower(address account) external view returns (uint256);
}
