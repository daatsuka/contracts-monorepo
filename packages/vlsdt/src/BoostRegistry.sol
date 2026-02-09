// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {IVlSDT} from "src/interfaces/IVlSDT.sol";

/// @title BoostRegistry
/// @notice Source of truth for vlSDT boost delegations using flat boost model.
/// @dev Flat boost: delegated amount stays constant until week-aligned expiry, then drops to zero.
///      Uses lazy checkpointing - balances are computed on read by walking through expired weeks.
/// @custom:contact contact@stakedao.org
contract BoostRegistry is IBoostRegistry {
    ////////////////////////////////////////////////////////////////
    /// --- CONSTANTS
    ///////////////////////////////////////////////////////////////

    /// @notice Seconds in a week.
    uint256 public constant WEEK = 7 days;

    /// @notice Maximum delegation duration in weeks.
    uint256 public constant MAX_DURATION_WEEKS = 52;

    /// @notice Boost source contract (vlSDT).
    IVlSDT public immutable vlSDT;

    ////////////////////////////////////////////////////////////////
    /// --- STORAGE
    ///////////////////////////////////////////////////////////////

    /// @notice Governance address.
    address public governance;

    /// @notice Future governance for 2-step transfer.
    address public futureGovernance;

    /// @notice Operator approvals: delegator => operator => approved.
    mapping(address => mapping(address => bool)) internal _operators;

    /// @notice Total delegated out per user (before expiry processing).
    mapping(address => uint256) public delegatedTotal;

    /// @notice Last checkpoint timestamp for delegated tracking.
    mapping(address => uint256) public delegatedLastUpdate;

    /// @notice Amount expiring at each week boundary for delegated (user => week => amount).
    mapping(address => mapping(uint256 => uint256)) public delegatedExpiring;

    /// @notice Total received per user (before expiry processing).
    mapping(address => uint256) public receivedTotal;

    /// @notice Last checkpoint timestamp for received tracking.
    mapping(address => uint256) public receivedLastUpdate;

    /// @notice Amount expiring at each week boundary for received (user => week => amount).
    mapping(address => mapping(uint256 => uint256)) public receivedExpiring;

    ////////////////////////////////////////////////////////////////
    /// --- MODIFIERS
    ///////////////////////////////////////////////////////////////

    modifier onlyGovernance() {
        if (msg.sender != governance) revert AUTH_GOVERNANCE_ONLY();
        _;
    }

    ////////////////////////////////////////////////////////////////
    /// --- CONSTRUCTOR
    ///////////////////////////////////////////////////////////////

    /// @notice Initialize the registry with governance and boost source.
    /// @param _governance Governance address.
    /// @param _vlSDT Boost source contract (vlSDT).
    constructor(address _governance, address _vlSDT) {
        if (_governance == address(0)) revert ZERO_ADDRESS();
        if (_vlSDT == address(0)) revert ZERO_ADDRESS();

        governance = _governance;
        vlSDT = IVlSDT(_vlSDT);
    }

    ////////////////////////////////////////////////////////////////
    /// --- GOVERNANCE
    ///////////////////////////////////////////////////////////////

    /// @notice Transfer governance (2-step process).
    /// @param _futureGovernance Address of the future governance.
    function transferGovernance(address _futureGovernance) external onlyGovernance {
        futureGovernance = _futureGovernance;
    }

    /// @notice Accept governance transfer.
    function acceptGovernance() external {
        if (msg.sender != futureGovernance) revert AUTH_GOVERNANCE_ONLY();
        governance = futureGovernance;
        futureGovernance = address(0);
    }

    ////////////////////////////////////////////////////////////////
    /// --- OPERATOR APPROVAL
    ///////////////////////////////////////////////////////////////

    /// @notice Set operator approval for msg.sender.
    /// @param operator Address to approve/revoke.
    /// @param approved True to approve, false to revoke.
    function setOperator(address operator, bool approved) external override {
        if (operator == address(0)) revert ZERO_ADDRESS();
        _operators[msg.sender][operator] = approved;
        emit OperatorSet(msg.sender, operator, approved);
    }

    /// @notice Check if an address is an approved operator for a delegator.
    /// @param delegator The delegator address.
    /// @param operator The operator address.
    /// @return True if operator is approved.
    function isOperator(address delegator, address operator) external view override returns (bool) {
        return _operators[delegator][operator];
    }

    ////////////////////////////////////////////////////////////////
    /// --- CHECKPOINT LOGIC
    ///////////////////////////////////////////////////////////////

    /// @notice Read checkpoint without writing to storage.
    /// @dev Walks through weeks since last update, subtracting expired amounts.
    /// @param user The user address.
    /// @param isDelegated True for delegated, false for received.
    /// @return balance The current balance after processing expirations.
    /// @return newTs The new timestamp (block.timestamp).
    function _checkpointRead(address user, bool isDelegated)
        internal
        view
        returns (uint256 balance, uint256 newTs)
    {
        balance = isDelegated ? delegatedTotal[user] : receivedTotal[user];
        if (balance == 0) return (0, block.timestamp);

        uint256 lastTs = isDelegated ? delegatedLastUpdate[user] : receivedLastUpdate[user];

        // Walk weeks, subtract expired amounts
        uint256 week = (lastTs / WEEK) * WEEK;
        for (uint256 i = 0; i < 255; i++) {
            week += WEEK;
            if (week > block.timestamp) break;

            uint256 expiring =
                isDelegated ? delegatedExpiring[user][week] : receivedExpiring[user][week];
            balance = balance > expiring ? balance - expiring : 0;
        }
        newTs = block.timestamp;
    }

    /// @notice Write checkpoint to storage and return updated balance.
    /// @param user The user address.
    /// @param isDelegated True for delegated, false for received.
    /// @return balance The updated balance (also written to storage).
    function _checkpointWrite(address user, bool isDelegated) internal returns (uint256 balance) {
        uint256 newTs;
        (balance, newTs) = _checkpointRead(user, isDelegated);

        if (isDelegated) {
            delegatedTotal[user] = balance;
            delegatedLastUpdate[user] = newTs;
        } else {
            receivedTotal[user] = balance;
            receivedLastUpdate[user] = newTs;
        }
    }

    /// @notice Checkpoint a user's delegated and received balances.
    /// @dev Updates storage with current balances after processing expirations.
    /// @param user The user address to checkpoint.
    function checkpointUser(address user) external override {
        _checkpointWrite(user, true);
        _checkpointWrite(user, false);
    }

    ////////////////////////////////////////////////////////////////
    /// --- DELEGATION CREATION
    ///////////////////////////////////////////////////////////////

    /// @notice Create a boost delegation from delegator to recipient.
    /// @dev Flat boost model: exact amount delegated, expires at week-aligned endtime.
    /// @param delegator Address delegating boost (must be msg.sender or approved operator).
    /// @param amount Amount of boost to delegate.
    /// @param endtime Expiry timestamp (will be rounded down to week boundary).
    /// @param recipient Address receiving the delegated boost.
    function boost(address delegator, uint256 amount, uint256 endtime, address recipient)
        external
        override
    {
        // Auth check: must be delegator or approved operator
        if (msg.sender != delegator && !_operators[delegator][msg.sender]) {
            revert NOT_OPERATOR();
        }

        if (recipient == address(0)) revert ZERO_ADDRESS();
        if (amount == 0) revert ZERO_AMOUNT();

        // Round endtime down to week boundary
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;

        // Validate timing
        if (alignedEndtime <= block.timestamp) revert INVALID_EXPIRY();

        if (alignedEndtime > block.timestamp + MAX_DURATION_WEEKS * WEEK) revert INVALID_EXPIRY();

        // Checkpoint delegator and check available balance
        uint256 currentDelegated = _checkpointWrite(delegator, true);
        uint256 votingPwr = vlSDT.balanceOf(delegator);
        if (currentDelegated > votingPwr) currentDelegated = votingPwr;

        uint256 available = votingPwr - currentDelegated;
        if (amount > available) revert INSUFFICIENT_BALANCE();

        // Update delegator tracking (exact amount, no precision loss)
        delegatedTotal[delegator] = currentDelegated + amount;
        delegatedExpiring[delegator][alignedEndtime] += amount;

        // Update recipient tracking
        uint256 currentReceived = _checkpointWrite(recipient, false);
        receivedTotal[recipient] = currentReceived + amount;
        receivedExpiring[recipient][alignedEndtime] += amount;

        emit Boost(delegator, recipient, amount, alignedEndtime);
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Get delegable balance (boost minus active delegations).
    /// @param account The account to check.
    /// @return Available boost that can be delegated.
    function delegableBalance(address account) external view override returns (uint256) {
        uint256 votingPwr = vlSDT.balanceOf(account);
        (uint256 currentDelegated,) = _checkpointRead(account, true);
        if (currentDelegated >= votingPwr) return 0;
        return votingPwr - currentDelegated;
    }

    /// @notice Get operator approval and delegable balance in one call.
    /// @param delegator The delegator address.
    /// @param operator The operator address.
    /// @return approved True if operator is approved for delegator.
    /// @return available Delegable balance for delegator.
    function operatorAndDelegableBalance(address delegator, address operator)
        external
        view
        override
        returns (bool approved, uint256 available)
    {
        approved = _operators[delegator][operator];

        uint256 votingPwr = vlSDT.balanceOf(delegator);
        (uint256 currentDelegated,) = _checkpointRead(delegator, true);
        if (currentDelegated >= votingPwr) return (approved, 0);
        available = votingPwr - currentDelegated;
    }

    /// @notice Get total active delegated out amount for a user.
    /// @param user The user address.
    /// @return Active delegated amount (after processing expirations).
    function delegatedOut(address user) external view override returns (uint256) {
        (uint256 balance,) = _checkpointRead(user, true);
        return balance;
    }

    /// @notice Get total active delegated in amount for a user.
    /// @param user The user address.
    /// @return Active received amount (after processing expirations).
    function delegatedIn(address user) external view override returns (uint256) {
        (uint256 balance,) = _checkpointRead(user, false);
        return balance;
    }

    /// @notice Get adjusted balance (boost - delegated out + delegated in).
    /// @dev Useful for calculating effective boost after delegations.
    /// @param user The user address.
    /// @return Adjusted boost balance.
    function adjustedBalance(address user) external view returns (uint256) {
        uint256 votingPwr = vlSDT.balanceOf(user);
        (uint256 delegatedAmt,) = _checkpointRead(user, true);
        (uint256 receivedAmt,) = _checkpointRead(user, false);

        uint256 base = delegatedAmt >= votingPwr ? 0 : votingPwr - delegatedAmt;
        return base + receivedAmt;
    }
}
