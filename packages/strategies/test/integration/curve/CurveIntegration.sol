// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {SafeLibrary} from "test/utils/SafeLibrary.sol";
import {IStrategy} from "@interfaces/stake-dao/IStrategyV2.sol";
import {CurveFactory} from "src/integrations/curve/CurveFactory.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";
import {CurveStrategy} from "src/integrations/curve/CurveStrategy.sol";
import {ConvexSidecar} from "src/integrations/curve/ConvexSidecar.sol";
import {OnlyBoostAllocator} from "src/integrations/curve/OnlyBoostAllocator.sol";
import {ConvexSidecarFactory} from "src/integrations/curve/ConvexSidecarFactory.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import "test/integration/BaseIntegrationTest.sol";

/// @title CurveIntegration - L2 Curve Integration Test
/// @notice Integration test for Curve protocol on L2 with Convex.
abstract contract CurveIntegration is BaseIntegrationTest {
    using Math for uint256;

    /// @notice Base configuration for the test.
    struct BaseConfig {
        string chain;
        bytes4 protocolId;
        uint256 blockNumber;
        address locker;
        address rewardToken;
        IStrategy.HarvestPolicy harvestPolicy;
        address minter;
        address boostProvider;
        address oldStrategy;
        address gaugeController;
        address veCrv;
    }

    /// @notice Convex-specific configuration.
    struct ConvexConfig {
        bool isOnlyBoost;
        address cvx;
        address convexBoostHolder;
        address booster;
    }

    /// @notice Combined configuration for the test.
    struct Config {
        BaseConfig base;
        ConvexConfig convex;
    }

    /// @notice The configuration for the test.
    Config public config;

    constructor(Config memory _config) {
        config = _config;
    }

    function setUp()
        public
        virtual
        doSetup(
            config.base.chain,
            config.base.blockNumber,
            config.base.rewardToken,
            config.base.locker,
            config.base.protocolId,
            config.base.harvestPolicy
        )
    {
        /// 1. Get the gauges.
        gauges = getGauges();

        /// 2. Deploy the Curve Strategy contract.
        strategy = address(
            new CurveStrategy({
                _registry: address(protocolController),
                _accountant: address(accountant),
                _locker: config.base.locker,
                _gateway: address(gateway),
                _minter: config.base.minter
            })
        );

        /// 3. Check if the strategy is only boost.
        if (config.convex.isOnlyBoost) {
            /// 3a. Deploy the Convex Sidecar implementation.
            sidecarImplementation = address(
                new ConvexSidecar({
                    _accountant: address(accountant),
                    _protocolController: address(protocolController),
                    _cvx: config.convex.cvx,
                    _booster: config.convex.booster
                })
            );

            /// 3b. Deploy the Convex Sidecar factory.
            sidecarFactory = address(
                new ConvexSidecarFactory({
                    _implementation: address(sidecarImplementation),
                    _protocolController: address(protocolController),
                    _booster: config.convex.booster
                })
            );

            /// 3c. Deploy the OnlyBoostAllocator contract.
            allocator = Allocator(
                address(
                    new OnlyBoostAllocator({
                        _locker: config.base.locker,
                        _gateway: address(gateway),
                        _protocolController: address(protocolController),
                        _sidecarFactory: sidecarFactory,
                        _boostProvider: config.base.boostProvider,
                        _sidecarBoostHolder: config.convex.convexBoostHolder,
                        _protocolId: config.base.protocolId,
                        _veCrv: config.base.veCrv,
                        _gaugeController: config.base.gaugeController
                    })
                )
            );
        }

        CurveFactory.ConstructorParams memory params = CurveFactory.ConstructorParams({
            gaugeController: config.base.gaugeController,
            cvx: config.convex.cvx,
            oldStrategy: config.base.oldStrategy,
            booster: config.convex.booster,
            protocolController: address(protocolController),
            accountant: address(accountant),
            vaultImplementation: address(rewardVaultImplementation),
            rewardReceiverImplementation: address(rewardReceiverImplementation),
            rewardReceiverMigrationModule: address(0),
            rewardRouter: address(0),
            locker: config.base.locker,
            gateway: address(gateway),
            convexSidecarFactory: sidecarFactory,
            registrar: address(registrar)
        });

        factory = address(new CurveFactory(params));

        /// 4. Ensure manual overrides can be configured through the allocator.
        protocolController.setPermission(
            address(allocator), address(this), OnlyBoostAllocator.setGaugeWeights.selector, true
        );
        protocolController.setPermission(
            address(allocator), address(this), OnlyBoostAllocator.clearGaugeWeights.selector, true
        );

        _clearLockerBalances();
        _allowMint();
    }

    function test_manual_weight_override_allocation() public {
        if (address(allocator) == address(0)) return;

        if (sidecarFactory == address(0)) return;

        /// 1. Retrieve or deploy vaults for gauges under test.
        RewardVault vault = _ensureRewardVault();
        address gauge = vault.gauge();
        address sidecar = ConvexSidecarFactory(sidecarFactory).getSidecar(gauge);
        assertTrue(sidecar != address(0), "Sidecar should be deployed");

        uint256 lockerWeight = 0.6e18;
        OnlyBoostAllocator boostAllocator = OnlyBoostAllocator(address(allocator));
        boostAllocator.setGaugeWeights(gauge, lockerWeight);

        address user = makeAddr("manual-weight-user");
        uint256 amount = 1_000e18;

        /// 3. Snapshot balances prior to the deposit.
        (uint256 lockerInitial, uint256 sidecarInitial) = _currentBalances(gauge, sidecar);

        /// 4. Deposit into the vault and verify the split matches the override.
        (uint256 lockerAfter, uint256 sidecarAfter) =
            _depositAndCheck(vault, user, amount, lockerWeight, gauge, sidecar, lockerInitial, sidecarInitial);

        /// 5. Withdraw part of the position and confirm the release follows the ratio.
        uint256 withdrawAmount = amount / 4;
        (lockerAfter, sidecarAfter) =
            _withdrawAndCheck(vault, user, withdrawAmount, lockerWeight, gauge, sidecar, lockerAfter, sidecarAfter);

        /// 6. Exit the remaining position to leave gauges in a clean state.
        uint256 remaining = vault.balanceOf(user);
        _withdrawAllAndCheck(vault, user, remaining, gauge, sidecar, lockerInitial, sidecarInitial);

        /// 7. Clear manual weights to avoid impacting other scenarios.
        boostAllocator.clearGaugeWeights(gauge);
    }

    function _currentBalances(address gauge, address sidecar)
        internal
        view
        returns (uint256 lockerBalance, uint256 sidecarBalance)
    {
        lockerBalance = ILiquidityGauge(gauge).balanceOf(config.base.locker);
        sidecarBalance = ConvexSidecar(sidecar).balanceOf();
    }

    function _depositAndCheck(
        RewardVault vault,
        address user,
        uint256 amount,
        uint256 lockerWeight,
        address gauge,
        address sidecar,
        uint256 lockerBefore,
        uint256 sidecarBefore
    ) internal returns (uint256 lockerAfter, uint256 sidecarAfter) {
        deposit(vault, user, amount);
        (lockerAfter, sidecarAfter) = _currentBalances(gauge, sidecar);

        uint256 expectedLocker = amount.mulDiv(lockerWeight, 1e18);
        uint256 expectedSidecar = amount - expectedLocker;

        assertApproxEqAbs(lockerAfter - lockerBefore, expectedLocker, 10, "Locker allocation mismatch");
        assertApproxEqAbs(sidecarAfter - sidecarBefore, expectedSidecar, 10, "Sidecar allocation mismatch");
    }

    function _withdrawAndCheck(
        RewardVault vault,
        address user,
        uint256 amount,
        uint256 lockerWeight,
        address gauge,
        address sidecar,
        uint256 lockerBefore,
        uint256 sidecarBefore
    ) internal returns (uint256 lockerAfter, uint256 sidecarAfter) {
        withdraw(vault, user, amount);
        (lockerAfter, sidecarAfter) = _currentBalances(gauge, sidecar);

        uint256 expectedLockerRelease = amount.mulDiv(lockerWeight, 1e18);
        uint256 expectedSidecarRelease = amount - expectedLockerRelease;

        assertApproxEqAbs(lockerBefore - lockerAfter, expectedLockerRelease, 10, "Locker withdrawal mismatch");
        assertApproxEqAbs(sidecarBefore - sidecarAfter, expectedSidecarRelease, 10, "Sidecar withdrawal mismatch");
    }

    function _withdrawAllAndCheck(
        RewardVault vault,
        address user,
        uint256 amount,
        address gauge,
        address sidecar,
        uint256 lockerBaseline,
        uint256 sidecarBaseline
    ) internal {
        withdraw(vault, user, amount);
        (uint256 lockerAfter, uint256 sidecarAfter) = _currentBalances(gauge, sidecar);

        assertApproxEqAbs(lockerAfter, lockerBaseline, 10, "Locker balance should return to baseline");
        assertApproxEqAbs(sidecarAfter, sidecarBaseline, 10, "Sidecar balance should return to baseline");
    }

    function _ensureRewardVault() internal returns (RewardVault vault) {
        if (rewardVaults.length == 0) {
            _populateRewardContracts();
        }
        vault = rewardVaults[0];
    }

    function _populateRewardContracts() private {
        delete rewardVaults;
        delete rewardReceivers;

        bool allExisting = true;
        for (uint256 i; i < gauges.length; i++) {
            address gauge = gauges[i];
            address vaultAddr = protocolController.vault(gauge);
            if (vaultAddr == address(0)) {
                allExisting = false;
                break;
            }

            rewardVaults.push(RewardVault(vaultAddr));
            rewardReceivers.push(RewardReceiver(protocolController.rewardReceiver(gauge)));
        }

        if (allExisting && rewardVaults.length != 0) {
            return;
        }

        delete rewardVaults;
        delete rewardReceivers;

        (RewardVault[] memory deployedVaults, RewardReceiver[] memory deployedReceivers) = deployRewardVaults();
        for (uint256 i; i < deployedVaults.length; i++) {
            rewardVaults.push(deployedVaults[i]);
            rewardReceivers.push(deployedReceivers[i]);
        }
    }

    function _clearLockerBalances() internal {
        for (uint256 i = 0; i < gauges.length; i++) {
            uint256 balance = ILiquidityGauge(gauges[i]).balanceOf(config.base.locker);
            if (balance == 0) continue;

            address lpToken = ILiquidityGauge(gauges[i]).lp_token();
            bytes memory signatures = abi.encodePacked(uint256(uint160(admin)), uint8(0), uint256(1));

            // Withdraw from gauge
            bytes memory data = abi.encodeWithSignature("withdraw(uint256)", balance);
            SafeLibrary.execOnLocker(payable(gateway), config.base.locker, gauges[i], data, signatures);

            // Transfer to burn address
            data = abi.encodeWithSignature("transfer(address,uint256)", burnAddress, balance);
            SafeLibrary.execOnLocker(payable(gateway), config.base.locker, lpToken, data, signatures);
        }
    }

    function _allowMint() internal {
        /// Build signatures
        bytes memory signatures = abi.encodePacked(uint256(uint160(admin)), uint8(0), uint256(1));
        /// Build data
        bytes memory data = abi.encodeWithSignature("toggle_approve_mint(address)", strategy);
        /// Execute transaction
        SafeLibrary.execOnLocker(payable(gateway), config.base.locker, config.base.minter, data, signatures);
    }
}
