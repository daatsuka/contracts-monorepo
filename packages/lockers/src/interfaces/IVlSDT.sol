// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

/**
 * @title IVlSDT Interface
 * @notice Interface for vlSDT - Vote Locked SDT
 * @dev Non-transferable ERC20 with flat voting power and 8-week unstake delay.
 *      Replaces veSDT's time-decaying model with constant voting power.
 */
interface IVlSDT {
    // =========================================================================
    //                                 STRUCTS
    // =========================================================================

    /// @notice Unstake request data (packed into single slot)
    /// @param amount The amount of SDT to withdraw
    /// @param deadline The timestamp when withdrawal becomes available
    struct UnstakeRequest {
        uint208 amount;
        uint48 deadline;
    }

    // =========================================================================
    //                                 EVENTS
    // =========================================================================

    /// @notice Emitted when SDT is staked for vlSDT
    /// @param caller The address that initiated the stake
    /// @param recipient The address receiving the voting power
    /// @param amount The amount staked
    event Staked(address indexed caller, address indexed recipient, uint256 amount);

    /// @notice Emitted when an unstake is requested
    /// @param id The unique unstake request ID
    /// @param owner The owner of the unstake request
    /// @param amount The amount being unstaked
    /// @param deadline The timestamp when withdrawal becomes available
    event UnstakeRequested(uint256 indexed id, address indexed owner, uint256 amount, uint256 deadline);

    /// @notice Emitted when an unstake request is cancelled
    /// @param id The unstake request ID
    /// @param owner The owner who cancelled
    /// @param amount The amount restored to voting power
    event UnstakeCancelled(uint256 indexed id, address indexed owner, uint256 amount);

    /// @notice Emitted when SDT is withdrawn after unstake delay
    /// @param id The unstake request ID
    /// @param owner The owner of the request
    /// @param recipient The address receiving the SDT
    /// @param amount The amount withdrawn
    event Withdrawn(uint256 indexed id, address indexed owner, address indexed recipient, uint256 amount);

    // =========================================================================
    //                                 ERRORS
    // =========================================================================

    /// @notice Thrown when attempting to transfer vlSDT (non-transferable)
    error NonTransferable();

    /// @notice Thrown when amount is zero
    error AmountMustBeGreaterThanZero();

    /// @notice Thrown when unstake amount exceeds usable (non-delegated) balance
    error AmountExceedsUsableBalance();

    /// @notice Thrown when recipient is zero address
    error RecipientCannotBeZeroAddress();

    /// @notice Thrown when caller is not authorized
    error Unauthorized();

    /// @notice Thrown when unstake request doesn't exist
    error UnstakeRequestNotFound();

    /// @notice Thrown when trying to withdraw before deadline
    error UnstakeRequestNotExpired();

    // =========================================================================
    //                               CONSTANTS
    // =========================================================================

    /// @notice The SDT token address
    // solhint-disable-next-line func-name-mixedcase
    function SDT() external view returns (address);

    /// @notice The veSDT contract address (for migration)
    // solhint-disable-next-line func-name-mixedcase
    function VE_SDT() external view returns (address);

    /// @notice The BoostRegistry contract address (for delegation tracking)
    // solhint-disable-next-line func-name-mixedcase
    function BOOST_REGISTRY() external view returns (address);

    // =========================================================================
    //                            STATE VARIABLES
    // =========================================================================

    /// @notice Global nonce for generating unique unstake IDs
    function nonce() external view returns (uint96);

    /// @notice The delay before unstaked SDT can be withdrawn
    function unstakeDelay() external view returns (uint160);

    /// @notice Set the unstake delay
    /// @param _unstakeDelay The new unstake delay
    function setUnstakeDelay(uint256 _unstakeDelay) external;

    /// @notice Get an unstake request by ID
    /// @param id The unstake request ID
    /// @return amount The amount to withdraw
    /// @return deadline The withdrawal deadline timestamp
    function unstakeRequests(uint256 id) external view returns (uint208 amount, uint48 deadline);

    // =========================================================================
    //                          ERC20 VIEW FUNCTIONS
    // =========================================================================

    /// @notice Token name
    function name() external view returns (string memory);

    /// @notice Token symbol
    function symbol() external view returns (string memory);

    /// @notice Token decimals
    function decimals() external view returns (uint8);

    /// @notice Total supply of vlSDT (equals total voting power)
    function totalSupply() external view returns (uint256);

    /// @notice Get balance of an address
    /// @param account The address to query
    /// @return The vlSDT balance
    function balanceOf(address account) external view returns (uint256);

    // =========================================================================
    //                      ERC20 DISABLED FUNCTIONS
    // =========================================================================

    /// @notice DISABLED - Always reverts with NonTransferable()
    function transfer(address to, uint256 amount) external returns (bool);

    /// @notice DISABLED - Always reverts with NonTransferable()
    function transferFrom(address from, address to, uint256 amount) external returns (bool);

    /// @notice DISABLED - Always reverts with NonTransferable()
    function approve(address spender, uint256 amount) external returns (bool);

    /// @notice DISABLED - Always returns 0
    function allowance(address owner, address spender) external view returns (uint256);

    // =========================================================================
    //                              STAKING
    // =========================================================================

    /// @notice Stake SDT to receive vlSDT voting power
    /// @dev Caller must have approved this contract to spend SDT.
    /// @param amount Amount of SDT to stake
    /// @param recipient Address to receive the voting power
    function stake(uint256 amount, address recipient) external;

    /// @notice Request to unstake vlSDT
    /// @dev Burns vlSDT immediately. SDT becomes withdrawable after unstakeDelay.
    /// @param amount Amount to unstake
    /// @return id The unstake request ID for later withdrawal
    function unstake(uint256 amount) external returns (uint256 id);

    /// @notice Cancel a pending unstake request
    /// @dev Restores voting power by minting vlSDT back to owner.
    /// @param id The unstake request ID
    function cancelUnstake(uint256 id) external;

    // =========================================================================
    //                             WITHDRAWAL
    // =========================================================================

    /// @notice Withdraw SDT after unstake delay has passed
    /// @dev Only the owner (encoded in ID) can withdraw.
    /// @param id The unstake request ID
    /// @param recipient Address to receive the SDT
    function withdraw(uint256 id, address recipient) external;

    // =========================================================================
    //                              MIGRATION
    // =========================================================================

    /// @notice Credit migrated tokens from veSDT
    /// @dev Only callable by veSDT contract during migration.
    /// @param user The user migrating
    /// @param amount The amount of SDT being migrated
    function migrateFrom(address user, uint256 amount) external;

    // =========================================================================
    //                             CHECKPOINTS
    // =========================================================================

    /// @notice Get user's balance at a specific past timestamp
    /// @dev Used by FeeDistributor to compute reward shares.
    /// @param user The address to query
    /// @param timestamp The past timestamp to query
    /// @return balance The user's balance at that timestamp
    function balanceOfAt(address user, uint256 timestamp) external view returns (uint256 balance);

    /// @notice Get total supply at a specific past timestamp
    /// @dev Used by FeeDistributor to compute reward shares.
    /// @param timestamp The past timestamp to query
    /// @return supply The total supply at that timestamp
    function totalSupplyAt(uint256 timestamp) external view returns (uint256 supply);

    /// @notice Get the number of checkpoints for a user
    /// @param user The address to query
    /// @return nbrOfCheckpoints The number of checkpoints
    function numCheckpoints(address user) external view returns (uint256 nbrOfCheckpoints);

    /// @notice Get a specific checkpoint for a user
    /// @param user The address to query
    /// @param index The checkpoint index
    /// @return timestamp The checkpoint timestamp
    /// @return balance The balance at that checkpoint
    function checkpoints(address user, uint256 index) external view returns (uint48 timestamp, uint208 balance);

    // =========================================================================
    //                         OWNABLE2STEP FUNCTIONS
    // =========================================================================

    /// @notice Get the current owner
    function owner() external view returns (address);

    /// @notice Get the pending owner (for 2-step transfer)
    function pendingOwner() external view returns (address);

    /// @notice Start ownership transfer to a new address
    /// @param newOwner The address to transfer ownership to
    function transferOwnership(address newOwner) external;

    /// @notice Accept pending ownership transfer
    function acceptOwnership() external;

    /// @notice Renounce ownership (owner only)
    function renounceOwnership() external;
}
