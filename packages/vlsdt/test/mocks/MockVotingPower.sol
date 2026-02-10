// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IVlSDT} from "src/interfaces/IVlSDT.sol";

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
