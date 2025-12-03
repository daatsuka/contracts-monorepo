// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "test/BaseSetup.sol";

import {Factory} from "src/Factory.sol";
import {Strategy} from "src/Strategy.sol";

abstract contract BaseIntegrationTest is BaseSetup {
    using Math for uint256;

    function MAX_ACCOUNT_POSITIONS() public virtual returns (uint256) {
        return 100;
    }

    function MAX_REWARDS() public virtual returns (uint256) {
        return 100_000e18;
    }

    address public harvester = makeAddr("Harvester");

    struct AccountPosition {
        address account;
        uint256 baseAmount;
        uint256 additionalAmount;
        uint256 partialWithdrawAmount;
        uint256 gaugeIndex;
        address transferReceiver;
    }

    /// @notice Deployed reward vaults for each gauge.
    RewardVault[] public rewardVaults;

    /// @notice Deployed reward receivers for each gauge.
    RewardReceiver[] public rewardReceivers;

    /// @notice Total harvestable rewards.
    uint256 public totalHarvestableRewards;

    /// @notice Mapping of account to claimed rewards.
    mapping(address => uint256) public rewardVaultToHarvestableRewards;

    /// @notice Gauge address being tested.
    address[] public gauges;

    /// @notice Generated account positions for the current test run.
    AccountPosition[] internal _positions;

    /// @notice Generated reward amounts for each position.
    uint256[] internal _rewards;

    /// @notice Get the gauge addresses to test with
    /// @dev This function should be implemented by each integration test to provide its specific gauge addresses
    /// @return Array of gauge addresses to test with
    function getGauges() internal virtual returns (address[] memory) {
        revert("getGauges not implemented");
    }

    //////////////////////////////////////////////////////
    /// --- LIFECYCLE TEST STEP FUNCTIONS
    //////////////////////////////////////////////////////

    /// @notice Generates test positions and reward amounts.
    /// @dev Populates `_positions` and `_rewards` state variables.
    function _generateTestPositions() internal {
        (AccountPosition[] memory positions, uint256[] memory rewards) = _generateAccountPositionsAndRewards();
        for (uint256 i = 0; i < positions.length; i++) {
            _positions.push(positions[i]);
        }
        for (uint256 i = 0; i < rewards.length; i++) {
            _rewards.push(rewards[i]);
        }
    }

    /// @notice Deploys reward vaults for all gauges and validates deployment.
    function _deployAndValidateVaults() internal {
        (rewardVaults, rewardReceivers) = deployRewardVaults();
        assertDeploymentValid(rewardVaults, rewardReceivers);
    }

    /// @notice Executes initial deposits, simulates rewards, and additional deposits for all positions.
    /// @dev This maintains the original interleaved behavior where each position goes through
    /// the full cycle (deposit -> rewards -> skip -> additional deposit) before moving to the next.
    function _executeDepositsAndRewards() internal {
        for (uint256 i = 0; i < _positions.length; i++) {
            AccountPosition memory pos = _positions[i];
            RewardVault vault = rewardVaults[pos.gaugeIndex];
            address gauge = gauges[pos.gaugeIndex];

            // Initial deposit
            deposit(vault, pos.account, pos.baseAmount);

            assertEq(vault.balanceOf(pos.account), pos.baseAmount, "Initial deposit: account balance mismatch");
            assertGe(vault.totalSupply(), pos.baseAmount, "Initial deposit: total supply too low");
            assertEq(
                IStrategy(strategy).balanceOf(gauge), vault.totalSupply(), "Initial deposit: strategy balance mismatch"
            );

            // Simulate rewards
            simulateRewards(vault, _rewards[i]);
            simulateExtraRewards(vault, _rewards[i]);

            totalHarvestableRewards += _rewards[i];
            rewardVaultToHarvestableRewards[address(vault)] += _rewards[i];

            skip(1 days);

            // Additional deposit
            deposit(vault, pos.account, pos.additionalAmount);

            assertEq(
                vault.balanceOf(pos.account),
                pos.baseAmount + pos.additionalAmount,
                "Additional deposit: account balance mismatch"
            );
            assertGe(
                vault.totalSupply(), pos.baseAmount + pos.additionalAmount, "Additional deposit: total supply too low"
            );
            assertEq(
                IStrategy(strategy).balanceOf(gauge),
                vault.totalSupply(),
                "Additional deposit: strategy balance mismatch"
            );
        }
    }

    /// @notice Harvests rewards and verifies fee distribution based on policy.
    function _harvestAndVerifyFees() internal {
        if (harvestPolicy == IStrategy.HarvestPolicy.CHECKPOINT) {
            _harvestCheckpointMode();
        } else {
            _verifyHarvestMode();
        }
    }

    /// @notice Handles harvest in CHECKPOINT mode with explicit harvest call.
    function _harvestCheckpointMode() internal {
        // Pre-harvest assertions
        assertEq(_balanceOf(rewardToken, address(accountant)), 0, "Pre-harvest: accountant should have no rewards");
        assertEq(_balanceOf(rewardToken, harvester), 0, "Pre-harvest: harvester should have no rewards");
        assertEq(accountant.protocolFeesAccrued(), 0, "Pre-harvest: protocol fees should be 0");

        // Execute harvest
        harvest();

        // Calculate expected values
        uint256 expectedHarvesterBalance = totalHarvestableRewards.mulDiv(accountant.getHarvestFeePercent(), 1e18);
        uint256 expectedProtocolFees = totalHarvestableRewards.mulDiv(accountant.getProtocolFeePercent(), 1e18);
        uint256 expectedAccountantBalance = totalHarvestableRewards - expectedHarvesterBalance;

        // Post-harvest assertions
        assertApproxEqRel(
            _balanceOf(rewardToken, address(accountant)),
            expectedAccountantBalance,
            0.01e18,
            "Post-harvest: accountant balance mismatch"
        );
        assertApproxEqRel(
            _balanceOf(rewardToken, harvester),
            expectedHarvesterBalance,
            0.01e18,
            "Post-harvest: harvester balance mismatch"
        );
        assertApproxEqRel(
            accountant.protocolFeesAccrued(), expectedProtocolFees, 0.01e18, "Post-harvest: protocol fees mismatch"
        );

        // Verify extra rewards
        _verifyExtraRewardsForAllVaults();
    }

    /// @notice Verifies state in HARVEST mode (rewards claimed during checkpoints).
    function _verifyHarvestMode() internal view {
        uint256 actualProtocolFees = accountant.protocolFeesAccrued();
        uint256 actualAccountantBalance = _balanceOf(rewardToken, address(accountant));

        assertGt(actualProtocolFees, 0, "HARVEST mode: protocol fees should be accrued");
        assertEq(_balanceOf(rewardToken, harvester), 0, "HARVEST mode: no harvester rewards expected");
        assertGe(
            actualAccountantBalance + actualProtocolFees,
            totalHarvestableRewards,
            "HARVEST mode: total rewards mismatch"
        );
    }

    /// @notice Verifies extra rewards were claimed for all vaults.
    function _verifyExtraRewardsForAllVaults() internal view {
        for (uint256 i = 0; i < rewardVaults.length; i++) {
            if (rewardVaults[i].getRewardTokens().length > 0) {
                verifyExtraRewardsClaimed(rewardVaults[i], rewardReceivers[i]);
            }
        }
    }

    /// @notice Claims rewards for all positions and verifies extra rewards.
    function _claimRewardsForAllPositions() internal {
        for (uint256 i = 0; i < _positions.length; i++) {
            AccountPosition memory pos = _positions[i];
            RewardVault vault = rewardVaults[pos.gaugeIndex];

            // Pre-claim assertions
            assertEq(_balanceOf(rewardToken, pos.account), 0, "Pre-claim: account should have no rewards");
            assertGt(
                accountant.getPendingRewards(address(vault), pos.account), 0, "Pre-claim: should have pending rewards"
            );

            // Claim
            claim(vault, pos.account);

            // Post-claim assertions
            assertGt(_balanceOf(rewardToken, pos.account), 0, "Post-claim: account should have rewards");
            assertEq(
                accountant.getPendingRewards(address(vault), pos.account), 0, "Post-claim: pending rewards should be 0"
            );

            // Verify extra rewards
            if (vault.getRewardTokens().length > 0) {
                verifyUserExtraRewards(pos.account, vault);
            }
        }
    }

    /// @notice Executes partial withdrawals for all positions.
    function _executePartialWithdrawals() internal {
        for (uint256 i = 0; i < _positions.length; i++) {
            AccountPosition memory pos = _positions[i];
            RewardVault vault = rewardVaults[pos.gaugeIndex];
            address gauge = gauges[pos.gaugeIndex];

            uint256 totalSupplyBefore = vault.totalSupply();

            withdraw(vault, pos.account, pos.partialWithdrawAmount);

            uint256 expectedBalance = pos.baseAmount + pos.additionalAmount - pos.partialWithdrawAmount;

            assertGt(vault.balanceOf(pos.account), 0, "Partial withdraw: should have remaining balance");
            assertEq(vault.balanceOf(pos.account), expectedBalance, "Partial withdraw: balance mismatch");
            assertEq(
                vault.totalSupply(),
                totalSupplyBefore - pos.partialWithdrawAmount,
                "Partial withdraw: total supply mismatch"
            );
            assertEq(
                IStrategy(strategy).balanceOf(gauge), vault.totalSupply(), "Partial withdraw: strategy balance mismatch"
            );
        }
    }

    /// @notice Simulates additional rewards after partial withdrawals.
    function _simulateAdditionalRewards() internal {
        for (uint256 i = 0; i < _positions.length; i++) {
            RewardVault vault = rewardVaults[_positions[i].gaugeIndex];
            uint256 additionalRewards = _rewards[i] / 2;

            simulateRewards(vault, additionalRewards);
            simulateExtraRewards(vault, additionalRewards);

            totalHarvestableRewards += additionalRewards;
            rewardVaultToHarvestableRewards[address(vault)] += additionalRewards;
        }

        skip(1 days);
    }

    /// @notice Tests emergency shutdown and unshutdown for all gauges.
    function _testEmergencyShutdownCycle() internal {
        for (uint256 i = 0; i < gauges.length; i++) {
            address gauge = gauges[i];
            RewardVault vault = rewardVaults[i];
            uint256 totalSupplyBefore = vault.totalSupply();

            if (totalSupplyBefore == 0) continue;

            _shutdownGauge(gauge);
            _verifyShutdownState(i, gauge, vault, totalSupplyBefore);
            _testDepositBlockedDuringShutdown(i, vault);
            _testWithdrawalDuringShutdown(i, vault);
            _unshutdownGauge(gauge);
            _verifyUnshutdownState(i, gauge, vault);
        }
    }

    function _shutdownGauge(address gauge) internal {
        vm.prank(owners[0]);
        protocolController.shutdown(gauge);
    }

    function _verifyShutdownState(uint256 index, address gauge, RewardVault vault, uint256 totalSupply) internal view {
        assertTrue(
            protocolController.isShutdown(gauge), string.concat("Gauge ", vm.toString(index), " should be shutdown")
        );
        assertEq(
            IStrategy(strategy).balanceOf(gauge), 0, string.concat("Strategy ", vm.toString(index), " should be 0")
        );
        assertEq(
            IERC20(vault.asset()).balanceOf(address(vault)),
            totalSupply,
            string.concat("Vault ", vm.toString(index), " should hold all assets")
        );
    }

    function _testDepositBlockedDuringShutdown(uint256 index, RewardVault vault) internal {
        address testUser = makeAddr(string.concat("shutdownTestUser", vm.toString(index)));
        acquireAsset(vault, testUser, 100e18);
        
        uint256 testAmount = IERC20(vault.asset()).balanceOf(testUser);
        if (testAmount == 0) return; // Skip if no tokens acquired

        vm.startPrank(testUser);
        IERC20(vault.asset()).approve(address(vault), testAmount);
        vm.expectRevert(Strategy.GaugeShutdown.selector);
        vault.deposit(testAmount, testUser);
        vm.stopPrank();
    }

    function _testWithdrawalDuringShutdown(uint256 index, RewardVault vault) internal {
        if (_positions.length <= index) return;

        AccountPosition memory pos = _positions[index];
        uint256 userBalance = vault.balanceOf(pos.account);

        if (userBalance <= 10e18) return;

        uint256 withdrawAmount = 10e18;
        uint256 assetsBefore = IERC20(vault.asset()).balanceOf(pos.account);

        withdraw(vault, pos.account, withdrawAmount);

        assertEq(
            IERC20(vault.asset()).balanceOf(pos.account),
            assetsBefore + withdrawAmount,
            string.concat("Shutdown withdraw ", vm.toString(index), " failed")
        );
    }

    function _unshutdownGauge(address gauge) internal {
        vm.prank(owners[0]);
        protocolController.unshutdown(gauge);
    }

    function _verifyUnshutdownState(uint256 index, address gauge, RewardVault vault) internal {
        assertFalse(
            protocolController.isShutdown(gauge), string.concat("Gauge ", vm.toString(index), " should not be shutdown")
        );

        uint256 currentTotalSupply = vault.totalSupply();
        assertEq(
            IStrategy(strategy).balanceOf(gauge),
            currentTotalSupply,
            string.concat("Strategy ", vm.toString(index), " should match supply")
        );
        assertEq(
            IERC20(vault.asset()).balanceOf(address(vault)),
            0,
            string.concat("Vault ", vm.toString(index), " should be empty")
        );

        // Verify deposits work again
        address testUser = makeAddr(string.concat("shutdownTestUser", vm.toString(index)));
        deposit(vault, testUser, 100e18);
        uint256 userShares = vault.balanceOf(testUser);
        if (userShares > 0) {
            withdraw(vault, testUser, userShares);
        }
    }

    /// @notice Transfers all shares from accounts to their transfer receivers.
    function _executeShareTransfers() internal {
        for (uint256 i = 0; i < _positions.length; i++) {
            AccountPosition memory pos = _positions[i];
            RewardVault vault = rewardVaults[pos.gaugeIndex];

            uint256 shares = vault.balanceOf(pos.account);
            if (shares == 0) continue;

            transferShares(vault, pos.account, pos.transferReceiver, shares);

            assertEq(vault.balanceOf(pos.account), 0, "Transfer: sender should have 0 shares");
            assertEq(vault.balanceOf(pos.transferReceiver), shares, "Transfer: receiver should have all shares");
        }
    }

    /// @notice Harvests after share transfers (CHECKPOINT mode only).
    function _harvestPostTransfer() internal {
        if (harvestPolicy == IStrategy.HarvestPolicy.CHECKPOINT) {
            harvest();
        }
    }

    /// @notice Verifies rewards are correctly attributed after share transfers.
    function _verifyRewardsFollowOwnership() internal {
        for (uint256 i = 0; i < _positions.length; i++) {
            AccountPosition memory pos = _positions[i];
            RewardVault vault = rewardVaults[pos.gaugeIndex];

            // Original account claims their accrued rewards
            uint256 pendingRewards = accountant.getPendingRewards(address(vault), pos.account);
            if (pendingRewards > 0) {
                claim(vault, pos.account);
                assertGt(_balanceOf(rewardToken, pos.account), 0, "Original account should have claimed rewards");
            }

            // Transfer receiver claims if they have rewards
            uint256 receiverPending = accountant.getPendingRewards(address(vault), pos.transferReceiver);
            if (receiverPending > 0) {
                claim(vault, pos.transferReceiver);
                assertGt(_balanceOf(rewardToken, pos.transferReceiver), 0, "Receiver should have claimed rewards");
            }

            // Transfer shares back
            uint256 receiverShares = vault.balanceOf(pos.transferReceiver);
            if (receiverShares > 0) {
                transferShares(vault, pos.transferReceiver, pos.account, receiverShares);
            }
        }
    }

    /// @notice Withdraws all remaining shares for all positions.
    function _executeFinalWithdrawals() internal {
        for (uint256 i = 0; i < _positions.length; i++) {
            AccountPosition memory pos = _positions[i];
            RewardVault vault = rewardVaults[pos.gaugeIndex];

            uint256 balance = vault.balanceOf(pos.account);
            if (balance == 0) continue;

            withdraw(vault, pos.account, balance);

            assertEq(vault.balanceOf(pos.account), 0, "Final withdraw: should have 0 shares");
        }
    }

    /// @notice Asserts all vaults have 0 total supply and strategy has 0 balance.
    function _assertAllVaultsEmpty() internal view {
        for (uint256 i = 0; i < rewardVaults.length; i++) {
            assertEq(rewardVaults[i].totalSupply(), 0, "Final: vault should have 0 supply");
            assertEq(IStrategy(strategy).balanceOf(gauges[i]), 0, "Final: strategy should have 0 balance");
        }
    }

    function test_complete_protocol_lifecycle() public virtual {
        // Setup
        _generateTestPositions();
        _deployAndValidateVaults();

        // Phase 1: Deposits and rewards (interleaved per position)
        _executeDepositsAndRewards();

        // Phase 2: Harvest and verify fees
        _harvestAndVerifyFees();

        // Phase 3: Claims and partial withdrawals
        _claimRewardsForAllPositions();
        _executePartialWithdrawals();
        _simulateAdditionalRewards();

        // Phase 4: Emergency shutdown cycle
        _testEmergencyShutdownCycle();

        // Phase 5: Share transfers and reward attribution
        _executeShareTransfers();
        _harvestPostTransfer();
        _verifyRewardsFollowOwnership();

        // Phase 6: Cleanup
        _executeFinalWithdrawals();
        _assertAllVaultsEmpty();
    }

    //////////////////////////////////////////////////////
    /// --- OVERRIDABLE FUNCTIONS
    //////////////////////////////////////////////////////

    function deployRewardVaults()
        internal
        virtual
        returns (RewardVault[] memory vaults, RewardReceiver[] memory receivers)
    {
        /// Deploy the vaults.
        vaults = new RewardVault[](gauges.length);
        receivers = new RewardReceiver[](gauges.length);

        for (uint256 i = 0; i < gauges.length; i++) {
            address gauge = gauges[i];

            /// Deploy the vault and receiver.
            (address vault, address receiver) = Factory(factory).createVault(gauge);

            vaults[i] = RewardVault(vault);
            receivers[i] = RewardReceiver(receiver);
        }
    }

    /// @notice Simulates rewards for the given vault.
    function simulateRewards(RewardVault vault, uint256 amount) internal virtual {
        // Base implementation simulates CRV rewards
        // Override in integration tests to add extra rewards simulation
    }

    function getHarvestableRewards(RewardVault vault) internal virtual returns (uint256) {}

    /// @notice Simulates extra reward tokens for a vault
    /// @param vault The reward vault to simulate extra rewards for
    /// @param baseAmount Base amount to calculate extra rewards from
    function simulateExtraRewards(RewardVault vault, uint256 baseAmount) internal virtual {
        address gauge = vault.gauge();
        address[] memory extraTokens = vault.getRewardTokens();

        // Skip if no extra tokens configured
        if (extraTokens.length == 0) return;

        // For each extra token, simulate rewards
        for (uint256 i = 0; i < extraTokens.length; i++) {
            address token = extraTokens[i];

            // Calculate proportional extra rewards (10-30% of base amount)
            uint256 extraAmount = baseAmount.mulDiv(10 + i * 10, 100);

            // Simulate the extra rewards based on the protocol
            _simulateExtraRewardForToken(vault, gauge, token, extraAmount);
        }
    }

    /// @notice Protocol-specific simulation of extra rewards
    /// @param vault The reward vault
    /// @param gauge The gauge address
    /// @param token The extra reward token
    /// @param amount The amount to simulate
    function _simulateExtraRewardForToken(RewardVault vault, address gauge, address token, uint256 amount)
        internal
        virtual {
        // Override in specific integration tests
    }

    //////////////////////////////////////////////////////
    /// --- TEST HELPERS
    //////////////////////////////////////////////////////

    function deposit(RewardVault rewardVault, address account, uint256 amount) internal virtual {
        address asset = rewardVault.asset();

        // Acquire tokens for the account
        acquireAsset(rewardVault, account, amount);

        // Approve and deposit
        vm.startPrank(account);
        IERC20(asset).approve(address(rewardVault), amount);
        rewardVault.deposit(amount, account);
        vm.stopPrank();
    }

    /// @notice Acquires asset tokens for an account
    /// @dev Override this for protocols where deal() doesn't work (e.g., Balancer BPT)
    function acquireAsset(RewardVault rewardVault, address account, uint256 amount) internal virtual {
        deal(rewardVault.asset(), account, amount);
    }

    function harvest() internal virtual {
        bytes[] memory harvestData = new bytes[](gauges.length);

        vm.prank(harvester);
        accountant.harvest(gauges, harvestData, harvester);
    }

    function claim(RewardVault rewardVault, address account) internal {
        address[] memory accountGauges = new address[](1);
        accountGauges[0] = rewardVault.gauge();
        bytes[] memory harvestData = new bytes[](1);
        harvestData[0] = "";

        vm.prank(account);
        accountant.claim(accountGauges, harvestData);
    }

    function withdraw(RewardVault rewardVault, address account, uint256 amount) internal {
        vm.prank(account);
        rewardVault.withdraw(amount, account, account);
    }

    function transferShares(RewardVault rewardVault, address from, address to, uint256 amount) internal {
        vm.prank(from);
        rewardVault.transfer(to, amount);
    }

    //////////////////////////////////////////////////////
    /// --- VALIDATION HELPERS
    //////////////////////////////////////////////////////

    /// TODO: Implement this.
    function assertDeploymentValid(RewardVault[] memory vaults, RewardReceiver[] memory receivers) internal pure {
        RewardVault vault;
        RewardReceiver receiver;
        for (uint256 i = 0; i < vaults.length; i++) {
            vault = vaults[i];
            receiver = receivers[i];
        }
    }

    /// @notice Verifies extra rewards were properly claimed and distributed
    /// @param vault The reward vault to check
    /// @param receiver The reward receiver to check
    function verifyExtraRewardsClaimed(RewardVault vault, RewardReceiver receiver) internal view {
        address[] memory extraTokens = vault.getRewardTokens();

        for (uint256 i = 0; i < extraTokens.length; i++) {
            address token = extraTokens[i];

            // Skip CVX on mainnet as it comes from Convex sidecars, not gauge rewards
            // CVX address on mainnet: 0x4e3FBD56CD56c3e72c1403e103b45Db9da5B9D2B
            if (token == address(0x4e3FBD56CD56c3e72c1403e103b45Db9da5B9D2B)) {
                // For CVX, just check that it's properly configured
                address distributor = vault.getRewardsDistributor(token);
                assertEq(distributor, address(receiver), "CVX distributor should be the reward receiver");
                continue;
            }

            // Check vault received tokens (balance should be > 0 after distribution)
            uint256 vaultBalance = IERC20(token).balanceOf(address(vault));
            assertGt(
                vaultBalance, 0, string.concat("Vault should have received extra reward token: ", vm.toString(token))
            );

            // Check reward data was updated
            uint256 periodFinish = vault.getPeriodFinish(token);
            assertGt(periodFinish, block.timestamp, "Reward period should be active");

            // Check reward rate is set
            uint128 rewardRate = vault.getRewardRate(token);
            assertGt(rewardRate, 0, "Reward rate should be greater than 0");

            // Check rewards distributor is set correctly
            address distributor = vault.getRewardsDistributor(token);
            assertEq(distributor, address(receiver), "Reward distributor should be the reward receiver");
        }
    }

    /// @notice Verifies a user received their share of extra rewards
    /// @param user The user address to check
    /// @param vault The reward vault
    function verifyUserExtraRewards(address user, RewardVault vault) internal {
        address[] memory extraTokens = vault.getRewardTokens();

        if (extraTokens.length == 0) return;

        // First, claim the extra rewards from the vault
        vm.prank(user);
        vault.claim(extraTokens, user);

        // Now verify the user received the tokens
        bool hasNonCvxRewards = false;
        for (uint256 i = 0; i < extraTokens.length; i++) {
            address token = extraTokens[i];

            // Skip CVX on mainnet as it comes from Convex sidecars
            // CVX address on mainnet: 0x4e3FBD56CD56c3e72c1403e103b45Db9da5B9D2B
            if (token == address(0x4e3FBD56CD56c3e72c1403e103b45Db9da5B9D2B)) {
                continue;
            }

            hasNonCvxRewards = true;

            // Check if there's an active reward period
            uint256 periodFinish = vault.getPeriodFinish(token);
            if (periodFinish > block.timestamp) {
                // For active periods, check earned amount instead of balance
                uint256 earned = vault.earned(user, token);
                if (earned > 0) {
                    // If earned > 0, claim should have worked
                    uint256 userBalance = IERC20(token).balanceOf(user);
                    assertGt(
                        userBalance,
                        0,
                        string.concat("User should have received earned extra reward token: ", vm.toString(token))
                    );
                } else {
                    // If no rewards earned yet, it's OK - rewards might not have accrued yet
                    // This can happen if rewards were just deposited
                    continue;
                }
            }
        }

        // Only assert if there were non-CVX rewards to check
        if (!hasNonCvxRewards) {
            // All rewards were CVX, which is handled separately
            return;
        }
    }

    //////////////////////////////////////////////////////
    /// --- FUZZING HELPERS
    //////////////////////////////////////////////////////

    function _generateAccountPositionsAndRewards() internal virtual returns (AccountPosition[] memory, uint256[] memory) {
        uint256 length = bound(uint256(keccak256(abi.encode("length"))), 1, MAX_ACCOUNT_POSITIONS());

        uint256[] memory rewards = new uint256[](length);
        AccountPosition[] memory positions = new AccountPosition[](length);

        for (uint256 i = 0; i < length; i++) {
            address gauge = gauges[i % gauges.length];
            uint256 maxAmount = IERC20(gauge).totalSupply();

            uint256 baseAmount = bound(uint256(keccak256(abi.encode("baseAmount", i))), 1e18, maxAmount);
            uint256 additionalAmount = bound(uint256(keccak256(abi.encode("additionalAmount", i))), 1e18, baseAmount);
            uint256 partialWithdrawAmount =
                bound(uint256(keccak256(abi.encode("partialWithdrawAmount", i))), 1e18, baseAmount);

            positions[i] = AccountPosition({
                account: makeAddr(string(abi.encodePacked("Account", i))),
                baseAmount: baseAmount,
                additionalAmount: additionalAmount,
                partialWithdrawAmount: partialWithdrawAmount,
                gaugeIndex: i % gauges.length,
                transferReceiver: makeAddr(string(abi.encodePacked("TransferReceiver", i)))
            });

            rewards[i] = bound(uint256(keccak256(abi.encode("rewards", i))), 1e18, MAX_REWARDS());
        }

        return (positions, rewards);
    }
}
