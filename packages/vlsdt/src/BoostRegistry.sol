// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {IVotingPower} from "src/interfaces/IVotingPower.sol";

/// @title BoostRegistry
/// @notice Source of truth for vlSDT boost delegations. Aggregated accounting (no individual delegation storage).
/// @dev Uses Curve veBoost V2 pattern - stores totals + expiry buckets instead of individual delegations.
/// @custom:contact contact@stakedao.org
contract BoostRegistry is IBoostRegistry {
    ////////////////////////////////////////////////////////////////
    /// --- CONSTANTS
    ///////////////////////////////////////////////////////////////

    /// @notice Seconds in a week.
    uint256 public constant WEEK = 7 days;

    /// @notice Minimum delegation duration in weeks.
    uint256 public constant MIN_DURATION_WEEKS = 1;

    /// @notice Maximum delegation duration in weeks.
    uint256 public constant MAX_DURATION_WEEKS = 26;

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

    /// @notice Total delegated out per user (includes expired, use _activeDelegatedOut for accurate value).
    mapping(address => uint256) public totalDelegatedOut;

    /// @notice Amount expiring at each week boundary (delegator => week => amount).
    mapping(address => mapping(uint256 => uint256)) public expiringOut;

    /// @notice Total received per user (includes expired, use _activeReceivedIn for accurate value).
    mapping(address => uint256) public totalReceivedIn;

    /// @notice Amount expiring at each week boundary (recipient => week => amount).
    mapping(address => mapping(uint256 => uint256)) public expiringIn;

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

    /// @notice Transfer governance (2-step).
    function transferGovernance(address _futureGovernance) external onlyGovernance {
        futureGovernance = _futureGovernance;
    }

    /// @notice Accept governance transfer.
    function acceptGovernance() external {
        if (msg.sender != futureGovernance) revert AUTH_GOVERNANCE_ONLY();
        governance = futureGovernance;
        futureGovernance = address(0);
    }

    /// @notice Set voting power source.
    function setVotingPowerSource(address _votingPowerSource) external onlyGovernance {
        if (_votingPowerSource == address(0)) revert ZERO_ADDRESS();
        votingPowerSource = IVotingPower(_votingPowerSource);
    }

    ////////////////////////////////////////////////////////////////
    /// --- OPERATOR APPROVAL
    ///////////////////////////////////////////////////////////////

    /// @notice Set operator approval (setApprovalForAll-style).
    function setOperator(address operator, bool approved) external override {
        if (operator == address(0)) revert ZERO_ADDRESS();
        _operators[msg.sender][operator] = approved;
        emit OperatorSet(msg.sender, operator, approved);
    }

    /// @notice Check if operator is approved.
    function isOperator(address delegator, address operator) external view override returns (bool) {
        return _operators[delegator][operator];
    }

    ////////////////////////////////////////////////////////////////
    /// --- DELEGATION CREATION
    ///////////////////////////////////////////////////////////////

    /// @notice Create a boost delegation.
    /// @param delegator Address delegating the boost.
    /// @param amount Amount of boost to delegate.
    /// @param endtime End timestamp (will be rounded down to week boundary).
    /// @param recipient Address receiving the boost.
    function boost(address delegator, uint256 amount, uint256 endtime, address recipient) external override {
        // Caller must be delegator or approved operator
        if (msg.sender != delegator && !_operators[delegator][msg.sender]) {
            revert NOT_OPERATOR();
        }

        if (recipient == address(0)) revert ZERO_ADDRESS();
        if (amount == 0) revert ZERO_AMOUNT();

        // Round endtime down to week boundary
        uint256 alignedEndtime = (endtime / WEEK) * WEEK;

        // Validate duration
        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;
        if (alignedEndtime <= currentWeek) revert INVALID_EXPIRY();

        uint256 durationWeeks = (alignedEndtime - currentWeek) / WEEK;
        if (durationWeeks < MIN_DURATION_WEEKS || durationWeeks > MAX_DURATION_WEEKS) {
            revert INVALID_EXPIRY();
        }

        // Check delegable balance (voting power - active delegated out)
        uint256 available = _delegableBalance(delegator);
        if (amount > available) revert INSUFFICIENT_BALANCE();

        // Update aggregated totals - O(1) storage writes
        totalDelegatedOut[delegator] += amount;
        expiringOut[delegator][alignedEndtime] += amount;

        totalReceivedIn[recipient] += amount;
        expiringIn[recipient][alignedEndtime] += amount;

        emit Boost(delegator, recipient, amount, alignedEndtime);
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Get delegable balance (voting power - active delegated out).
    function delegableBalance(address account) external view override returns (uint256) {
        return _delegableBalance(account);
    }

    /// @notice Internal delegable balance calculation.
    function _delegableBalance(address account) internal view returns (uint256) {
        uint256 votingPwr = votingPowerSource.votingPower(account);
        uint256 active = _activeDelegatedOut(account);
        if (active >= votingPwr) return 0;
        return votingPwr - active;
    }

    /// @notice Get total active delegated out (excludes expired).
    function delegatedOut(address user) external view override returns (uint256) {
        return _activeDelegatedOut(user);
    }

    /// @notice Get total active received (excludes expired).
    function delegatedIn(address user) external view override returns (uint256) {
        return _activeReceivedIn(user);
    }

    /// @notice Calculate active delegated out by subtracting expired amounts.
    /// @dev O(MAX_DURATION_WEEKS) worst case, but typically much less.
    function _activeDelegatedOut(address user) internal view returns (uint256 active) {
        active = totalDelegatedOut[user];
        if (active == 0) return 0;

        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;

        // Subtract all expired amounts (walk back MAX_DURATION_WEEKS)
        // We check weeks that could have had delegations expire
        uint256 oldestPossible = currentWeek > (MAX_DURATION_WEEKS * WEEK)
            ? currentWeek - (MAX_DURATION_WEEKS * WEEK)
            : 0;

        for (uint256 w = oldestPossible; w <= currentWeek; w += WEEK) {
            uint256 expiring = expiringOut[user][w];
            if (expiring > 0 && active >= expiring) {
                active -= expiring;
            }
        }
    }

    /// @notice Calculate active received by subtracting expired amounts.
    function _activeReceivedIn(address user) internal view returns (uint256 active) {
        active = totalReceivedIn[user];
        if (active == 0) return 0;

        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;

        uint256 oldestPossible = currentWeek > (MAX_DURATION_WEEKS * WEEK)
            ? currentWeek - (MAX_DURATION_WEEKS * WEEK)
            : 0;

        for (uint256 w = oldestPossible; w <= currentWeek; w += WEEK) {
            uint256 expiring = expiringIn[user][w];
            if (expiring > 0 && active >= expiring) {
                active -= expiring;
            }
        }
    }

    /// @notice Get the adjusted balance (voting power + received - delegated out).
    /// @dev Useful for checking effective voting power after delegations.
    function adjustedBalance(address user) external view returns (uint256) {
        uint256 votingPwr = votingPowerSource.votingPower(user);
        uint256 delegatedOutAmt = _activeDelegatedOut(user);
        uint256 receivedAmt = _activeReceivedIn(user);

        // voting power - delegated out + received
        uint256 base = delegatedOutAmt >= votingPwr ? 0 : votingPwr - delegatedOutAmt;
        return base + receivedAmt;
    }
}
