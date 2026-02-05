// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IBoostRegistry, Point} from "src/interfaces/IBoostRegistry.sol";
import {IVotingPower} from "src/interfaces/IVotingPower.sol";

/// @title BoostRegistry
/// @notice Source of truth for vlSDT boost delegations using linear decay model.
/// @dev Based on Curve veBoost V2 - uses slope/bias Points with lazy checkpointing.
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

    /// @notice Delegated boost tracking per user.
    mapping(address => Point) public delegated;

    /// @notice Slope changes for delegated amounts (user => week => slope_delta).
    mapping(address => mapping(uint256 => uint256)) public delegatedSlopeChanges;

    /// @notice Received boost tracking per user.
    mapping(address => Point) public received;

    /// @notice Slope changes for received amounts (user => week => slope_delta).
    mapping(address => mapping(uint256 => uint256)) public receivedSlopeChanges;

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
    /// @return point The current Point with updated values.
    function _checkpointRead(address user, bool isDelegated) internal view returns (Point memory point) {
        point = isDelegated ? delegated[user] : received[user];

        // If point is completely uninitialized (never had any delegation), return with current timestamp
        // We check all three fields because ts=0 could be a valid checkpoint time at epoch
        if (point.ts == 0 && point.bias == 0 && point.slope == 0) {
            point.ts = block.timestamp;
            return point;
        }

        if (point.ts == block.timestamp) {
            return point;
        }

        // Walk through weeks to catch up slope changes
        uint256 ts = (point.ts / WEEK) * WEEK;
        for (uint256 i = 0; i < 255; i++) {
            ts += WEEK;

            uint256 dslope = 0;
            if (block.timestamp < ts) {
                ts = block.timestamp;
            } else {
                dslope = isDelegated
                    ? delegatedSlopeChanges[user][ts]
                    : receivedSlopeChanges[user][ts];
            }

            // Decay bias by slope * time_delta
            uint256 elapsed = ts - point.ts;
            uint256 decay = point.slope * elapsed;
            point.bias = decay >= point.bias ? 0 : point.bias - decay;
            point.slope = dslope >= point.slope ? 0 : point.slope - dslope;
            point.ts = ts;

            if (ts == block.timestamp) {
                break;
            }
        }
    }

    /// @notice Write checkpoint to storage, returns updated Point.
    /// @param user The user address.
    /// @param isDelegated True for delegated, false for received.
    /// @return point The updated Point (also written to storage).
    function _checkpointWrite(address user, bool isDelegated) internal returns (Point memory point) {
        point = _checkpointRead(user, isDelegated);

        if (isDelegated) {
            delegated[user] = point;
        } else {
            received[user] = point;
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

    function boost(address delegator, uint256 amount, uint256 endtime, address recipient) external override {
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

        uint256 duration = alignedEndtime - block.timestamp;
        uint256 durationWeeks = duration / WEEK;
        if (durationWeeks > MAX_DURATION_WEEKS) revert INVALID_EXPIRY();

        // Checkpoint delegator's delegated amount
        Point memory point = _checkpointWrite(delegator, true);

        // Check available balance (voting power - currently delegated)
        uint256 votingPwr = votingPowerSource.votingPower(delegator);
        uint256 currentDelegated = point.bias;
        if (currentDelegated > votingPwr) {
            currentDelegated = votingPwr;
        }
        uint256 available = votingPwr - currentDelegated;
        if (amount > available) revert INSUFFICIENT_BALANCE();

        // Calculate slope and bias for this delegation
        // slope = amount / duration (amount that decays per second)
        // bias = slope * duration = amount (initial value)
        uint256 slope = amount / duration;
        uint256 bias = slope * duration;

        // Update delegator's delegated point
        point.bias += bias;
        point.slope += slope;
        delegated[delegator] = point;
        delegatedSlopeChanges[delegator][alignedEndtime] += slope;

        // Update recipient's received point
        point = _checkpointWrite(recipient, false);
        point.bias += bias;
        point.slope += slope;
        received[recipient] = point;
        receivedSlopeChanges[recipient][alignedEndtime] += slope;

        emit Boost(delegator, recipient, bias, slope, block.timestamp);
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ///////////////////////////////////////////////////////////////

    function delegableBalance(address account) external view override returns (uint256) {
        uint256 votingPwr = votingPowerSource.votingPower(account);
        uint256 currentDelegated = _delegatedBalance(account);
        if (currentDelegated >= votingPwr) return 0;
        return votingPwr - currentDelegated;
    }

    function delegatedOut(address user) external view override returns (uint256) {
        return _delegatedBalance(user);
    }

    function delegatedIn(address user) external view override returns (uint256) {
        return _receivedBalance(user);
    }

    /// @notice Get adjusted balance (voting power - delegated + received).
    function adjustedBalance(address user) external view returns (uint256) {
        uint256 votingPwr = votingPowerSource.votingPower(user);
        uint256 delegatedAmt = _delegatedBalance(user);
        uint256 receivedAmt = _receivedBalance(user);

        uint256 base = delegatedAmt >= votingPwr ? 0 : votingPwr - delegatedAmt;
        return base + receivedAmt;
    }

    function _delegatedBalance(address user) internal view returns (uint256) {
        Point memory point = _checkpointRead(user, true);
        return point.bias;
    }

    function _receivedBalance(address user) internal view returns (uint256) {
        Point memory point = _checkpointRead(user, false);
        return point.bias;
    }
}
