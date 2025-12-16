// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "script/BaseDeploy.sol";
import {IStrategy} from "src/interfaces/IStrategy.sol";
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

/// @title BaseBalancerDeploy - Base deployment script for Balancer protocol on Ethereum mainnet.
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
        address rewardVaultImplementation;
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
        // 1. Deploy the Balancer Strategy contract.
        // Accountant is passed directly to avoid chicken-and-egg deployment issues with ProtocolController timelock.
        strategy = address(
            _deployWithCreate3(
                type(BalancerStrategy).name,
                abi.encodePacked(
                    type(BalancerStrategy).creationCode,
                    abi.encode(
                        address(protocolController),
                        address(accountant),
                        config.base.locker,
                        address(gateway),
                        config.base.minter
                    )
                )
            )
        );

        // 2. Deploy the Aura Sidecar implementation.
        sidecarImplementation = address(
            _deployWithCreate3(
                type(AuraSidecar).name,
                abi.encodePacked(
                    type(AuraSidecar).creationCode,
                    abi.encode(address(accountant), address(protocolController), config.aura.aura, config.aura.booster)
                )
            )
        );

        // 3. Deploy the Aura Sidecar Factory.
        sidecarFactory = address(
            _deployWithCreate3(
                type(AuraSidecarFactory).name,
                abi.encodePacked(
                    type(AuraSidecarFactory).creationCode,
                    abi.encode(sidecarImplementation, address(protocolController), config.aura.booster)
                )
            )
        );

        // 4. Deploy the OnlyBoost Allocator (requires sidecarFactory).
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
                        config.aura.auraBoostHolder
                    )
                )
            )
        );

        // 5. Deploy the Balancer Factory.
        BalancerFactory.ConstructorParams memory factoryParams = BalancerFactory.ConstructorParams({
            gaugeController: config.base.gaugeController,
            aura: config.aura.aura,
            oldStrategy: config.base.oldStrategy,
            auraBooster: config.aura.booster,
            protocolController: address(protocolController),
            accountant: address(accountant),
            vaultImplementation: address(rewardVaultImplementation),
            rewardReceiverImplementation: address(rewardReceiverImplementation),
            rewardReceiverMigrationModule: address(0), // No migration module for new deployment
            rewardRouter: address(0), // No reward router for now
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

        // 6. Set protocol fee to 17%.
        accountant.setProtocolFeePercent(0.17e18);

        // 7. Log deployed addresses for GenerateTimelockData.s.sol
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
    ) internal override {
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

        /// 3. Use existing Reward Vault Implementation (shared with Curve).
        rewardVaultImplementation = RewardVault(config.shared.rewardVaultImplementation);
        rewardReceiverImplementation = RewardReceiver(config.shared.rewardReceiverImplementation);

        owners = new address[](1);
        owners[0] = admin;

        /// 4. Deploy new Gateway Safe for Balancer.
        gateway = _deployGateway();

        /// 5. Use existing Registrar (shared with Curve).
        /// NOTE: Allocator is deployed in run() after sidecarFactory (OnlyBoostAllocator requires it).
        registrar = Registrar(config.shared.registrar);
    }

    /// @notice Override _afterSetup to skip ProtocolController configuration.
    /// @dev    ProtocolController is owned by ProtocolTimelock, so configuration
    ///         (setStrategy, setFactory, setAllocator, setLocker, setGateway, setRegistrar)
    ///         must be done via timelock scheduleBatch/executeBatch.
    ///         See GenerateTimelockData.s.sol for generating the timelock transaction data.
    function _afterSetup() internal override {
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
