// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.19;

import {UniversalRewardsDistributor} from "src/distributors/UniversalRewardDistributor.sol";
import {SafeTransferLib} from "solady/src/utils/SafeTransferLib.sol";

/// @title Merkl
/// @author Stake DAO
/// @notice Contract for managing reward incentives on gauges with cross-chain support
/// @dev Extends UniversalRewardsDistributor to add cross-chain incentive management functionality
///      Supports batch processing of multiple incentives in a single cross-chain message
contract Merkl is UniversalRewardsDistributor {

    /// @notice Structure for cross-chain incentive data transmission
    /// @dev Minimal structure sent across chains to reduce gas costs
    struct CrossChainIncentive {
        address gauge;    // The gauge contract address receiving rewards
        address reward;   // The ERC20 token address used as reward
        uint256 duration; // Duration of the incentive in seconds
        uint256 amount;   // Amount to incentivize
        address manager;  // Address which will receive unused funds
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
        uint256 amount;      // Amount to incentivize
        address manager;     // Address which will receive unused funds
    }

    /// @notice Mapping from incentive ID to incentive details
    /// @dev Auto-incrementing ID system starting from 0
    mapping(uint256 id => Incentive) public incentives;
    
    /// @notice Total number of incentives created
    /// @dev Used as auto-incrementing counter for incentive IDs
    uint256 public nbIncentives;

    /// @notice Emitted when a new incentive is added from cross-chain message
    /// @param id The unique identifier for this incentive
    /// @param gauge The gauge contract address
    /// @param reward The reward token address
    /// @param duration The duration of the incentive in seconds
    /// @param start The start timestamp of the incentive
    /// @param end The end timestamp of the incentive
    /// @param amount The amount to incentivize with
    event IncentiveAdded(
        uint256 indexed id,
        address indexed gauge,
        address indexed reward,
        address manager,
        uint256 duration,
        uint256 start,
        uint256 end,
        uint256 amount
    );

    /// @notice Emitted when multiple incentives are added in a batch
    /// @param chainId The chain ID from which the message originates
    /// @param sender The address of the message sender on the origin chain
    /// @param count Number of incentives processed in this batch
    event BatchIncentivesAdded(uint256 indexed chainId, address indexed sender, uint256 count);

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

    /// @notice Error thrown when the payload is empty or invalid
    error INVALID_PAYLOAD();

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

    /// @notice Receives cross-chain messages containing batch incentive data
    /// @dev Decodes the payload to extract an array of CrossChainIncentive and creates full Incentives with metadata
    /// @param chainId The chain ID from which the message originates
    /// @param sender The address of the message sender on the origin chain
    /// @param payload ABI-encoded array of CrossChainIncentive structs containing reward details
    /// @dev Each incentive starts immediately upon receipt (block.timestamp)
    /// @dev Stores cross-chain metadata (chainId, sender) for traceability
    /// @dev Emits an IncentiveAdded event for each incentive and a BatchIncentivesAdded event for the batch
    /// @dev SECURITY: Protected by onlyAuthorizedProvider modifier to ensure only trusted sources can create incentives
    /// @dev Optimized for gas efficiency by processing multiple incentives in a single transaction
    function receiveMessage(uint256 chainId, address sender, bytes calldata payload) public onlyAuthorizedProvider {
        // Decode the cross-chain message payload into an array of CrossChainIncentive structs
        CrossChainIncentive[] memory crossChainIncentives = abi.decode(payload, (CrossChainIncentive[]));
        
        // Validate that the array is not empty
        if (crossChainIncentives.length == 0) revert INVALID_PAYLOAD();

        // Process all incentives in the batch
        _addIncentiveBatch(crossChainIncentives, chainId, sender);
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

    /// @notice Adds a single incentive directly without using the bridge
    /// @dev Allows anyone to create incentives directly on mainnet by providing tokens
    ///      This bypasses the cross-chain bridge and authorized provider requirements
    /// @param gauge The gauge contract address to incentivize
    /// @param reward The ERC20 token address to use as reward
    /// @param duration Duration of the incentive in seconds
    /// @param amount Amount of reward tokens to incentivize with
    /// @param manager Address which will receive unused funds
    /// @dev The caller must have approved this contract to spend `amount` of `reward` tokens
    /// @dev Tokens are transferred from msg.sender to this contract
    /// @dev The incentive starts immediately (block.timestamp)
    /// @dev fromChainId is set to block.chainid and sender is set to msg.sender
    /// @return incentiveId The ID of the newly created incentive
    function addIncentive(
        address gauge,
        address reward,
        uint256 duration,
        uint256 amount,
        address manager
    ) external returns (uint256 incentiveId) {
        // Transfer reward tokens from caller to this contract
        SafeTransferLib.safeTransferFrom(reward, msg.sender, address(this), amount);

        // Create single-element array and call internal batch function
        CrossChainIncentive[] memory crossChainIncentives = new CrossChainIncentive[](1);
        crossChainIncentives[0] = CrossChainIncentive({
            gauge: gauge,
            reward: reward,
            duration: duration,
            amount: amount,
            manager: manager
        });

        _addIncentiveBatch(crossChainIncentives, block.chainid, msg.sender);
    }

    /// @notice Adds multiple incentives directly without using the bridge
    /// @dev Batch version of addIncentive for gas efficiency
    ///      Allows anyone to create multiple incentives in a single transaction
    /// @param gauges Array of gauge contract addresses to incentivize
    /// @param rewards Array of ERC20 token addresses to use as rewards
    /// @param durations Array of durations in seconds for each incentive
    /// @param amounts Array of reward token amounts for each incentive
    /// @param managers Array of address which will be used to send unused funds
    /// @dev All arrays must have the same length
    /// @dev The caller must have approved this contract to spend the total sum of all `amounts` for each unique token
    /// @dev All incentives start immediately (block.timestamp)
    /// @dev fromChainId is set to block.chainid and sender is set to msg.sender for all incentives
    function addIncentiveBatch(
        address[] calldata gauges,
        address[] calldata rewards,
        uint256[] calldata durations,
        uint256[] calldata amounts,
        address[] calldata managers
    ) external {
        // Validate array lengths
        uint256 count = gauges.length;
        if (count == 0) revert INVALID_PAYLOAD();
        if (rewards.length != count || durations.length != count || amounts.length != count || managers.length != count) {
            revert INVALID_PAYLOAD();
        }

        // Transfer all tokens and build incentive array
        CrossChainIncentive[] memory crossChainIncentives = new CrossChainIncentive[](count);
        for (uint256 i = 0; i < count; i++) {
            // Transfer reward tokens from caller to this contract
            SafeTransferLib.safeTransferFrom(rewards[i], msg.sender, address(this), amounts[i]);

            // Build incentive struct
            crossChainIncentives[i] = CrossChainIncentive({
                gauge: gauges[i],
                reward: rewards[i],
                duration: durations[i],
                amount: amounts[i],
                manager: managers[i]
            });
        }

        // Call internal batch function
        _addIncentiveBatch(crossChainIncentives, block.chainid, msg.sender);
    }

    /// @notice Internal function to process a batch of incentives
    /// @dev Factorized logic used by receiveMessage, addIncentive, and addIncentiveBatch
    /// @param crossChainIncentives Array of incentive data to process
    /// @param chainId Chain ID where the incentives originate from
    /// @param sender Address of the sender who created the incentives
    function _addIncentiveBatch(
        CrossChainIncentive[] memory crossChainIncentives,
        uint256 chainId,
        address sender
    ) internal {
        uint256 currentTimestamp = block.timestamp;
        uint256 length = crossChainIncentives.length;

        // Process each incentive in the batch
        for (uint256 i = 0; i < length; i++) {
            CrossChainIncentive memory crossChainIncentive = crossChainIncentives[i];

            // Create full incentive struct with current timestamp and metadata
            Incentive memory incentive = Incentive({
                gauge: crossChainIncentive.gauge,
                reward: crossChainIncentive.reward,
                duration: crossChainIncentive.duration,
                start: currentTimestamp,
                end: currentTimestamp + crossChainIncentive.duration,
                fromChainId: chainId,
                sender: sender,
                amount: crossChainIncentive.amount,
                manager: crossChainIncentive.manager
            });
            
            // Store the received incentive in mapping with auto-incremented ID
            incentives[nbIncentives] = incentive;

            // Emit event for external tracking and indexing of individual incentive
            emit IncentiveAdded(
                nbIncentives,
                incentive.gauge,
                incentive.reward,
                incentive.manager,
                incentive.duration,
                incentive.start,
                incentive.end,
                incentive.amount
            );

            nbIncentives++;
        }

        // Emit batch event for tracking the entire batch operation
        emit BatchIncentivesAdded(chainId, sender, length);
    }
}