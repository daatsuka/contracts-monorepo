// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IVotingPower} from "src/interfaces/IVotingPower.sol";

contract MockVotingPower is IVotingPower {
    mapping(address => uint256) public balances;

    function setVotingPower(address account, uint256 amount) external {
        balances[account] = amount;
    }

    function votingPower(address account) external view override returns (uint256) {
        return balances[account];
    }
}
