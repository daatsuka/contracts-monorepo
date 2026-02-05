// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Delegation, IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {IVotingPower} from "src/interfaces/IVotingPower.sol";

/// @title BoostRegistry
/// @notice Source of truth for vlSDT boost delegations. Accounting only (no payments).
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

    /// @notice Delegations by ID.
    mapping(uint256 => Delegation) internal _delegations;

    /// @notice Next delegation ID.
    uint256 public nextDelegationId;

    /// @notice Operator approvals: delegator => operator => approved.
    mapping(address => mapping(address => bool)) internal _operators;

    /// @notice Delegation IDs where user is delegator.
    mapping(address => uint256[]) internal _delegationsFrom;

    /// @notice Delegation IDs where user is delegatee.
    mapping(address => uint256[]) internal _delegationsTo;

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
        nextDelegationId = 1; // Start at 1 so 0 means "not found"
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
    function boost(
        address delegator,
        uint256 amount,
        uint256 endtime,
        address recipient
    ) external override {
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

        // Check delegable balance (voting power - delegated out)
        uint256 available = _delegableBalance(delegator);
        if (amount > available) revert INSUFFICIENT_BALANCE();

        // Create delegation
        uint256 id = nextDelegationId++;
        _delegations[id] = Delegation({
            delegator: delegator,
            delegatee: recipient,
            amount: amount,
            expiry: alignedEndtime
        });

        _delegationsFrom[delegator].push(id);
        _delegationsTo[recipient].push(id);

        emit DelegationCreated(id, delegator, recipient, amount, alignedEndtime);
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Get delegation by ID.
    function getDelegation(uint256 id) external view override returns (Delegation memory) {
        return _delegations[id];
    }

    /// @notice Get delegable balance (voting power - active delegated out).
    function delegableBalance(address account) external view override returns (uint256) {
        return _delegableBalance(account);
    }

    /// @notice Internal delegable balance calculation.
    function _delegableBalance(address account) internal view returns (uint256) {
        uint256 votingPwr = votingPowerSource.votingPower(account);
        uint256 delegatedOutAmt = _calculateDelegatedOut(account);
        if (delegatedOutAmt >= votingPwr) return 0;
        return votingPwr - delegatedOutAmt;
    }

    /// @notice Calculate total delegated out (view, no cleanup).
    function _calculateDelegatedOut(address user) internal view returns (uint256 total) {
        uint256[] storage ids = _delegationsFrom[user];
        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;

        for (uint256 i = 0; i < ids.length; i++) {
            Delegation storage d = _delegations[ids[i]];
            if (d.expiry > currentWeek) {
                total += d.amount;
            }
        }
    }

    /// @notice Get total delegated out with cleanup.
    function delegatedOut(address user) external override returns (uint256 total) {
        total = _cleanupAndSumDelegationsFrom(user);
    }

    /// @notice Get total delegated in with cleanup.
    function delegatedIn(address user) external override returns (uint256 total) {
        total = _cleanupAndSumDelegationsTo(user);
    }

    /// @notice Get active delegation IDs from user (with cleanup).
    function getDelegationsFrom(address user) external override returns (uint256[] memory) {
        _cleanupDelegationsFrom(user);
        return _delegationsFrom[user];
    }

    /// @notice Get active delegation IDs to user (with cleanup).
    function getDelegationsTo(address user) external override returns (uint256[] memory) {
        _cleanupDelegationsTo(user);
        return _delegationsTo[user];
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLEANUP FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Cleanup expired delegations from user's "from" array and return sum.
    function _cleanupAndSumDelegationsFrom(address user) internal returns (uint256 total) {
        uint256[] storage ids = _delegationsFrom[user];
        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;
        uint256 i = 0;

        while (i < ids.length) {
            Delegation storage d = _delegations[ids[i]];
            if (d.expiry <= currentWeek) {
                // Expired: swap with last and pop
                ids[i] = ids[ids.length - 1];
                ids.pop();
            } else {
                total += d.amount;
                i++;
            }
        }
    }

    /// @notice Cleanup expired delegations from user's "to" array and return sum.
    function _cleanupAndSumDelegationsTo(address user) internal returns (uint256 total) {
        uint256[] storage ids = _delegationsTo[user];
        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;
        uint256 i = 0;

        while (i < ids.length) {
            Delegation storage d = _delegations[ids[i]];
            if (d.expiry <= currentWeek) {
                // Expired: swap with last and pop
                ids[i] = ids[ids.length - 1];
                ids.pop();
            } else {
                total += d.amount;
                i++;
            }
        }
    }

    /// @notice Cleanup only (no sum) for delegations from user.
    function _cleanupDelegationsFrom(address user) internal {
        uint256[] storage ids = _delegationsFrom[user];
        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;
        uint256 i = 0;

        while (i < ids.length) {
            if (_delegations[ids[i]].expiry <= currentWeek) {
                ids[i] = ids[ids.length - 1];
                ids.pop();
            } else {
                i++;
            }
        }
    }

    /// @notice Cleanup only (no sum) for delegations to user.
    function _cleanupDelegationsTo(address user) internal {
        uint256[] storage ids = _delegationsTo[user];
        uint256 currentWeek = (block.timestamp / WEEK) * WEEK;
        uint256 i = 0;

        while (i < ids.length) {
            if (_delegations[ids[i]].expiry <= currentWeek) {
                ids[i] = ids[ids.length - 1];
                ids.pop();
            } else {
                i++;
            }
        }
    }
}
