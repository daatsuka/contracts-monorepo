// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Delegation, IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";

contract MockBoostRegistry is IBoostRegistry {
    mapping(address => uint256) public delegableBalances;
    mapping(address => mapping(address => bool)) public operators;

    // Track boost calls for verification
    struct BoostCall {
        address caller;
        address delegator;
        uint256 amount;
        uint256 endtime;
        address recipient;
    }
    BoostCall[] public boostCalls;

    function setDelegableBalance(address account, uint256 balance) external {
        delegableBalances[account] = balance;
    }

    /// @notice IBoostRegistry: Set operator approval for msg.sender
    function setOperator(address operator, bool approved) external override {
        operators[msg.sender][operator] = approved;
        emit OperatorSet(msg.sender, operator, approved);
    }

    function boost(address delegator, uint256 amount, uint256 endtime, address recipient) external override {
        boostCalls.push(BoostCall({
            caller: msg.sender,
            delegator: delegator,
            amount: amount,
            endtime: endtime,
            recipient: recipient
        }));
    }

    function delegableBalance(address account) external view override returns (uint256) {
        return delegableBalances[account];
    }

    function isOperator(address delegator, address operator) external view override returns (bool) {
        return operators[delegator][operator];
    }

    function getBoostCallCount() external view returns (uint256) {
        return boostCalls.length;
    }

    function getLastBoostCall() external view returns (BoostCall memory) {
        require(boostCalls.length > 0, "No boost calls");
        return boostCalls[boostCalls.length - 1];
    }

    // New interface functions - return empty/zero for mock purposes
    function delegatedOut(address) external pure override returns (uint256) {
        return 0;
    }

    function delegatedIn(address) external pure override returns (uint256) {
        return 0;
    }

    function getDelegation(uint256) external pure override returns (Delegation memory) {
        return Delegation(address(0), address(0), 0, 0);
    }

    function getDelegationsFrom(address) external pure override returns (uint256[] memory) {
        return new uint256[](0);
    }

    function getDelegationsTo(address) external pure override returns (uint256[] memory) {
        return new uint256[](0);
    }
}
