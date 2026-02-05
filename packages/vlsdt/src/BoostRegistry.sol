// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {IVotingPower} from "src/interfaces/IVotingPower.sol";

/// @title BoostRegistry
/// @notice Source of truth for vlSDT boost delegations using flat boost model.
/// @dev Flat boost: amount stays constant until week-aligned expiry, then drops to zero.
contract BoostRegistry is IBoostRegistry {
    ////////////////////////////////////////////////////////////////
    /// --- CONSTANTS
    ///////////////////////////////////////////////////////////////

    /// @notice Seconds in a week.
    uint256 public constant WEEK = 7 days;

    /// @notice Maximum delegation duration in weeks.
    uint256 public constant MAX_DURATION_WEEKS = 52;

    ////////////////////////////////////////////////////////////////
    /// --- STORAGE
    ///////////////////////////////////////////////////////////////

    /// @notice Governance address.
    address public governance;

    /// @notice Future governance for 2-step transfer.
    address public futureGovernance;

    /// @notice Voting power source.
    IVotingPower public votingPowerSource;

    /// @notice Operator approvals: delegator => operator => approved.
    mapping(address => mapping(address => bool)) internal _operators;

    /// @notice Total delegated out per user.
    mapping(address => uint256) public delegatedTotal;

    /// @notice Last update timestamp for delegated tracking.
    mapping(address => uint256) public delegatedLastUpdate;

    /// @notice Amount expiring per week for delegated (user => week => amount).
    mapping(address => mapping(uint256 => uint256)) public delegatedExpiring;

    /// @notice Total received per user.
    mapping(address => uint256) public receivedTotal;

    /// @notice Last update timestamp for received tracking.
    mapping(address => uint256) public receivedLastUpdate;

    /// @notice Amount expiring per week for received (user => week => amount).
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

    constructor(address _governance, address _votingPowerSource) {
        if (_governance == address(0)) revert ZERO_ADDRESS();
        if (_votingPowerSource == address(0)) revert ZERO_ADDRESS();

        governance = _governance;
        votingPowerSource = IVotingPower(_votingPowerSource);
    }

    ////////////////////////////////////////////////////////////////
    /// --- GOVERNANCE
    ///////////////////////////////////////////////////////////////

    function transferGovernance(address _futureGovernance) external onlyGovernance {
        futureGovernance = _futureGovernance;
    }

    function acceptGovernance() external {
        if (msg.sender != futureGovernance) revert AUTH_GOVERNANCE_ONLY();
        governance = futureGovernance;
        futureGovernance = address(0);
    }

    function setVotingPowerSource(address _votingPowerSource) external onlyGovernance {
        if (_votingPowerSource == address(0)) revert ZERO_ADDRESS();
        votingPowerSource = IVotingPower(_votingPowerSource);
    }

    ////////////////////////////////////////////////////////////////
    /// --- OPERATOR APPROVAL
    ///////////////////////////////////////////////////////////////

    function setOperator(address operator, bool approved) external override {
        if (operator == address(0)) revert ZERO_ADDRESS();
        _operators[msg.sender][operator] = approved;
        emit OperatorSet(msg.sender, operator, approved);
    }

    function isOperator(address delegator, address operator) external view override returns (bool) {
        return _operators[delegator][operator];
    }

    ////////////////////////////////////////////////////////////////
    /// --- CHECKPOINT LOGIC
    ///////////////////////////////////////////////////////////////

    /// @notice Read checkpoint without writing to storage.
    /// @param user The user address.
    /// @param isDelegated True for delegated, false for received.
    /// @return balance The current balance after expired amounts.
    /// @return newTs The new timestamp.
    function _checkpointRead(address user, bool isDelegated)
        internal
        view
        returns (uint256 balance, uint256 newTs)
    {
        balance = isDelegated ? delegatedTotal[user] : receivedTotal[user];
        uint256 lastTs = isDelegated ? delegatedLastUpdate[user] : receivedLastUpdate[user];

        // Walk weeks, subtract expired amounts (no slope math)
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

    /// @notice Write checkpoint to storage, returns updated balance.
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

    /// @notice Public checkpoint function.
    function checkpointUser(address user) external override {
        _checkpointWrite(user, true);
        _checkpointWrite(user, false);
    }

    ////////////////////////////////////////////////////////////////
    /// --- DELEGATION CREATION
    ///////////////////////////////////////////////////////////////

    function boost(address delegator, uint256 amount, uint256 endtime, address recipient)
        external
        override
    {
        // Auth check
        if (msg.sender != delegator && !_operators[delegator][msg.sender]) {
            revert NOT_OPERATOR();
        }

        if (recipient == address(0)) revert ZERO_ADDRESS();
        if (amount == 0) revert ZERO_AMOUNT();

        // Round endtime down to week boundary
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;

        // Validate timing
        if (alignedEndtime <= block.timestamp) revert INVALID_EXPIRY();

        uint256 durationWeeks = (alignedEndtime - block.timestamp) / WEEK;
        if (durationWeeks > MAX_DURATION_WEEKS) revert INVALID_EXPIRY();

        // Checkpoint and check balance
        uint256 currentDelegated = _checkpointWrite(delegator, true);
        uint256 votingPwr = votingPowerSource.votingPower(delegator);
        if (currentDelegated > votingPwr) currentDelegated = votingPwr;

        uint256 available = votingPwr - currentDelegated;
        if (amount > available) revert INSUFFICIENT_BALANCE();

        // Update delegator (exact amount, no precision loss)
        delegatedTotal[delegator] = currentDelegated + amount;
        delegatedExpiring[delegator][alignedEndtime] += amount;

        // Update recipient
        uint256 currentReceived = _checkpointWrite(recipient, false);
        receivedTotal[recipient] = currentReceived + amount;
        receivedExpiring[recipient][alignedEndtime] += amount;

        emit Boost(delegator, recipient, amount, alignedEndtime);
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ///////////////////////////////////////////////////////////////

    function delegableBalance(address account) external view override returns (uint256) {
        uint256 votingPwr = votingPowerSource.votingPower(account);
        (uint256 currentDelegated,) = _checkpointRead(account, true);
        if (currentDelegated >= votingPwr) return 0;
        return votingPwr - currentDelegated;
    }

    function delegatedOut(address user) external view override returns (uint256) {
        (uint256 balance,) = _checkpointRead(user, true);
        return balance;
    }

    function delegatedIn(address user) external view override returns (uint256) {
        (uint256 balance,) = _checkpointRead(user, false);
        return balance;
    }

    /// @notice Get adjusted balance (voting power - delegated + received).
    function adjustedBalance(address user) external view returns (uint256) {
        uint256 votingPwr = votingPowerSource.votingPower(user);
        (uint256 delegatedAmt,) = _checkpointRead(user, true);
        (uint256 receivedAmt,) = _checkpointRead(user, false);

        uint256 base = delegatedAmt >= votingPwr ? 0 : votingPwr - delegatedAmt;
        return base + receivedAmt;
    }
}
