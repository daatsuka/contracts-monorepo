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

contract MockVotingPower is IVlSDT {
    mapping(address => uint256) public balances;
    uint256 internal _totalSupply;

    function setVotingPower(address account, uint256 amount) external {
        balances[account] = amount;
    }

    function setTotalSupply(uint256 supply) external {
        _totalSupply = supply;
    }

    function balanceOf(address account) external view override returns (uint256) {
        return balances[account];
    }

    function totalSupply() external view override returns (uint256) {
        return _totalSupply;
    }
}
