// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "script/BaseDeploy.sol";
import {RewardReceiver} from "src/RewardReceiver.sol";
import {BalancerFactory} from "src/integrations/balancer/BalancerFactory.sol";
import {BalancerStrategy} from "src/integrations/balancer/BalancerStrategy.sol";
import {AuraSidecar} from "src/integrations/balancer/AuraSidecar.sol";
import {AuraSidecarFactory} from "src/integrations/balancer/AuraSidecarFactory.sol";
import {OnlyBoostAllocator} from "src/integrations/curve/OnlyBoostAllocator.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {OwnerManager} from "@safe/contracts/base/OwnerManager.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";
import {SafeLibrary} from "test/utils/SafeLibrary.sol";

import {BalancerFactoryL2} from "src/integrations/balancer/L2/BalancerFactoryL2.sol";
import {BalancerStrategyL2} from "src/integrations/balancer/L2/BalancerStrategyL2.sol";
import {AuraSidecarL2} from "src/integrations/balancer/L2/AuraSidecarL2.sol";
import {AuraSidecarFactoryL2} from "src/integrations/balancer/L2/AuraSidecarFactoryL2.sol";
import {OnlyBoostAllocatorL2V2} from "src/integrations/balancer/L2/OnlyBoostAllocatorL2V2.sol";
import {BalancerBoostProviderAdapter} from "src/integrations/balancer/L2/BalancerBoostProviderAdapter.sol";
import {RewardReceiverL2} from "src/RewardReceiverL2.sol";

/// @title BaseBalancerDeploy - Base deployment script for Balancer protocol on any chain with Aura.
abstract contract BaseBalancerDeploy is BaseDeploy {
    bytes4 internal constant PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    /// @notice Base configuration for Balancer deployment.
    struct BaseConfig {
        string chain;
        address locker;
        address rewardToken;
        IStrategy.HarvestPolicy harvestPolicy;
        address minter;
        address oldStrategy;
        address gaugeController;
    }

    /// @notice Aura-specific configuration.
    struct AuraConfig {
        address aura;
        address booster;
        address boostProvider;
        address auraBoostHolder;
    }

    /// @notice Shared infrastructure addresses (reused from Curve deployment).
    struct SharedConfig {
        address protocolController;
        address rewardReceiverImplementation;
        address registrar;
    }

    /// @notice Combined configuration.
    struct Config {
        BaseConfig base;
        AuraConfig aura;
        SharedConfig shared;
    }

    /// @notice The configuration for deployment.
    Config public config;

    constructor(Config memory _config) {
        config = _config;
    }

    function run()
        public
        virtual
        doSetup(config.base.chain, config.base.rewardToken, config.base.locker, PROTOCOL_ID, config.base.harvestPolicy)
    {
        bool isL2 = block.chainid != 1;

        console.log("Deploying strategy for chain", config.base.chain);

        // 1. Deploy the Balancer Strategy contract.
        // Accountant is passed directly to avoid chicken-and-egg deployment issues with ProtocolController timelock.
        strategy = address(
            _deployWithCreate3(
                isL2 ? type(BalancerStrategyL2).name : type(BalancerStrategy).name,
                abi.encodePacked(
                    isL2 ? type(BalancerStrategyL2).creationCode : type(BalancerStrategy).creationCode,
                    isL2
                        ? abi.encode(address(protocolController), address(accountant), config.base.locker, address(gateway))
                        : abi.encode(
                            address(protocolController),
                            address(accountant),
                            config.base.locker,
                            address(gateway),
                            config.base.minter
                        )
                )
            )
        );

        console.log("Deploying aura sidecar for chain", config.base.chain);

        // 2. Deploy the Aura Sidecar implementation.
        sidecarImplementation = address(
            _deployWithCreate3(
                isL2 ? type(AuraSidecarL2).name : type(AuraSidecar).name,
                abi.encodePacked(
                    isL2 ? type(AuraSidecarL2).creationCode : type(AuraSidecar).creationCode,
                    abi.encode(address(accountant), address(protocolController), config.aura.aura, config.aura.booster)
                )
            )
        );

        console.log("Deploying aura sidecar factory for chain", config.base.chain);

        // 3. Deploy the Aura Sidecar Factory.
        sidecarFactory = address(
            _deployWithCreate3(
                isL2 ? type(AuraSidecarFactoryL2).name : type(AuraSidecarFactory).name,
                abi.encodePacked(
                    isL2 ? type(AuraSidecarFactoryL2).creationCode : type(AuraSidecarFactory).creationCode,
                    abi.encode(sidecarImplementation, address(protocolController), config.aura.booster)
                )
            )
        );

        // 4. Deploy the Allocator (requires sidecarFactory).
        console.log("Deploying allocator for chain", config.base.chain);

        if (isL2) {
            // Deploy the BalancerBoostProviderAdapter to wrap adjusted_balance_of as balanceOf.
            address boostProviderAdapter = _deployWithCreate3(
                type(BalancerBoostProviderAdapter).name,
                abi.encodePacked(
                    type(BalancerBoostProviderAdapter).creationCode, abi.encode(config.aura.boostProvider)
                )
            );

            allocator = Allocator(
                _deployWithCreate3(
                    type(OnlyBoostAllocatorL2V2).name,
                    abi.encodePacked(
                        type(OnlyBoostAllocatorL2V2).creationCode,
                        abi.encode(
                            config.base.locker,
                            address(gateway),
                            address(protocolController),
                            sidecarFactory,
                            boostProviderAdapter,
                            config.aura.auraBoostHolder,
                            address(accountant)
                        )
                    )
                )
            );
        } else {
            allocator = Allocator(
                _deployWithCreate3(
                    type(OnlyBoostAllocator).name,
                    abi.encodePacked(
                        type(OnlyBoostAllocator).creationCode,
                        abi.encode(
                            locker,
                            address(gateway),
                            address(protocolController),
                            sidecarFactory,
                            config.aura.boostProvider,
                            config.aura.auraBoostHolder,
                            PROTOCOL_ID,
                            config.base.gaugeController
                        )
                    )
                )
            );
        }

        // 5. Deploy Reward Receiver Implementation (L2 uses RewardReceiverL2).
        console.log("Deploying reward receiver implementation for chain", config.base.chain);

        isL2
            ? rewardReceiverImplementation = RewardReceiver(
                _deployWithCreate3(type(RewardReceiverL2).name, abi.encodePacked(type(RewardReceiverL2).creationCode))
            )
            : rewardReceiverImplementation = RewardReceiver(config.shared.rewardReceiverImplementation);

        // 6. Deploy the Balancer Factory.
        console.log("Deploying factory for chain", config.base.chain);

        if (isL2) {
            factory = address(
                _deployWithCreate3(
                    type(BalancerFactoryL2).name,
                    abi.encodePacked(
                        type(BalancerFactoryL2).creationCode,
                        abi.encode(
                            admin,
                            address(protocolController),
                            address(accountant),
                            address(rewardVaultImplementation),
                            address(rewardReceiverImplementation),
                            config.base.locker,
                            address(gateway),
                            config.aura.aura,
                            config.aura.booster,
                            sidecarFactory,
                            address(registrar)
                        )
                    )
                )
            );
        } else {
            BalancerFactory.ConstructorParams memory factoryParams = BalancerFactory.ConstructorParams({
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

            factory = address(
                _deployWithCreate3(
                    type(BalancerFactory).name,
                    abi.encodePacked(type(BalancerFactory).creationCode, abi.encode(factoryParams))
                )
            );
        }

        // 7. Set protocol fee to 17%.
        accountant.setProtocolFeePercent(0.17e18);

        if (isL2) {
            accountant.setHarvestFeePercent(0);
        }

        // 8. Log deployed addresses for GenerateTimelockData.s.sol
        _logDeployedAddresses();
    }

    /// @notice Logs deployed contract addresses for copy-paste into GenerateTimelockData.s.sol
    function _logDeployedAddresses() internal view {
        console.log("");
        console.log("==============================================");
        console.log("DEPLOYED ADDRESSES - Copy to GenerateTimelockData.s.sol");
        console.log("==============================================");
        console.log("");
        console.log("address public constant STRATEGY =", strategy, ";");
        console.log("address public constant FACTORY =", factory, ";");
        console.log("address public constant ALLOCATOR =", address(allocator), ";");
        console.log("address public constant ACCOUNTANT =", address(accountant), ";");
        console.log("address public constant GATEWAY =", address(gateway), ";");
        console.log("address public constant SIDECAR_FACTORY =", sidecarFactory, ";");
        console.log("");
        console.log("==============================================");
        console.log("NEXT STEP: Run GenerateTimelockData.s.sol after updating addresses");
        console.log("==============================================");
    }

    /// @notice Override to use existing shared ProtocolController instead of deploying new one.
    /// @dev    NOTE: This script only deploys contracts. ProtocolController configuration
    ///         (setFeeReceiver, setAccountant, setStrategy, etc.) must be done via timelock.
    ///         See GenerateTimelockData.s.sol for generating the timelock transaction data.
    function _beforeSetup(
        address _rewardToken,
        address _locker,
        bytes4 _protocolId,
        IStrategy.HarvestPolicy _harvestPolicy
    ) internal virtual override {
        /// 0. Initialize variables.
        locker = _locker;
        protocolId = _protocolId;
        rewardToken = _rewardToken;
        harvestPolicy = _harvestPolicy;

        /// 1. Use existing Protocol Controller (shared with Curve).
        protocolController = ProtocolController(config.shared.protocolController);

        /// 2. Deploy Accountant for Balancer.
        accountant = Accountant(
            _deployWithCreate3(
                type(Accountant).name,
                abi.encodePacked(
                    type(Accountant).creationCode,
                    abi.encode(admin, address(protocolController), address(rewardToken), protocolId)
                )
            )
        );

        /// 3. Deploy fresh Reward Vault Implementation for Balancer.
        /// @dev Cannot reuse Curve's RewardVault — it has PROTOCOL_ID and ACCOUNTANT as Solidity
        ///      immutables baked into its bytecode. ERC1167 clones DELEGATECALL the implementation,
        ///      so clones would inherit Curve's immutables instead of Balancer's.
        rewardVaultImplementation = RewardVault(
            _deployWithCreate3(
                type(RewardVault).name,
                abi.encodePacked(
                    type(RewardVault).creationCode,
                    abi.encode(protocolId, address(protocolController), address(accountant), harvestPolicy)
                )
            )
        );

        /// On mainnet, use shared RewardReceiver. On L2, deployed in run().
        if (block.chainid == 1) {
            rewardReceiverImplementation = RewardReceiver(config.shared.rewardReceiverImplementation);
        }

        owners = new address[](1);
        owners[0] = admin;

        /// 4. Deploy new Gateway Safe for Balancer.
        gateway = _deployGateway();

        /// 5. Use existing Registrar (shared with Curve) or deploy new one.
        /// NOTE: Allocator is deployed in run() after sidecarFactory (OnlyBoostAllocator requires it).
        if (config.shared.registrar != address(0)) {
            registrar = Registrar(config.shared.registrar);
        } else {
            registrar = Registrar(
                _deployWithCreate3(
                    type(Registrar).name,
                    abi.encodePacked(type(Registrar).creationCode, abi.encode(address(protocolController)))
                )
            );
        }
    }

    /// @notice Override _afterSetup to skip ProtocolController configuration.
    /// @dev    ProtocolController is owned by ProtocolTimelock, so configuration
    ///         (setStrategy, setFactory, setAllocator, setLocker, setGateway, setRegistrar)
    ///         must be done via timelock scheduleBatch/executeBatch.
    ///         See GenerateTimelockData.s.sol for generating the timelock transaction data.
    function _afterSetup() internal virtual override {
        /// 0. Disable all modules if any.
        _disableAllModules();

        /// 1. Enable modules in the gateway Safe.
        _enableModule(address(factory));
        _enableModule(address(strategy));

        /// 2. Transfer ownership of Accountant to GATEWAY.
        accountant.transferOwnership(address(gateway));

        /// Build signatures for Safe transactions
        bytes memory signatures = abi.encodePacked(uint256(uint160(admin)), uint8(0), uint256(1));

        /// 3. Accept Accountant ownership via Gateway.
        SafeLibrary.simpleExec({
            _safe: payable(gateway),
            _target: address(accountant),
            _data: abi.encodeWithSelector(Ownable2Step.acceptOwnership.selector),
            _signatures: signatures
        });

        /// 4. If not mainnet, transfer ownership of the factory to GATEWAY.
        if (block.chainid != 1) {
            Ownable2Step(factory).transferOwnership(address(gateway));

            SafeLibrary.simpleExec({
                _safe: payable(gateway),
                _target: address(factory),
                _data: abi.encodeWithSelector(Ownable2Step.acceptOwnership.selector),
                _signatures: signatures
            });
        }

        /// 5. Transfer Gateway ownership to GOVERNANCE.
        SafeLibrary.simpleExec({
            _safe: payable(gateway),
            _target: address(gateway),
            _data: abi.encodeWithSelector(
                OwnerManager.swapOwner.selector, address(1), admin, CommonUniversal.GOVERNANCE
            ),
            _signatures: signatures
        });
    }
}
