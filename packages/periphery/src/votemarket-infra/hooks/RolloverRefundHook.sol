// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import "@solady/src/utils/SafeTransferLib.sol";
import "@votemarket/src/interfaces/IVotemarket.sol";

/// @title RolloverRefundHook - Hook to rollover or refund campaign leftovers
/// @notice When a campaign has enough remaining periods, leftovers are rolled over
///         (re-injected via `increaseTotalRewardAmount`). When near the end, they are
///         refunded to the campaign manager to avoid disproportionate distribution.
/// @dev Refunds are executed immediately in doSomething() (no reentrancy conflict).
///      Rollovers use a 2-step pattern because increaseTotalRewardAmount is nonReentrant:
///      Step 1: Votemarket calls doSomething() -> stores pending rollover amount
///      Step 2: Keeper/anyone calls executeRollover() in a separate tx
/// @notice Functions available on Votemarket but not exposed in IVotemarket
interface IVotemarketV2 {
    function getRemainingPeriods(uint256 campaignId, uint256 epoch) external view returns (uint256);
    function increaseTotalRewardAmount(uint256 campaignId, uint256 totalRewardAmount) external;
    function isClosedCampaign(uint256 campaignId) external view returns (bool);
    function currentEpoch() external view returns (uint256);
}

/// @custom:contact contact@stakedao.org
/// @dev Fee-on-transfer and rebasing tokens are not supported.
///      Fee-on-transfer tokens will cause reverts due to balance mismatches.
///      Rebasing tokens will have accounting issues as stored amounts may diverge from actual balances.
contract RolloverRefundHook {
    /// -----------------------------------------------------------------------
    /// Governance state
    /// -----------------------------------------------------------------------

    /// @notice Active governance address with full administrative control
    address public governance;

    /// @notice Future governance address for 2-step governance transfer
    address public futureGovernance;

    /// -----------------------------------------------------------------------
    /// Configuration
    /// -----------------------------------------------------------------------

    /// @notice Minimum remaining periods required for rollover
    /// @dev If remainingPeriods > threshold -> rollover, else -> refund
    ///      Default recommendation: 2 (refund when only 1-2 periods left)
    uint256 public rolloverThreshold;

    /// @notice Per-campaign threshold override (0 = use global threshold)
    mapping(address votemarket => mapping(uint256 campaignId => uint256)) public campaignThresholds;

    /// -----------------------------------------------------------------------
    /// Storage
    /// -----------------------------------------------------------------------

    /// @notice Whitelist of authorized votemarkets
    mapping(address votemarket => bool isAuthorized) public votemarkets;

    /// @notice Accumulated pending rollover amounts per campaign
    mapping(address votemarket => mapping(uint256 campaignId => uint256)) public pendingRollovers;


    /// -----------------------------------------------------------------------
    /// Errors
    /// -----------------------------------------------------------------------

    error AUTH_GOVERNANCE_ONLY();
    error ZERO_ADDRESS();
    error ZERO_AMOUNT();
    error UNAUTHORIZED_VOTEMARKET();

    /// -----------------------------------------------------------------------
    /// Events
    /// -----------------------------------------------------------------------

    /// @notice Emitted when a leftover is received and classified
    event LeftoverReceived(
        address indexed votemarket,
        uint256 indexed campaignId,
        address rewardToken,
        uint256 indexed epoch,
        uint256 amount,
        bool isRollover
    );

    /// @notice Emitted when a rollover is executed via increaseTotalRewardAmount
    event RolloverExecuted(address indexed votemarket, uint256 indexed campaignId, uint256 amount);

    /// @notice Emitted when a refund is sent directly to the campaign manager
    event RefundExecuted(
        address indexed votemarket, uint256 indexed campaignId, address indexed recipient, uint256 amount
    );

    /// @notice Emitted when a votemarket is added to the whitelist
    event EnabledVotemarket(address indexed votemarket);

    /// @notice Emitted when a votemarket is removed from the whitelist
    event DisabledVotemarket(address indexed votemarket);

    /// @notice Emitted when the global rollover threshold is updated
    event ThresholdUpdated(uint256 newThreshold);

    /// @notice Emitted when a per-campaign threshold is updated
    event CampaignThresholdUpdated(address indexed votemarket, uint256 indexed campaignId, uint256 newThreshold);

    /// -----------------------------------------------------------------------
    /// Modifiers
    /// -----------------------------------------------------------------------

    modifier onlyGovernance() {
        if (msg.sender != governance) revert AUTH_GOVERNANCE_ONLY();
        _;
    }

    /// -----------------------------------------------------------------------
    /// Constructor
    /// -----------------------------------------------------------------------

    /// @param _governance Initial governance address
    /// @param _rolloverThreshold Minimum remaining periods for rollover (recommended: 2)
    constructor(address _governance, uint256 _rolloverThreshold) {
        if (_governance == address(0)) revert ZERO_ADDRESS();
        if (_rolloverThreshold == 0) revert ZERO_AMOUNT();
        governance = _governance;
        rolloverThreshold = _rolloverThreshold;
    }

    /// -----------------------------------------------------------------------
    /// Step 1 - Called by Votemarket during _updateRewardPerVote
    /// -----------------------------------------------------------------------

    /// @notice Called by Votemarket when campaign leftovers are detected
    /// @dev Decides rollover vs refund based on remaining periods, then accumulates
    ///      the amount in the corresponding bucket. Tokens are already on this contract.
    /// @param _campaignId Campaign ID within the votemarket
    /// @param _rewardToken Address of the reward token
    /// @param _epoch Epoch being processed
    /// @param _leftover Amount of leftover tokens received
    function doSomething(
        uint256 _campaignId,
        uint256, // _chainId
        address _rewardToken,
        uint256 _epoch,
        uint256 _leftover,
        bytes calldata
    ) external {
        if (!votemarkets[msg.sender]) revert UNAUTHORIZED_VOTEMARKET();

        // Get the effective threshold for this campaign
        uint256 threshold = campaignThresholds[msg.sender][_campaignId];
        if (threshold == 0) threshold = rolloverThreshold;

        // Check remaining periods to decide action
        uint256 remainingPeriods = IVotemarketV2(msg.sender).getRemainingPeriods(_campaignId, _epoch);

        if (remainingPeriods > threshold) {
            // Enough periods left -> store for rollover (needs separate tx)
            pendingRollovers[msg.sender][_campaignId] += _leftover;
            emit LeftoverReceived(msg.sender, _campaignId, _rewardToken, _epoch, _leftover, true);
        } else {
            // Near end of campaign -> refund directly to manager
            address manager = IVotemarket(msg.sender).getCampaign(_campaignId).manager;
            if (manager == address(0)) revert ZERO_ADDRESS();
            SafeTransferLib.safeTransfer(_rewardToken, manager, _leftover);
            emit RefundExecuted(msg.sender, _campaignId, manager, _leftover);
        }
    }

    /// -----------------------------------------------------------------------
    /// Step 2 - Called by keeper/anyone in a separate transaction
    /// -----------------------------------------------------------------------

    /// @notice Execute pending rollovers for multiple campaigns in a single tx
    /// @dev For each campaign: approves votemarket and calls increaseTotalRewardAmount,
    ///      which queues a CampaignUpgrade for the next epoch.
    /// @param _votemarket Address of the votemarket
    /// @param _campaignIds Array of campaign IDs to rollover
    function executeRollovers(address _votemarket, uint256[] calldata _campaignIds) external {
        if (!votemarkets[_votemarket]) revert UNAUTHORIZED_VOTEMARKET();

        uint256 epoch = IVotemarketV2(_votemarket).currentEpoch();

        for (uint256 i; i < _campaignIds.length; ++i) {
            uint256 campaignId = _campaignIds[i];
            uint256 amount = pendingRollovers[_votemarket][campaignId];
            if (amount == 0) continue;

            // Clear before external calls (CEI pattern)
            pendingRollovers[_votemarket][campaignId] = 0;

            Campaign memory campaign = IVotemarket(_votemarket).getCampaign(campaignId);
            if (campaign.manager == address(0)) revert ZERO_ADDRESS();

            // Check if campaign can still accept a rollover
            bool isClosed = IVotemarketV2(_votemarket).isClosedCampaign(campaignId);
            uint256 remainingPeriods = IVotemarketV2(_votemarket).getRemainingPeriods(campaignId, epoch);

            if (isClosed || remainingPeriods <= 1) {
                // Campaign ended -> refund to manager
                SafeTransferLib.safeTransfer(campaign.rewardToken, campaign.manager, amount);
                emit RefundExecuted(_votemarket, campaignId, campaign.manager, amount);
            } else {
                // Campaign active -> rollover
                SafeTransferLib.safeApprove(campaign.rewardToken, _votemarket, amount);
                IVotemarketV2(_votemarket).increaseTotalRewardAmount(campaignId, amount);
                emit RolloverExecuted(_votemarket, campaignId, amount);
            }
        }
    }

    /// -----------------------------------------------------------------------
    /// Governance functions
    /// -----------------------------------------------------------------------

    /// @notice Set the global rollover threshold
    /// @param _rolloverThreshold New threshold value
    function setRolloverThreshold(uint256 _rolloverThreshold) external onlyGovernance {
        if (_rolloverThreshold == 0) revert ZERO_AMOUNT();
        rolloverThreshold = _rolloverThreshold;
        emit ThresholdUpdated(_rolloverThreshold);
    }

    /// @notice Set a per-campaign threshold override
    /// @param _votemarket Votemarket address
    /// @param _campaignId Campaign ID
    /// @param _threshold Override threshold (0 to use global)
    function setCampaignThreshold(address _votemarket, uint256 _campaignId, uint256 _threshold)
        external
        onlyGovernance
    {
        campaignThresholds[_votemarket][_campaignId] = _threshold;
        emit CampaignThresholdUpdated(_votemarket, _campaignId, _threshold);
    }

    /// @notice Adds a votemarket to the whitelist
    /// @param _votemarket Address of the votemarket to whitelist
    function enableVotemarket(address _votemarket) external onlyGovernance {
        votemarkets[_votemarket] = true;
        emit EnabledVotemarket(_votemarket);
    }

    /// @notice Removes a votemarket from the whitelist
    /// @param _votemarket Address of the votemarket to remove
    function disableVotemarket(address _votemarket) external onlyGovernance {
        votemarkets[_votemarket] = false;
        emit DisabledVotemarket(_votemarket);
    }

    /// @notice Rescue any ERC20 token mistakenly sent to this contract
    /// @dev Governance must verify that rescued tokens are not part of any pending rollover
    ///      before calling this function, otherwise rollover execution will fail.
    /// @param _token Address of the token to rescue
    /// @param _amount Amount of tokens to rescue
    /// @param _recipient Address to receive the rescued tokens
    function rescueERC20(address _token, uint256 _amount, address _recipient) external onlyGovernance {
        if (_recipient == address(0)) revert ZERO_ADDRESS();
        SafeTransferLib.safeTransfer(_token, _recipient, _amount);
    }

    /// @notice Step 1/2 - Propose new governance
    /// @param _futureGovernance Address of the proposed new governance
    function transferGovernance(address _futureGovernance) external onlyGovernance {
        if (_futureGovernance == address(0)) revert ZERO_ADDRESS();
        futureGovernance = _futureGovernance;
    }

    /// @notice Step 2/2 - Accept governance
    function acceptGovernance() external {
        if (msg.sender != futureGovernance) revert AUTH_GOVERNANCE_ONLY();
        governance = futureGovernance;
        futureGovernance = address(0);
    }
}
