// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "script/BaseDeploy.sol";
import {IStrategy} from "src/interfaces/IStrategy.sol";
import {RewardReceiver} from "src/RewardReceiver.sol";
import {BalancerFactory} from "src/integrations/balancer/BalancerFactory.sol";
import {BalancerStrategy} from "src/integrations/balancer/BalancerStrategy.sol";
import {AuraSidecar} from "src/integrations/balancer/AuraSidecar.sol";
import {AuraSidecarFactory} from "src/integrations/balancer/AuraSidecarFactory.sol";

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
        strategy = address(
            _deployWithCreate3(
                type(BalancerStrategy).name,
                abi.encodePacked(
                    type(BalancerStrategy).creationCode,
                    abi.encode(
                        address(protocolController),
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
                    abi.encode(
                        address(accountant),
                        address(protocolController),
                        config.aura.aura,
                        config.aura.booster
                    )
                )
            )
        );

        // 3. Deploy the Aura Sidecar Factory.
        sidecarFactory = address(
            _deployWithCreate3(
                type(AuraSidecarFactory).name,
                abi.encodePacked(
                    type(AuraSidecarFactory).creationCode,
                    abi.encode(
                        sidecarImplementation,
                        address(protocolController),
                        config.aura.booster
                    )
                )
            )
        );

        // 4. Deploy Reward Receiver Implementation.
        rewardReceiverImplementation = RewardReceiver(
            _deployWithCreate3(
                type(RewardReceiver).name,
                abi.encodePacked(type(RewardReceiver).creationCode)
            )
        );

        // 5. Deploy the Balancer Factory.
        BalancerFactory.ConstructorParams memory factoryParams = BalancerFactory.ConstructorParams({
            gaugeController: config.base.gaugeController,
            aura: config.aura.aura,
            oldStrategy: config.base.oldStrategy,
            auraBooster: config.aura.booster,
            protocolController: address(protocolController),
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
    }

    /// @notice Override to use existing shared ProtocolController instead of deploying new one.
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

        /// 2. Set fee receiver for Balancer protocol.
        protocolController.setFeeReceiver(protocolId, feeReceiver);

        /// 3. Deploy Accountant for Balancer.
        accountant = Accountant(
            _deployWithCreate3(
                type(Accountant).name,
                abi.encodePacked(
                    type(Accountant).creationCode,
                    abi.encode(admin, address(protocolController), address(rewardToken), protocolId)
                )
            )
        );

        /// 4. Use existing Reward Vault Implementation (shared with Curve).
        rewardVaultImplementation = RewardVault(config.shared.rewardVaultImplementation);

        owners = new address[](1);
        owners[0] = admin;

        /// 5. Deploy new Gateway Safe for Balancer.
        gateway = _deployGateway();

        /// 6. Setup accountant in protocol controller.
        protocolController.setAccountant(protocolId, address(accountant));

        /// 7. Deploy Allocator (basic, not OnlyBoost).
        allocator = Allocator(
            _deployWithCreate3(
                type(Allocator).name,
                abi.encodePacked(type(Allocator).creationCode, abi.encode(locker, address(gateway)))
            )
        );

        /// 8. Use existing Registrar (shared with Curve).
        registrar = Registrar(config.shared.registrar);
    }
}
