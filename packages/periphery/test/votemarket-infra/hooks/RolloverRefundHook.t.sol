// SPDX-License-Identifier: GPL-3.0-only
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {Votemarket} from "@votemarket/src/Votemarket.sol";
import {MockOracleLens} from "@votemarket/test/mocks/OracleLens.sol";
import {IVotemarket, Campaign} from "@votemarket/src/interfaces/IVotemarket.sol";
import {RolloverRefundHook} from "src/votemarket-infra/hooks/RolloverRefundHook.sol";
import {FakeToken} from "test/votemarket-infra/mocks/FakeToken.sol";
import {SafeTransferLib} from "@solady/src/utils/SafeTransferLib.sol";

/// @dev Minimal mock votemarket for unit testing the hook in isolation
contract MockVotemarket {
    Campaign internal _campaign;
    uint256 public mockRemainingPeriods;
    bool public mockIsClosed;
    uint256 public mockCurrentEpoch;
    uint256 public lastIncreasedCampaignId;
    uint256 public lastIncreasedAmount;

    function setCampaign(Campaign memory c) external {
        _campaign = c;
    }

    function setRemainingPeriods(uint256 v) external {
        mockRemainingPeriods = v;
    }

    function setClosed(bool v) external {
        mockIsClosed = v;
    }

    function setCurrentEpoch(uint256 v) external {
        mockCurrentEpoch = v;
    }

    // --- IVotemarket ---
    function getCampaign(uint256) external view returns (Campaign memory) {
        return _campaign;
    }

    // --- IVotemarketV2 ---
    function getRemainingPeriods(uint256, uint256) external view returns (uint256) {
        return mockRemainingPeriods;
    }

    function isClosedCampaign(uint256) external view returns (bool) {
        return mockIsClosed;
    }

    function currentEpoch() external view returns (uint256) {
        return mockCurrentEpoch;
    }

    function increaseTotalRewardAmount(uint256 campaignId, uint256 amount) external {
        lastIncreasedCampaignId = campaignId;
        lastIncreasedAmount = amount;
        SafeTransferLib.safeTransferFrom(_campaign.rewardToken, msg.sender, address(this), amount);
    }

    /// @dev Simulates votemarket calling the hook: transfers tokens then calls doSomething
    function callDoSomething(
        address hook,
        uint256 campaignId,
        address rewardToken,
        uint256 epoch,
        uint256 leftover
    ) external {
        SafeTransferLib.safeTransfer(rewardToken, hook, leftover);
        RolloverRefundHook(hook).doSomething(campaignId, 1, rewardToken, epoch, leftover, "");
    }
}

// =======================================================================
// Unit tests (mock votemarket for full control)
// =======================================================================

contract RolloverRefundHookTest is Test {
    MockVotemarket mock;
    FakeToken rewardToken;
    RolloverRefundHook hook;

    address governance = address(this);
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address keeper = makeAddr("keeper");

    uint256 constant CAMPAIGN_ID = 0;
    uint256 constant EPOCH = 1000 weeks;
    uint256 constant LEFTOVER = 100e18;

    // Re-declared events for expectEmit
    event LeftoverReceived(
        address indexed votemarket,
        uint256 indexed campaignId,
        address rewardToken,
        uint256 indexed epoch,
        uint256 amount,
        bool isRollover
    );
    event RolloverExecuted(address indexed votemarket, uint256 indexed campaignId, uint256 amount);
    event RefundExecuted(
        address indexed votemarket, uint256 indexed campaignId, address indexed recipient, uint256 amount
    );
    event EnabledVotemarket(address indexed votemarket);
    event DisabledVotemarket(address indexed votemarket);
    event ThresholdUpdated(uint256 newThreshold);
    event CampaignThresholdUpdated(address indexed votemarket, uint256 indexed campaignId, uint256 newThreshold);

    function setUp() public {
        rewardToken = new FakeToken("Mock Token", "MOCK", 18);
        mock = new MockVotemarket();
        hook = new RolloverRefundHook(governance, 1);

        mock.setCampaign(
            Campaign({
                chainId: 1,
                gauge: address(0xBEEF),
                manager: alice,
                rewardToken: address(rewardToken),
                numberOfPeriods: 4,
                maxRewardPerVote: 1 gwei,
                totalRewardAmount: 1000e18,
                totalDistributed: 0,
                startTimestamp: EPOCH,
                endTimestamp: EPOCH + 4 weeks,
                hook: address(hook)
            })
        );
        mock.setRemainingPeriods(4);
        mock.setCurrentEpoch(EPOCH);

        hook.enableVotemarket(address(mock));
        rewardToken.mint(address(mock), 10_000e18);
    }

    // -----------------------------------------------------------------------
    // Constructor
    // -----------------------------------------------------------------------

    function test_constructor() public view {
        assertEq(hook.governance(), governance);
        assertEq(hook.rolloverThreshold(), 1);
    }

    function test_constructor_revertsZeroThreshold() public {
        vm.expectRevert(RolloverRefundHook.ZERO_AMOUNT.selector);
        new RolloverRefundHook(governance, 0);
    }

    function test_constructor_revertsZeroGovernance() public {
        vm.expectRevert(RolloverRefundHook.ZERO_ADDRESS.selector);
        new RolloverRefundHook(address(0), 1);
    }

    // -----------------------------------------------------------------------
    // doSomething - access control
    // -----------------------------------------------------------------------

    function test_doSomething_revertsUnauthorizedVotemarket() public {
        vm.expectRevert(RolloverRefundHook.UNAUTHORIZED_VOTEMARKET.selector);
        hook.doSomething(CAMPAIGN_ID, 1, address(rewardToken), EPOCH, LEFTOVER, "");
    }

    function test_doSomething_revertsAfterVotemarketDisabled() public {
        hook.disableVotemarket(address(mock));

        vm.prank(address(mock));
        vm.expectRevert(RolloverRefundHook.UNAUTHORIZED_VOTEMARKET.selector);
        hook.doSomething(CAMPAIGN_ID, 1, address(rewardToken), EPOCH, LEFTOVER, "");
    }

    // -----------------------------------------------------------------------
    // doSomething - rollover path (remainingPeriods > threshold)
    // -----------------------------------------------------------------------

    function test_doSomething_storesRollover() public {
        mock.setRemainingPeriods(4); // 4 > threshold(1)

        vm.expectEmit(true, true, true, true, address(hook));
        emit LeftoverReceived(address(mock), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER, true);

        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), LEFTOVER);
        assertEq(rewardToken.balanceOf(address(hook)), LEFTOVER);
    }

    function test_doSomething_rolloverAtThresholdPlusOne() public {
        mock.setRemainingPeriods(2); // 2 > threshold(1) -> rollover

        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), LEFTOVER);
    }

    function test_doSomething_accumulatesMultipleLeftovers() public {
        mock.setRemainingPeriods(4);

        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH + 1 weeks, 50e18);

        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), LEFTOVER + 50e18);
        assertEq(rewardToken.balanceOf(address(hook)), LEFTOVER + 50e18);
    }

    // -----------------------------------------------------------------------
    // doSomething - refund path (remainingPeriods <= threshold)
    // -----------------------------------------------------------------------

    function test_doSomething_refundsAtThreshold() public {
        mock.setRemainingPeriods(1); // 1 <= threshold(1) -> refund

        uint256 managerBefore = rewardToken.balanceOf(alice);

        vm.expectEmit(true, true, true, true, address(hook));
        emit RefundExecuted(address(mock), CAMPAIGN_ID, alice, LEFTOVER);

        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        assertEq(rewardToken.balanceOf(alice), managerBefore + LEFTOVER);
        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), 0);
        assertEq(rewardToken.balanceOf(address(hook)), 0);
    }

    function test_doSomething_refundsAtRemainingOne() public {
        mock.setRemainingPeriods(1);

        uint256 managerBefore = rewardToken.balanceOf(alice);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        assertEq(rewardToken.balanceOf(alice), managerBefore + LEFTOVER);
        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), 0);
    }

    function test_doSomething_refundsAtRemainingZero() public {
        mock.setRemainingPeriods(0);

        uint256 managerBefore = rewardToken.balanceOf(alice);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        assertEq(rewardToken.balanceOf(alice), managerBefore + LEFTOVER);
    }

    // -----------------------------------------------------------------------
    // doSomething - per-campaign threshold override
    // -----------------------------------------------------------------------

    function test_doSomething_campaignThresholdOverride_refund() public {
        hook.setCampaignThreshold(address(mock), CAMPAIGN_ID, 3);

        // remainingPeriods=3, campaign threshold=3 -> 3 <= 3 -> refund
        mock.setRemainingPeriods(3);

        uint256 managerBefore = rewardToken.balanceOf(alice);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        assertEq(rewardToken.balanceOf(alice), managerBefore + LEFTOVER);
        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), 0);
    }

    function test_doSomething_campaignThresholdOverride_rollover() public {
        hook.setCampaignThreshold(address(mock), CAMPAIGN_ID, 1);

        // remainingPeriods=2, campaign threshold=1 -> 2 > 1 -> rollover
        mock.setRemainingPeriods(2);

        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), LEFTOVER);
    }

    function test_doSomething_campaignThresholdZeroUsesGlobal() public {
        hook.setCampaignThreshold(address(mock), CAMPAIGN_ID, 0);

        mock.setRemainingPeriods(3); // 3 > global(1) -> rollover

        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), LEFTOVER);
    }

    // -----------------------------------------------------------------------
    // executeRollovers - access control
    // -----------------------------------------------------------------------

    function test_executeRollovers_revertsUnauthorizedVotemarket() public {
        uint256[] memory ids = new uint256[](1);
        ids[0] = CAMPAIGN_ID;

        vm.expectRevert(RolloverRefundHook.UNAUTHORIZED_VOTEMARKET.selector);
        hook.executeRollovers(address(0xDEAD), ids);
    }

    // -----------------------------------------------------------------------
    // executeRollovers - skip zero
    // -----------------------------------------------------------------------

    function test_executeRollovers_skipsZeroAmount() public {
        uint256[] memory ids = new uint256[](1);
        ids[0] = CAMPAIGN_ID;

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), 0);
        assertEq(mock.lastIncreasedAmount(), 0);
    }

    function test_executeRollovers_emptyArray() public {
        uint256[] memory ids = new uint256[](0);

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);
        // no revert
    }

    // -----------------------------------------------------------------------
    // executeRollovers - normal rollover (campaign active)
    // -----------------------------------------------------------------------

    function test_executeRollovers_rollover() public {
        // Store pending via doSomething
        mock.setRemainingPeriods(4);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);
        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), LEFTOVER);

        // Campaign still active for executeRollovers
        mock.setRemainingPeriods(3);
        mock.setClosed(false);

        uint256[] memory ids = new uint256[](1);
        ids[0] = CAMPAIGN_ID;

        vm.expectEmit(true, true, false, true, address(hook));
        emit RolloverExecuted(address(mock), CAMPAIGN_ID, LEFTOVER);

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), 0);
        assertEq(mock.lastIncreasedAmount(), LEFTOVER);
        assertEq(mock.lastIncreasedCampaignId(), CAMPAIGN_ID);
        assertEq(rewardToken.balanceOf(address(hook)), 0);
    }

    function test_executeRollovers_rolloverAtRemainingTwo() public {
        mock.setRemainingPeriods(4);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        // remainingPeriods=2 > 1 -> rollover
        mock.setRemainingPeriods(2);
        mock.setClosed(false);

        uint256[] memory ids = new uint256[](1);
        ids[0] = CAMPAIGN_ID;

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        assertEq(mock.lastIncreasedAmount(), LEFTOVER);
    }

    // -----------------------------------------------------------------------
    // executeRollovers - fallback refund (campaign closed)
    // -----------------------------------------------------------------------

    function test_executeRollovers_refundWhenClosed() public {
        mock.setRemainingPeriods(4);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        // Campaign got closed before keeper called executeRollovers
        mock.setClosed(true);
        mock.setRemainingPeriods(3); // still has periods, but closed

        uint256 managerBefore = rewardToken.balanceOf(alice);
        uint256[] memory ids = new uint256[](1);
        ids[0] = CAMPAIGN_ID;

        vm.expectEmit(true, true, true, true, address(hook));
        emit RefundExecuted(address(mock), CAMPAIGN_ID, alice, LEFTOVER);

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), 0);
        assertEq(rewardToken.balanceOf(alice), managerBefore + LEFTOVER);
        assertEq(rewardToken.balanceOf(address(hook)), 0);
    }

    // -----------------------------------------------------------------------
    // executeRollovers - fallback refund (campaign expired)
    // -----------------------------------------------------------------------

    function test_executeRollovers_refundWhenExpiredZeroRemaining() public {
        mock.setRemainingPeriods(4);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        // Campaign expired naturally (time passed endTimestamp)
        mock.setClosed(false);
        mock.setRemainingPeriods(0);

        uint256 managerBefore = rewardToken.balanceOf(alice);
        uint256[] memory ids = new uint256[](1);
        ids[0] = CAMPAIGN_ID;

        vm.expectEmit(true, true, true, true, address(hook));
        emit RefundExecuted(address(mock), CAMPAIGN_ID, alice, LEFTOVER);

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        assertEq(hook.pendingRollovers(address(mock), CAMPAIGN_ID), 0);
        assertEq(rewardToken.balanceOf(alice), managerBefore + LEFTOVER);
    }

    function test_executeRollovers_refundWhenRemainingOne() public {
        mock.setRemainingPeriods(4);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        // Last period
        mock.setClosed(false);
        mock.setRemainingPeriods(1);

        uint256 managerBefore = rewardToken.balanceOf(alice);
        uint256[] memory ids = new uint256[](1);
        ids[0] = CAMPAIGN_ID;

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        assertEq(rewardToken.balanceOf(alice), managerBefore + LEFTOVER);
    }

    // -----------------------------------------------------------------------
    // executeRollovers - batch execution
    // -----------------------------------------------------------------------

    function test_executeRollovers_batchRollover() public {
        mock.setRemainingPeriods(4);
        mock.callDoSomething(address(hook), 0, address(rewardToken), EPOCH, 50e18);
        mock.callDoSomething(address(hook), 1, address(rewardToken), EPOCH, 70e18);

        assertEq(hook.pendingRollovers(address(mock), 0), 50e18);
        assertEq(hook.pendingRollovers(address(mock), 1), 70e18);

        mock.setRemainingPeriods(3);
        mock.setClosed(false);

        uint256[] memory ids = new uint256[](2);
        ids[0] = 0;
        ids[1] = 1;

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        assertEq(hook.pendingRollovers(address(mock), 0), 0);
        assertEq(hook.pendingRollovers(address(mock), 1), 0);
    }

    function test_executeRollovers_batchRefundWhenClosed() public {
        mock.setRemainingPeriods(4);
        mock.callDoSomething(address(hook), 0, address(rewardToken), EPOCH, 50e18);
        mock.callDoSomething(address(hook), 1, address(rewardToken), EPOCH, 70e18);

        mock.setClosed(true);

        uint256 managerBefore = rewardToken.balanceOf(alice);
        uint256[] memory ids = new uint256[](2);
        ids[0] = 0;
        ids[1] = 1;

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        assertEq(rewardToken.balanceOf(alice), managerBefore + 50e18 + 70e18);
    }

    function test_executeRollovers_batchSkipsZeroAmounts() public {
        mock.setRemainingPeriods(4);
        // Only campaign 1 has pending, campaign 0 has nothing
        mock.callDoSomething(address(hook), 1, address(rewardToken), EPOCH, LEFTOVER);

        mock.setRemainingPeriods(3);
        mock.setClosed(false);

        uint256[] memory ids = new uint256[](2);
        ids[0] = 0;
        ids[1] = 1;

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        // Campaign 0 skipped, campaign 1 rolled over
        assertEq(mock.lastIncreasedAmount(), LEFTOVER);
    }

    // -----------------------------------------------------------------------
    // executeRollovers - CEI pattern (pending cleared before external calls)
    // -----------------------------------------------------------------------

    function test_executeRollovers_clearsPendingBeforeExternalCall() public {
        mock.setRemainingPeriods(4);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        mock.setRemainingPeriods(3);
        mock.setClosed(false);

        uint256[] memory ids = new uint256[](1);
        ids[0] = CAMPAIGN_ID;

        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        // Calling again should be a no-op (pending was cleared)
        vm.prank(keeper);
        hook.executeRollovers(address(mock), ids);

        // Only one increase happened
        assertEq(mock.lastIncreasedAmount(), LEFTOVER);
    }

    // -----------------------------------------------------------------------
    // executeRollovers - anyone can call
    // -----------------------------------------------------------------------

    function test_executeRollovers_anyoneCanCall() public {
        mock.setRemainingPeriods(4);
        mock.callDoSomething(address(hook), CAMPAIGN_ID, address(rewardToken), EPOCH, LEFTOVER);

        mock.setRemainingPeriods(3);

        uint256[] memory ids = new uint256[](1);
        ids[0] = CAMPAIGN_ID;

        // Random address can execute
        vm.prank(makeAddr("random"));
        hook.executeRollovers(address(mock), ids);

        assertEq(mock.lastIncreasedAmount(), LEFTOVER);
    }

    // -----------------------------------------------------------------------
    // Governance - setRolloverThreshold
    // -----------------------------------------------------------------------

    function test_setRolloverThreshold() public {
        vm.expectEmit(false, false, false, true, address(hook));
        emit ThresholdUpdated(5);

        hook.setRolloverThreshold(5);
        assertEq(hook.rolloverThreshold(), 5);
    }

    function test_setRolloverThreshold_revertsNotGovernance() public {
        vm.prank(alice);
        vm.expectRevert(RolloverRefundHook.AUTH_GOVERNANCE_ONLY.selector);
        hook.setRolloverThreshold(5);
    }

    function test_setRolloverThreshold_revertsZero() public {
        vm.expectRevert(RolloverRefundHook.ZERO_AMOUNT.selector);
        hook.setRolloverThreshold(0);
    }

    // -----------------------------------------------------------------------
    // Governance - setCampaignThreshold
    // -----------------------------------------------------------------------

    function test_setCampaignThreshold() public {
        vm.expectEmit(true, true, false, true, address(hook));
        emit CampaignThresholdUpdated(address(mock), CAMPAIGN_ID, 5);

        hook.setCampaignThreshold(address(mock), CAMPAIGN_ID, 5);
        assertEq(hook.campaignThresholds(address(mock), CAMPAIGN_ID), 5);
    }

    function test_setCampaignThreshold_revertsNotGovernance() public {
        vm.prank(alice);
        vm.expectRevert(RolloverRefundHook.AUTH_GOVERNANCE_ONLY.selector);
        hook.setCampaignThreshold(address(mock), CAMPAIGN_ID, 5);
    }

    function test_setCampaignThreshold_resetToGlobal() public {
        hook.setCampaignThreshold(address(mock), CAMPAIGN_ID, 5);
        assertEq(hook.campaignThresholds(address(mock), CAMPAIGN_ID), 5);

        hook.setCampaignThreshold(address(mock), CAMPAIGN_ID, 0);
        assertEq(hook.campaignThresholds(address(mock), CAMPAIGN_ID), 0);
    }

    // -----------------------------------------------------------------------
    // Governance - enableVotemarket / disableVotemarket
    // -----------------------------------------------------------------------

    function test_enableVotemarket() public {
        address newVm = makeAddr("newVotemarket");
        assertEq(hook.votemarkets(newVm), false);

        vm.expectEmit(true, false, false, false, address(hook));
        emit EnabledVotemarket(newVm);

        hook.enableVotemarket(newVm);
        assertEq(hook.votemarkets(newVm), true);
    }

    function test_enableVotemarket_revertsNotGovernance() public {
        vm.prank(alice);
        vm.expectRevert(RolloverRefundHook.AUTH_GOVERNANCE_ONLY.selector);
        hook.enableVotemarket(address(0x1234));
    }

    function test_disableVotemarket() public {
        assertEq(hook.votemarkets(address(mock)), true);

        vm.expectEmit(true, false, false, false, address(hook));
        emit DisabledVotemarket(address(mock));

        hook.disableVotemarket(address(mock));
        assertEq(hook.votemarkets(address(mock)), false);
    }

    function test_disableVotemarket_revertsNotGovernance() public {
        vm.prank(alice);
        vm.expectRevert(RolloverRefundHook.AUTH_GOVERNANCE_ONLY.selector);
        hook.disableVotemarket(address(mock));
    }

    // -----------------------------------------------------------------------
    // Governance - rescueERC20
    // -----------------------------------------------------------------------

    function test_rescueERC20() public {
        rewardToken.mint(address(hook), 500e18);

        hook.rescueERC20(address(rewardToken), 500e18, bob);

        assertEq(rewardToken.balanceOf(bob), 500e18);
        assertEq(rewardToken.balanceOf(address(hook)), 0);
    }

    function test_rescueERC20_revertsNotGovernance() public {
        vm.prank(alice);
        vm.expectRevert(RolloverRefundHook.AUTH_GOVERNANCE_ONLY.selector);
        hook.rescueERC20(address(rewardToken), 100e18, alice);
    }

    function test_rescueERC20_revertsZeroAddress() public {
        vm.expectRevert(RolloverRefundHook.ZERO_ADDRESS.selector);
        hook.rescueERC20(address(rewardToken), 100e18, address(0));
    }

    // -----------------------------------------------------------------------
    // Governance - transferGovernance / acceptGovernance
    // -----------------------------------------------------------------------

    function test_transferGovernance() public {
        hook.transferGovernance(alice);

        assertEq(hook.futureGovernance(), alice);
        assertEq(hook.governance(), governance);
    }

    function test_transferGovernance_revertsNotGovernance() public {
        vm.prank(alice);
        vm.expectRevert(RolloverRefundHook.AUTH_GOVERNANCE_ONLY.selector);
        hook.transferGovernance(alice);
    }

    function test_transferGovernance_revertsZeroAddress() public {
        vm.expectRevert(RolloverRefundHook.ZERO_ADDRESS.selector);
        hook.transferGovernance(address(0));
    }

    function test_acceptGovernance() public {
        hook.transferGovernance(alice);

        vm.prank(alice);
        hook.acceptGovernance();

        assertEq(hook.governance(), alice);
        assertEq(hook.futureGovernance(), address(0));
    }

    function test_acceptGovernance_revertsNotFutureGovernance() public {
        hook.transferGovernance(alice);

        vm.prank(bob);
        vm.expectRevert(RolloverRefundHook.AUTH_GOVERNANCE_ONLY.selector);
        hook.acceptGovernance();
    }

    function test_acceptGovernance_oldGovernanceLosesAccess() public {
        hook.transferGovernance(alice);
        vm.prank(alice);
        hook.acceptGovernance();

        // Old governance cannot call governance-only functions
        vm.expectRevert(RolloverRefundHook.AUTH_GOVERNANCE_ONLY.selector);
        hook.setRolloverThreshold(10);
    }
}

// =======================================================================
// Integration tests (real Votemarket contract)
// =======================================================================

contract RolloverRefundHookIntegrationTest is Test {
    MockOracleLens oracleLens;
    Votemarket votemarket;
    FakeToken rewardToken;
    RolloverRefundHook hook;

    address governance = address(this);
    address alice = makeAddr("alice");
    address gauge = address(0xBEEF);

    uint256 campaignId;

    event RolloverExecuted(address indexed votemarket, uint256 indexed campaignId, uint256 amount);
    event RefundExecuted(
        address indexed votemarket, uint256 indexed campaignId, address indexed recipient, uint256 amount
    );

    function setUp() public {
        oracleLens = new MockOracleLens();
        votemarket = new Votemarket({
            _governance: governance,
            _oracle: address(oracleLens),
            _feeCollector: governance,
            _epochLength: 1 weeks,
            _minimumPeriods: 2
        });

        rewardToken = new FakeToken("Mock Token", "MOCK", 18);
        hook = new RolloverRefundHook(governance, 1);

        hook.enableVotemarket(address(votemarket));

        // Create campaign: 4 periods, tiny maxRewardPerVote to force leftover
        rewardToken.mint(address(this), 1000e18);
        rewardToken.approve(address(votemarket), 1000e18);

        address[] memory addresses = new address[](0);
        campaignId = votemarket.createCampaign(
            1,
            gauge,
            alice,
            address(rewardToken),
            4,
            1 gwei, // very low -> almost everything becomes leftover
            1000e18,
            addresses,
            address(hook),
            false
        );

        // Set votes so updateEpoch can compute rewardPerVote
        oracleLens.setTotalVotes(gauge, 0, 5e18);
    }

    /// @notice Full flow: updateEpoch -> doSomething stores pending -> executeRollovers processes
    function test_fullFlow_rolloverExecution() public {
        Campaign memory campaign = votemarket.getCampaign(campaignId);
        uint256 startEpoch = campaign.startTimestamp;

        vm.warp(startEpoch);
        votemarket.updateEpoch(campaignId, startEpoch, "");

        // Pending rollover stored (remaining=4 > threshold=1)
        uint256 pending = hook.pendingRollovers(address(votemarket), campaignId);
        assertGt(pending, 0, "Should have pending rollover");

        // Execute the rollover
        uint256[] memory ids = new uint256[](1);
        ids[0] = campaignId;
        hook.executeRollovers(address(votemarket), ids);

        assertEq(hook.pendingRollovers(address(votemarket), campaignId), 0);
        assertEq(rewardToken.balanceOf(address(hook)), 0);
    }

    /// @notice doSomething refunds directly when near campaign end
    function test_fullFlow_refundNearEnd() public {
        Campaign memory campaign = votemarket.getCampaign(campaignId);
        uint256 startEpoch = campaign.startTimestamp;

        // Epoch 1: remaining=4 > 1 -> rollover
        vm.warp(startEpoch);
        votemarket.updateEpoch(campaignId, startEpoch, "");

        uint256 pending1 = hook.pendingRollovers(address(votemarket), campaignId);
        assertGt(pending1, 0);

        // Epoch 2: remaining=3 > 1 -> rollover
        vm.warp(startEpoch + 1 weeks);
        votemarket.updateEpoch(campaignId, startEpoch + 1 weeks, "");

        uint256 pending2 = hook.pendingRollovers(address(votemarket), campaignId);
        assertGt(pending2, pending1, "Should have accumulated more");

        // Epoch 3: remaining=2 > 1 -> rollover
        vm.warp(startEpoch + 2 weeks);
        votemarket.updateEpoch(campaignId, startEpoch + 2 weeks, "");

        uint256 pending3 = hook.pendingRollovers(address(votemarket), campaignId);
        assertGt(pending3, pending2, "Should have accumulated more");

        // Epoch 4: remaining=1 <= 1 -> refund directly
        vm.warp(startEpoch + 3 weeks);
        uint256 managerBefore = rewardToken.balanceOf(alice);
        votemarket.updateEpoch(campaignId, startEpoch + 3 weeks, "");

        assertGt(rewardToken.balanceOf(alice), managerBefore, "Manager should have received direct refund");
        // Pending unchanged (refund path doesn't touch pending)
        assertEq(hook.pendingRollovers(address(votemarket), campaignId), pending3);
    }

    /// @notice Fallback refund in executeRollovers when campaign expired (remainingPeriods=0)
    function test_fullFlow_executeRolloversAfterExpiry() public {
        Campaign memory campaign = votemarket.getCampaign(campaignId);
        uint256 startEpoch = campaign.startTimestamp;

        // Store pending at first epoch
        vm.warp(startEpoch);
        votemarket.updateEpoch(campaignId, startEpoch, "");

        uint256 pending = hook.pendingRollovers(address(votemarket), campaignId);
        assertGt(pending, 0);

        // Skip far past end of campaign
        vm.warp(campaign.endTimestamp + 10 weeks);

        // remainingPeriods is now 0, should refund
        uint256 managerBefore = rewardToken.balanceOf(alice);
        uint256[] memory ids = new uint256[](1);
        ids[0] = campaignId;

        hook.executeRollovers(address(votemarket), ids);

        assertEq(hook.pendingRollovers(address(votemarket), campaignId), 0);
        assertEq(rewardToken.balanceOf(alice), managerBefore + pending);
    }

    /// @notice Fallback refund in executeRollovers when campaign is explicitly closed
    function test_fullFlow_executeRolloversAfterClose() public {
        Campaign memory campaign = votemarket.getCampaign(campaignId);
        uint256 startEpoch = campaign.startTimestamp;

        // Update all 4 epochs (required to close campaign)
        vm.warp(startEpoch);
        votemarket.updateEpoch(campaignId, startEpoch, "");

        vm.warp(startEpoch + 1 weeks);
        votemarket.updateEpoch(campaignId, startEpoch + 1 weeks, "");

        vm.warp(startEpoch + 2 weeks);
        votemarket.updateEpoch(campaignId, startEpoch + 2 weeks, "");

        vm.warp(startEpoch + 3 weeks);
        votemarket.updateEpoch(campaignId, startEpoch + 3 weeks, "");

        // Pending from first three epochs (remaining > 1)
        uint256 pending = hook.pendingRollovers(address(votemarket), campaignId);
        assertGt(pending, 0, "Should have pending from early epochs");

        // Skip past claim window so manager can close
        vm.warp(campaign.endTimestamp + 24 weeks + 1);
        vm.prank(alice);
        votemarket.closeCampaign(campaignId);

        assertTrue(votemarket.isClosedCampaign(campaignId));

        // Execute rollovers on closed campaign -> fallback refund
        uint256 managerBefore = rewardToken.balanceOf(alice);
        uint256[] memory ids = new uint256[](1);
        ids[0] = campaignId;

        hook.executeRollovers(address(votemarket), ids);

        assertEq(hook.pendingRollovers(address(votemarket), campaignId), 0);
        assertEq(rewardToken.balanceOf(alice), managerBefore + pending);
    }

    /// @notice Multiple epochs accumulate pending, then single executeRollovers drains all
    function test_fullFlow_accumulateThenExecute() public {
        Campaign memory campaign = votemarket.getCampaign(campaignId);
        uint256 startEpoch = campaign.startTimestamp;

        // Epoch 1
        vm.warp(startEpoch);
        votemarket.updateEpoch(campaignId, startEpoch, "");
        uint256 after1 = hook.pendingRollovers(address(votemarket), campaignId);

        // Epoch 2
        vm.warp(startEpoch + 1 weeks);
        votemarket.updateEpoch(campaignId, startEpoch + 1 weeks, "");
        uint256 after2 = hook.pendingRollovers(address(votemarket), campaignId);

        assertGt(after2, after1, "Should accumulate across epochs");

        // Execute all at once
        uint256[] memory ids = new uint256[](1);
        ids[0] = campaignId;
        hook.executeRollovers(address(votemarket), ids);

        assertEq(hook.pendingRollovers(address(votemarket), campaignId), 0);
        assertEq(rewardToken.balanceOf(address(hook)), 0);
    }

    /// @notice Verify hook tokens don't get stuck when votemarket is not enabled
    function test_fullFlow_unsetVotemarketRescue() public {
        // Disable votemarket in hook before updateEpoch
        hook.disableVotemarket(address(votemarket));

        Campaign memory campaign = votemarket.getCampaign(campaignId);
        vm.warp(campaign.startTimestamp);

        // updateEpoch transfers tokens to hook, but doSomething reverts (unauthorized)
        // Votemarket uses low-level call and ignores revert
        votemarket.updateEpoch(campaignId, campaign.startTimestamp, "");

        // Tokens are stuck on the hook
        uint256 hookBalance = rewardToken.balanceOf(address(hook));
        assertGt(hookBalance, 0, "Tokens stuck on hook");

        // Governance can rescue
        hook.rescueERC20(address(rewardToken), hookBalance, alice);
        assertEq(rewardToken.balanceOf(alice), hookBalance);
        assertEq(rewardToken.balanceOf(address(hook)), 0);
    }
}
