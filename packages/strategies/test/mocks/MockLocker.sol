// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

contract MockLocker {
    /// @notice Execute a transaction on a target address
    /// @dev Matches the Executor.sol interface which returns (bool success_, bytes memory result_)
    function execute(address target, uint256 value, bytes calldata data)
        external
        returns (bool success, bytes memory result)
    {
        (success, result) = target.call{value: value}(data);
    }
}
