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

    /// @notice Mapping of addresses authorized to call receiveMessage function
    /// @dev This acts as a whitelist for cross-chain message providers/relayers
    /// @dev Only addresses with value 'true' can submit cross-chain incentive messages
    /// @dev This prevents unauthorized parties from creating fake incentives or spamming the contract
    /// @dev Typically includes addresses of:
    ///      - Cross-chain bridge contracts (e.g., LayerZero endpoints)
    ///      - Trusted relayer services
    ///      - Official message passing protocols
    /// @dev Access control: Only contract owner can modify this mapping
    mapping(address => bool) public authorizedProviders;

    /// @notice Error thrown when an unauthorized address attempts to call receiveMessage
    /// @dev This error is thrown in the onlyAuthorizedProvider modifier
    /// @dev Helps identify and prevent unauthorized access attempts to the cross-chain messaging system
    error NOT_AUTHORIZED_PROVIDER();

    /// @notice Modifier that restricts access to authorized message providers only
    /// @dev Checks if msg.sender is in the authorizedProviders whitelist
    /// @dev Reverts with NOT_AUTHORIZED_PROVIDER error if caller is not authorized
    /// @dev Used to secure the receiveMessage function from unauthorized calls
    /// @dev This is critical for security as it prevents:
    ///      - Fake incentive creation by malicious actors
    ///      - Spam attacks on the contract
    ///      - Manipulation of reward distribution system
    modifier onlyAuthorizedProvider() {
        if (!authorizedProviders[msg.sender]) revert NOT_AUTHORIZED_PROVIDER();
        _;
    }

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
    /// @dev SECURITY: Protected by onlyAuthorizedProvider modifier to ensure only trusted sources can create incentives
    function receiveMessage(uint256 chainId, address sender, bytes calldata payload) public onlyAuthorizedProvider {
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

    /// @notice Adds an address to the authorized providers whitelist
    /// @dev Only the contract owner can call this function (onlyOwner modifier from parent contract)
    /// @param dataProvider The address to authorize for cross-chain message submission
    /// @dev This function is used to:
    ///      - Add new trusted cross-chain bridge contracts
    ///      - Authorize official relayer services
    ///      - Enable new message passing protocols
    /// @dev Important: Adding an unauthorized or malicious address could compromise the entire incentive system
    /// @dev Recommendation: Thoroughly verify the dataProvider address before authorization
    /// @dev The authorized provider will be able to call receiveMessage and create new incentives
    function setAuthorizedProvider(address dataProvider) external onlyOwner {
        authorizedProviders[dataProvider] = true;
    }

    /// @notice Removes an address from the authorized providers whitelist
    /// @dev Only the contract owner can call this function (onlyOwner modifier from parent contract)
    /// @param dataProvider The address to revoke authorization from
    /// @dev This function is used to:
    ///      - Remove compromised or untrusted providers
    ///      - Deactivate deprecated bridge contracts
    ///      - Revoke access from services that are no longer needed
    /// @dev After revocation, the dataProvider will no longer be able to call receiveMessage
    /// @dev This provides an emergency mechanism to quickly disable problematic providers
    /// @dev Setting to false is equivalent to removing the authorization
    function revokeAuthorizedProvider(address dataProvider) external onlyOwner {
        authorizedProviders[dataProvider] = false;
    }
}