// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.19;

import {UniversalRewardsDistributor} from "src/distributors/UniversalRewardDistributor.sol";

/// @title Merkl
/// @author Stake DAO
/// @notice Contract for managing reward incentives on gauges with cross-chain support
/// @dev Extends UniversalRewardsDistributor to add cross-chain incentive management functionality
contract Merkl is UniversalRewardsDistributor {

    /// @notice Structure for cross-chain incentive data transmission
    /// @dev Minimal structure sent across chains to reduce gas costs
    struct CrossChainIncentive {
        address gauge;    // The gauge contract address receiving rewards
        address reward;   // The ERC20 token address used as reward
        uint256 duration; // Duration of the incentive in seconds
        uint256 amount; // Amount to incentivize
    }

    /// @notice Complete incentive structure stored locally
    /// @dev Contains all necessary information for a reward distribution period including cross-chain metadata
    struct Incentive {
        address gauge;       // The gauge contract address receiving rewards
        address reward;      // The ERC20 token address used as reward
        uint256 duration;    // Duration of the incentive in seconds
        uint256 start;       // Timestamp when the incentive starts (set on receipt)
        uint256 end;         // Timestamp when the incentive ends (start + duration)
        uint256 fromChainId; // Chain ID where the incentive was originally created
        address sender;      // Original sender address on the source chain
        uint256 amount; // Amount to incentivize
    }

    /// @notice Mapping from incentive ID to incentive details
    /// @dev Auto-incrementing ID system starting from 0
    mapping(uint256 id => Incentive) public incentives;
    
    /// @notice Total number of incentives created
    /// @dev Used as auto-incrementing counter for incentive IDs
    uint256 public nbIncentives;

    /// @notice Emitted when a new incentive is added from cross-chain message
    /// @param gauge The gauge contract address
    /// @param reward The reward token address
    /// @param duration The duration of the incentive in seconds
    /// @param start The start timestamp of the incentive
    /// @param end The end timestamp of the incentive
    /// @param amount The amount to incentivize with
    event IncentiveAdded(address gauge, address reward, uint256 duration, uint256 start, uint256 end, uint256 amount);

    /// @notice Constructor to initialize the Merkl contract
    /// @param initialOwner The initial owner of the contract
    /// @param initialTimelock The initial timelock period
    /// @param initialRoot The initial merkle root for reward distribution
    /// @param initialIpfsHash The initial IPFS hash for metadata
    constructor(address initialOwner, uint256 initialTimelock, bytes32 initialRoot, bytes32 initialIpfsHash)
        UniversalRewardsDistributor(initialOwner, initialTimelock, initialRoot, initialIpfsHash) {
    }

    /// @notice Receives cross-chain messages containing incentive data
    /// @dev Decodes the payload to extract CrossChainIncentive and creates full Incentive with metadata
    /// @param chainId The chain ID from which the message originates
    /// @param sender The address of the message sender on the origin chain
    /// @param payload ABI-encoded CrossChainIncentive struct containing reward details
    /// @dev The incentive starts immediately upon receipt (block.timestamp)
    /// @dev Stores cross-chain metadata (chainId, sender) for traceability
    /// @dev Emits an IncentiveAdded event upon successful processing
    function receiveMessage(uint256 chainId, address sender, bytes calldata payload) external{
        // Decode the cross-chain message payload into a CrossChainIncentive struct
        CrossChainIncentive memory crossChainIncentive = abi.decode(payload, (CrossChainIncentive));

        // Create full incentive struct with current timestamp and cross-chain metadata
        Incentive memory incentive = Incentive({
            gauge: crossChainIncentive.gauge,
            reward: crossChainIncentive.reward,
            duration: crossChainIncentive.duration,
            start: block.timestamp,
            end: block.timestamp + crossChainIncentive.duration,
            fromChainId: chainId,
            sender: sender,
            amount: crossChainIncentive.amount
        });
        
        // Store the received incentive in mapping with auto-incremented ID
        incentives[nbIncentives] = incentive;
        nbIncentives++;

        // Emit event for external tracking and indexing
        emit IncentiveAdded(incentive.gauge, incentive.reward, incentive.duration, incentive.start, incentive.end, incentive.amount);
    }
}