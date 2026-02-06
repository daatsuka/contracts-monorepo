// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {Ownable2Step, Ownable} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ERC20, IERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {Checkpoints} from "@openzeppelin/contracts/utils/structs/Checkpoints.sol";
import {IBoostRegistry} from "../interfaces/IBoostRegistry.sol";

/// @title vlSDT
/// @notice Vote Locked SDT - replaces veSDT with flat voting power and 8-week unstake delay
/// @dev Non-transferable ERC20. Mints on stake, burns on unstake.
///      totalSupply() always equals total voting power.
///      Stores checkpoints for FeeDistributor to query historical balances.
///      Uses OpenZeppelin Checkpoints.Trace208 for audited checkpoint management.
contract vlSDT is ERC20, Ownable2Step {
    using Checkpoints for Checkpoints.Trace208;
    using SafeCast for uint256;

    ///////////////////////////////////////////////////////////////
    /// --- CONSTANTS
    ///////////////////////////////////////////////////////////////

    address public constant SDT = DAO.SDT;
    address public constant VE_SDT = DAO.VESDT;
    address public immutable BOOST_REGISTRY;

    /// @dev Packed into single slot.
    struct UnstakeRequest {
        uint208 amount;
        uint48 deadline;
    }

    ///////////////////////////////////////////////////////////////
    /// --- STORAGE
    ///////////////////////////////////////////////////////////////

    /// @notice Global nonce for generating unique unstake IDs
    /// @dev Init at 1 to avoid costly zero to non-zero storage write for the first unstaker.
    uint96 public nonce = 1;

    /// @notice The delay before unstaked SDT can be withdrawn
    uint160 public unstakeDelay;

    /// @notice Unstake requests by ID. ID = (nonce << 160) | owner
    mapping(uint256 id => UnstakeRequest) public unstakeRequests;

    /// @notice User balance checkpoints for historical queries
    /// @dev Trace208:{uint48 key, uint208 value}. The key is the timestamp and the value is the user's balance
    mapping(address user => Checkpoints.Trace208) internal _userCheckpoints;

    /// @notice Total supply checkpoints for historical queries
    /// @dev Trace208:{uint48 key, uint208 value}. The key is the timestamp and the value is the total supply
    Checkpoints.Trace208 internal _totalSupplyCheckpoints;

    ///////////////////////////////////////////////////////////////
    /// --- EVENTS / ERRORS / CONSTRUCTOR
    ///////////////////////////////////////////////////////////////

    event Staked(address indexed caller, address indexed recipient, uint256 amount);
    event UnstakeRequested(uint256 indexed id, address indexed owner, uint256 amount, uint256 deadline);
    event UnstakeCancelled(uint256 indexed id, address indexed owner, uint256 amount);
    event Withdrawn(uint256 indexed id, address indexed owner, address indexed recipient, uint256 amount);
    event UnstakeDelaySet(uint256 oldUnstakeDelay, uint256 newUnstakeDelay);

    error NonTransferable();
    error AmountMustBeGreaterThanZero();
    error AmountExceedsUsableBalance();
    error RecipientCannotBeZeroAddress();
    error BoostRegistryCannotBeZeroAddress();
    error Unauthorized();
    error UnstakeRequestNotFound();
    error UnstakeRequestNotExpired();

    /// @param _owner The owner of the contract
    /// @param _boostRegistry The address of the BoostRegistry contract
    constructor(address _owner, address _boostRegistry) ERC20("Vote Locked SDT", "vlSDT") Ownable(_owner) {
        require(_boostRegistry != address(0), BoostRegistryCannotBeZeroAddress());
        BOOST_REGISTRY = _boostRegistry;
        _setUnstakeDelay(8 weeks);
    }

    ///////////////////////////////////////////////////////////////
    /// --- ERC20 OVERRIDES
    ///////////////////////////////////////////////////////////////

    /// @dev Disabled.
    function transfer(address, uint256) public pure override returns (bool) {
        revert NonTransferable();
    }

    /// @dev Disabled.
    function transferFrom(address, address, uint256) public pure override returns (bool) {
        revert NonTransferable();
    }

    /// @dev Disabled.
    function approve(address, uint256) public pure override returns (bool) {
        revert NonTransferable();
    }

    /// @dev Disabled.
    function allowance(address, address) public pure override returns (uint256) {
        return 0;
    }

    ///////////////////////////////////////////////////////////////
    /// --- STAKING
    ///////////////////////////////////////////////////////////////

    /**
     * @notice Stake SDT to receive vlSDT voting power
     * @dev Caller must have approved this contract to spend SDT.
     *      Creates checkpoints for recipient and totalSupply.
     * @param amount Amount of SDT to stake
     * @param recipient Address to receive the voting power
     */
    function stake(uint256 amount, address recipient) external {
        require(amount > 0, AmountMustBeGreaterThanZero());
        require(recipient != address(0), RecipientCannotBeZeroAddress());

        IERC20(SDT).transferFrom(msg.sender, address(this), amount);
        _mint(recipient, amount);

        _checkpoint(recipient);
        emit Staked(msg.sender, recipient, amount);
    }

    /**
     * @notice Request to unstake vlSDT
     * @dev Burns vlSDT immediately. SDT becomes withdrawable after unstakeDelay.
     *      Cannot unstake more than available (balance - delegatedOut).
     *      Creates checkpoints for caller and totalSupply.
     * @param amount Amount to unstake
     * @return id The unstake request ID for later withdrawal
     */
    function unstake(uint256 amount) external returns (uint256 id) {
        require(amount > 0, AmountMustBeGreaterThanZero());
        uint256 balance = balanceOf(msg.sender);
        uint256 delegatedOut = IBoostRegistry(BOOST_REGISTRY).delegatedOut(msg.sender);
        require(amount + delegatedOut <= balance, AmountExceedsUsableBalance());

        // Generate unique ID: (nonce++ << 160) | msg.sender
        // The nonce used is the current one
        id = (uint256(nonce++) << 160) | uint256(uint160(msg.sender));

        uint48 deadline = uint48(block.timestamp + uint256(unstakeDelay));
        unstakeRequests[id] = UnstakeRequest({amount: amount.toUint208(), deadline: deadline});

        _burn(msg.sender, amount);
        _checkpoint(msg.sender, balance - amount);

        emit UnstakeRequested(id, msg.sender, amount, uint256(deadline));
    }

    /**
     * @notice Cancel a pending unstake request
     * @dev Restores voting power by minting vlSDT back to owner.
     *      Only the owner (encoded in ID) can cancel.
     *      Creates checkpoints for owner and totalSupply.
     * @param id The unstake request ID
     */
    function cancelUnstake(uint256 id) external {
        // Extract owner from ID = (nonce << 160) | owner
        address owner = address(uint160(id));
        require(msg.sender == owner, Unauthorized());

        UnstakeRequest memory request = unstakeRequests[id];
        uint208 amount = request.amount;
        require(amount > 0, UnstakeRequestNotFound());

        delete unstakeRequests[id];

        // Mint vlSDT back to owner
        _mint(owner, amount);
        _checkpoint(owner);

        emit UnstakeCancelled(id, owner, uint256(amount));
    }

    function _setUnstakeDelay(uint256 _unstakeDelay) internal {
        emit UnstakeDelaySet(uint256(unstakeDelay), _unstakeDelay);
        unstakeDelay = _unstakeDelay.toUint160();
    }

    /**
     * @notice Withdraw SDT after unstake delay has passed
     * @dev Only the owner (encoded in ID) can withdraw.
     *      Deletes the unstake request and transfers SDT.
     *      No checkpoint needed - balance already reduced on unstake.
     * @param id The unstake request ID
     * @param recipient Address to receive the SDT
     */
    function withdraw(uint256 id, address recipient) external {
        require(recipient != address(0), RecipientCannotBeZeroAddress());

        // Extract owner from ID = (nonce << 160) | owner
        address owner = address(uint160(id));
        require(msg.sender == owner, Unauthorized());

        UnstakeRequest memory request = unstakeRequests[id];
        uint208 amount = request.amount;
        require(amount > 0, UnstakeRequestNotFound());
        require(block.timestamp >= request.deadline, UnstakeRequestNotExpired());

        delete unstakeRequests[id];
        IERC20(SDT).transfer(recipient, amount);

        emit Withdrawn(id, owner, recipient, uint256(amount));
    }

    ///////////////////////////////////////////////////////////////
    /// --- MIGRATION
    ///////////////////////////////////////////////////////////////

    /**
     * @notice Credit migrated tokens from veSDT
     * @dev Only callable by veSDT contract during migration.
     *      veSDT transfers SDT to this contract before calling.
     *      Creates checkpoints for user and totalSupply.
     * @param user The user migrating
     * @param amount The amount of SDT being migrated
     */
    function migrateFrom(address user, uint256 amount) external {
        require(amount > 0, AmountMustBeGreaterThanZero());
        require(msg.sender == VE_SDT, Unauthorized());

        _mint(user, amount);
        _checkpoint(user);

        emit Staked(VE_SDT, user, amount);
    }

    ///////////////////////////////////////////////////////////////
    /// --- CHECKPOINTS
    ///////////////////////////////////////////////////////////////

    /**
     * @notice Get user's balance at a specific past timestamp
     * @dev Used by FeeDistributor to compute reward shares at week boundaries.
     * @param user The address to query
     * @param timestamp The past timestamp to query
     * @return balance The user's balance at that timestamp
     */
    function balanceOfAt(address user, uint256 timestamp) external view returns (uint256 balance) {
        balance = _userCheckpoints[user].upperLookup(timestamp.toUint48());
    }

    /**
     * @notice Get total supply at a specific past timestamp
     * @dev Uses OZ Checkpoints.upperLookup for audited binary search.
     *      Used by FeeDistributor to compute reward shares at week boundaries.
     * @param timestamp The past timestamp to query
     * @return supply The total supply at that timestamp
     */
    function totalSupplyAt(uint256 timestamp) external view returns (uint256 supply) {
        supply = _totalSupplyCheckpoints.upperLookup(timestamp.toUint48());
    }

    /**
     * @notice Get the number of checkpoints for a user
     * @param user The address to query
     * @return nbrOfCheckpoints The number of checkpoints for the user
     */
    function numCheckpoints(address user) external view returns (uint256 nbrOfCheckpoints) {
        nbrOfCheckpoints = _userCheckpoints[user].length();
    }

    /**
     * @notice Get a specific checkpoint for a user
     * @param user The address to query
     * @param index The checkpoint index
     * @return timestamp The checkpoint timestamp
     * @return balance The balance at that checkpoint
     */
    function checkpoints(address user, uint256 index) external view returns (uint48 timestamp, uint208 balance) {
        Checkpoints.Checkpoint208 memory cp = _userCheckpoints[user].at(index.toUint32());
        timestamp = cp._key;
        balance = cp._value;
    }

    /**
     * @notice Record a checkpoint for a user's balance and total supply
     * @dev Called after every balance change. Uses OZ push which handles same-block updates.
     * @param user The user to checkpoint
     */
    function _checkpoint(address user) internal {
        _checkpoint(user, balanceOf(user));
    }

    /**
     * @notice Record a checkpoint for a user's balance and total supply
     * @dev Called after every balance change. Uses OZ push which:
     *      - Updates existing checkpoint if same timestamp (gas optimization)
     *      - Appends new checkpoint if different timestamp
     *      - Reverts if timestamp < last checkpoint (impossible with block.timestamp)
     *      - Handles same-block updates automatically (no duplicate checkpoints)
     * @param user The user to checkpoint
     * @param amount The user's new balance
     */
    function _checkpoint(address user, uint256 amount) internal {
        _userCheckpoints[user].push(uint48(block.timestamp), amount.toUint208());
        _totalSupplyCheckpoints.push(uint48(block.timestamp), totalSupply().toUint208());
    }

    ///////////////////////////////////////////////////////////////
    /// --- GOVERNANCE
    ///////////////////////////////////////////////////////////////

    /**
     * @notice Set the unstake delay
     * @dev Only callable by owner.
     * @param _unstakeDelay The new unstake delay
     */
    function setUnstakeDelay(uint256 _unstakeDelay) external onlyOwner {
        _setUnstakeDelay(_unstakeDelay);
    }
}
