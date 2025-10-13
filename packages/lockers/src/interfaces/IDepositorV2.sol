// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.7;

interface IDepositorV2 {
    function deposit(uint256 amount, address user) external;
}
