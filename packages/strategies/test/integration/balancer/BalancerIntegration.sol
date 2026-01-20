// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "test/integration/BaseIntegrationTest.sol";

import {BalancerStrategy} from "src/integrations/balancer/BalancerStrategy.sol";
import {BalancerFactory} from "src/integrations/balancer/BalancerFactory.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";
import {SafeLibrary} from "test/utils/SafeLibrary.sol";
import {AuraSidecar} from "src/integrations/balancer/AuraSidecar.sol";
import {AuraSidecarFactory} from "src/integrations/balancer/AuraSidecarFactory.sol";
import {OnlyBoostAllocator} from "src/integrations/curve/OnlyBoostAllocator.sol";
import {IAuraBooster} from "@interfaces/aura/IAuraBooster.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

/// @notice Base contract for Balancer integration tests
abstract contract BalancerIntegration is BaseIntegrationTest {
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

    /// @notice Aura-specific configuration.
    struct AuraConfig {
        bool enabled;
        address aura;
        address auraBoostHolder;
        address booster;
    }

    /// @notice Combined configuration for the test.
    struct Config {
        BaseConfig base;
        AuraConfig aura;
    }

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

        /// 2. Deploy the Balancer Strategy contract.
        strategy = address(
            new BalancerStrategy({
                _registry: address(protocolController),
                _accountant: address(accountant),
                _locker: config.base.locker,
                _gateway: address(gateway),
                _minter: config.base.minter
            })
        );

        /// 3. Check if Aura sidecar is enabled.
        if (config.aura.enabled) {
            /// 3a. Deploy the Aura Sidecar implementation.
            sidecarImplementation = address(
                new AuraSidecar({
                    _accountant: address(accountant),
                    _protocolController: address(protocolController),
                    _aura: config.aura.aura,
                    _booster: config.aura.booster
                })
            );

            /// 3b. Deploy the Aura Sidecar factory.
            sidecarFactory = address(
                new AuraSidecarFactory({
                    _implementation: address(sidecarImplementation),
                    _protocolController: address(protocolController),
                    _booster: config.aura.booster
                })
            );

            /// 3c. Deploy the OnlyBoostAllocator contract.
            allocator = new OnlyBoostAllocator({
                _locker: config.base.locker,
                _gateway: address(gateway),
                _protocolController: address(protocolController),
                _sidecarFactory: sidecarFactory,
                _boostProvider: config.base.boostProvider,
                _sidecarBoostHolder: config.aura.auraBoostHolder,
                _protocolId: config.base.protocolId,
                _veCrv: config.base.veCrv,
                _gaugeController: config.base.gaugeController
            });
        }

        /// 4. Deploy the Balancer Factory.
        BalancerFactory.ConstructorParams memory params = BalancerFactory.ConstructorParams({
            gaugeController: config.base.gaugeController,
            aura: config.aura.aura,
            auraBooster: config.aura.booster,
            protocolController: address(protocolController),
            accountant: address(accountant),
            vaultImplementation: address(rewardVaultImplementation),
            rewardReceiverImplementation: address(rewardReceiverImplementation),
            rewardReceiverMigrationModule: address(0),
            rewardRouter: address(0),
            locker: config.base.locker,
            gateway: address(gateway),
            auraSidecarFactory: sidecarFactory,
            registrar: address(registrar)
        });

        factory = address(new BalancerFactory(params));

        /// 5. Ensure manual overrides can be configured through the allocator.
        if (address(allocator) != address(0)) {
            protocolController.setPermission(
                address(allocator), address(this), OnlyBoostAllocator.setGaugeWeights.selector, true
            );
            protocolController.setPermission(
                address(allocator), address(this), OnlyBoostAllocator.clearGaugeWeights.selector, true
            );
        }

        /// 6. Clear existing locker balances and allow minting.
        _clearLockerBalances();
        _allowMint();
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
        bytes memory signatures = abi.encodePacked(uint256(uint160(admin)), uint8(0), uint256(1));
        bytes memory data = abi.encodeWithSignature("toggle_approve_mint(address)", strategy);
        SafeLibrary.execOnLocker(payable(gateway), config.base.locker, config.base.minter, data, signatures);
    }

    //////////////////////////////////////////////////////
    // --- SIDECAR ALLOCATION TEST
    //////////////////////////////////////////////////////

    function test_manual_weight_override_allocation() public {
        if (address(allocator) == address(0)) return;
        if (sidecarFactory == address(0)) return;

        /// 1. Retrieve or deploy vaults for gauges under test.
        RewardVault vault = _ensureRewardVault();
        address gauge = vault.gauge();
        address sidecar = AuraSidecarFactory(sidecarFactory).getSidecar(gauge);
        assertTrue(sidecar != address(0), "Sidecar should be deployed");

        uint256 lockerWeight = 0.6e18;
        OnlyBoostAllocator boostAllocator = OnlyBoostAllocator(address(allocator));
        boostAllocator.setGaugeWeights(gauge, lockerWeight);

        address user = makeAddr("manual-weight-user");
        uint256 amount = 1_000e18;

        /// 2. Snapshot balances prior to the deposit.
        (uint256 lockerInitial, uint256 sidecarInitial) = _currentBalances(gauge, sidecar);

        /// 3. Deposit into the vault and verify the split matches the override.
        (uint256 lockerAfter, uint256 sidecarAfter) =
            _depositAndCheck(vault, user, amount, lockerWeight, gauge, sidecar, lockerInitial, sidecarInitial);

        /// 4. Withdraw part of the position and confirm the release follows the ratio.
        uint256 withdrawAmount = amount / 4;
        (lockerAfter, sidecarAfter) =
            _withdrawAndCheck(vault, user, withdrawAmount, lockerWeight, gauge, sidecar, lockerAfter, sidecarAfter);

        /// 5. Exit the remaining position to leave gauges in a clean state.
        uint256 remaining = vault.balanceOf(user);
        _withdrawAllAndCheck(vault, user, remaining, gauge, sidecar, lockerInitial, sidecarInitial);

        /// 6. Clear manual weights to avoid impacting other scenarios.
        boostAllocator.clearGaugeWeights(gauge);
    }

    function _currentBalances(address gauge, address sidecar)
        internal
        view
        returns (uint256 lockerBalance, uint256 sidecarBalance)
    {
        lockerBalance = ILiquidityGauge(gauge).balanceOf(config.base.locker);
        sidecarBalance = AuraSidecar(sidecar).balanceOf();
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
}
