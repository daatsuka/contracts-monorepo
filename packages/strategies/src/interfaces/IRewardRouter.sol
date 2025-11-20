// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

interface IRewardRouter {
    function pullToMerkle(address gauge, address token) external;
    function distribute(address gauge, address token) external;
    function distributeAll(address gauge) external;
}
