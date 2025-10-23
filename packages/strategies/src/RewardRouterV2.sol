// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IERC20, SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

import {IProtocolController} from "src/interfaces/IProtocolController.sol";
import {IRewardReceiver} from "src/interfaces/IRewardReceiver.sol";

/// @title RewardRouterV2
/// @notice Minimal router that never keeps balances: helpers pull from receivers and immediately forward.
///         Callers batch operations via `execute`, which delegatecalls the helpers below.
contract RewardRouterV2 {
    using SafeERC20 for IERC20;

    //////////////////////////////////////////////////////
    // --- ERRORS & EVENTS
    //////////////////////////////////////////////////////

    error Unauthorized();
    error InvalidMerkleDistributor();
    error InvalidCallData();
    error NoRewards();

    event RewardsPulledToMerkle(address indexed gauge, address indexed token, uint128 amount);
    event RewardsPulledToVault(address indexed gauge, address indexed token, uint128 amount);
    event RewardsDistributed(address indexed gauge);
    event MerkleDistributorUpdated(address indexed oldDistributor, address indexed newDistributor);

    //////////////////////////////////////////////////////
    // --- IMMUTABLES / STORAGE
    //////////////////////////////////////////////////////

    IProtocolController public immutable PROTOCOL_CONTROLLER;
    address public merkleDistributor;

    //////////////////////////////////////////////////////
    // --- MODIFIERS
    //////////////////////////////////////////////////////

    modifier onlyAllowed() {
        require(!PROTOCOL_CONTROLLER.allowed(address(this), msg.sender, msg.sig), Unauthorized());
        _;
    }

    modifier onlySelf() {
        require(msg.sender == address(this), Unauthorized());
        _;
    }

    //////////////////////////////////////////////////////
    // --- CONSTRUCTOR
    //////////////////////////////////////////////////////

    constructor(address _protocolController, address _merkleDistributor) {
        PROTOCOL_CONTROLLER = IProtocolController(_protocolController);
        merkleDistributor = _merkleDistributor;
    }

    //////////////////////////////////////////////////////
    // --- ROUTING ENTRY POINT
    //////////////////////////////////////////////////////

    /// @notice Execute a batch of routing operations.
    /// @dev Each payload should encode one of the helper selectors below (e.g. `pullToMerkle`, `pullAndDistribute`, `distributeAll`).
    function execute(bytes[] calldata calls) external onlyAllowed {
        for (uint256 i; i < calls.length; ++i) {
            (bool ok, ) = address(this).delegatecall(calls[i]);
            require(ok, InvalidCallData());
        }
    }

    //////////////////////////////////////////////////////
    // --- ROUTING HELPERS (DELEGATECALL TARGETS)
    //////////////////////////////////////////////////////

    /// @notice Pulls rewards from the gauge's receiver and forwards them to the Merkle distributor.
    function pullToMerkle(address gauge, address token) external onlySelf {
        address distributor = merkleDistributor;
        require(distributor != address(0), InvalidMerkleDistributor());

        IRewardReceiver receiver = IRewardReceiver(PROTOCOL_CONTROLLER.rewardReceiver(gauge));
        uint128 amount = receiver.pullRewards(token);
        require(amount != 0, NoRewards());

        IERC20(token).safeTransfer(distributor, amount);
        emit RewardsPulledToMerkle(gauge, token, amount);
    }

    /// @notice Pulls rewards from the receiver and routes them back for vault streaming.
    function pullAndDistribute(address gauge, address token) external onlySelf {
        IRewardReceiver receiver = IRewardReceiver(PROTOCOL_CONTROLLER.rewardReceiver(gauge));
        uint128 amount = receiver.pullRewards(token);
        require(amount != 0, NoRewards());

        IERC20(token).safeTransfer(address(receiver), amount);
        receiver.distributeRewardToken(IERC20(token));

        emit RewardsPulledToVault(gauge, token, amount);
    }

    /// @notice Triggers the receiver to distribute all tracked tokens (no pull step).
    function distributeAll(address gauge) external onlySelf {
        IRewardReceiver receiver = IRewardReceiver(PROTOCOL_CONTROLLER.rewardReceiver(gauge));
        receiver.distributeRewards();

        emit RewardsDistributed(gauge);
    }

    //////////////////////////////////////////////////////
    // --- ADMIN
    //////////////////////////////////////////////////////

    function setMerkleDistributor(address newDistributor) external onlyAllowed {
        address oldDistributor = merkleDistributor;
        merkleDistributor = newDistributor;

        emit MerkleDistributorUpdated(oldDistributor, newDistributor);
    }
}
