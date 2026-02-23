// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IvlBoost} from "src/interfaces/IvlBoost.sol";

contract MockvlBoost is IvlBoost {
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

    /// @notice IvlBoost: Set operator approval for msg.sender
    function setOperator(address operator, bool approved) external override {
        operators[msg.sender][operator] = approved;
        emit OperatorSet(msg.sender, operator, approved);
    }

    function boost(address delegator, uint256 amount, uint256 endtime, address recipient) external override {
        boostCalls.push(
            BoostCall({
                caller: msg.sender, delegator: delegator, amount: amount, endtime: endtime, recipient: recipient
            })
        );
        delegableBalances[delegator] -= amount;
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

    function delegatedOut(address) external pure override returns (uint256) {
        return 0;
    }

    function delegatedIn(address) external pure override returns (uint256) {
        return 0;
    }

    function checkpointUser(address) external override {
        // No-op in mock
    }

    function MAX_DURATION_WEEKS() external pure override returns (uint256) {
        return 52;
    }

    // --- ERC20 stubs ---

    function name() external pure override returns (string memory) {
        return "Vote-Locked SDT Boost";
    }

    function symbol() external pure override returns (string memory) {
        return "vlBoost";
    }

    function decimals() external pure override returns (uint8) {
        return 18;
    }

    function totalSupply() external pure override returns (uint256) {
        return 0;
    }

    function balanceOf(address) external pure override returns (uint256) {
        return 0;
    }

    function adjusted_balance_of(address) external pure override returns (uint256) {
        return 0;
    }

    function allowance(address, address) external pure override returns (uint256) {
        return 0;
    }

    function transfer(address, uint256) external pure override returns (bool) {
        revert NON_TRANSFERABLE();
    }

    function transferFrom(address, address, uint256) external pure override returns (bool) {
        revert NON_TRANSFERABLE();
    }

    function approve(address, uint256) external pure override returns (bool) {
        revert NON_TRANSFERABLE();
    }
}
