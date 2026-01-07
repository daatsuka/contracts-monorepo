// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "script/BaseDeploy.sol";

import {IStrategy} from "@interfaces/stake-dao/IStrategyV2.sol";
import {OnlyBoostAllocator} from "src/integrations/curve/OnlyBoostAllocator.sol";

import {CurveFactoryL2} from "src/integrations/curve/L2/CurveFactoryL2.sol";
import {CurveStrategyL2} from "src/integrations/curve/L2/CurveStrategyL2.sol";

import {RewardReceiverL2} from "src/RewardReceiverL2.sol";
import {ConvexSidecarL2} from "src/integrations/curve/L2/ConvexSidecarL2.sol";
import {ConvexSidecarFactoryL2} from "src/integrations/curve/L2/ConvexSidecarFactoryL2.sol";

import {CurveFactory} from "src/integrations/curve/CurveFactory.sol";
import {CurveStrategy} from "src/integrations/curve/CurveStrategy.sol";
import {ConvexSidecar} from "src/integrations/curve/ConvexSidecar.sol";
import {ConvexSidecarFactory} from "src/integrations/curve/ConvexSidecarFactory.sol";

/// @title BaseCurveDeploy - Base deployment script for Curve protocol on any chain with Convex.
abstract contract BaseCurveDeploy is BaseDeploy {
    bytes4 internal constant PROTOCOL_ID = bytes4(keccak256("CURVE"));

    /// @notice Base configuration for the test.
    struct BaseConfig {
        string chain;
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

    function run()
        public
        virtual
        doSetup(config.base.chain, config.base.rewardToken, config.base.locker, PROTOCOL_ID, config.base.harvestPolicy)
    {
        bool isL2 = block.chainid != 1;

        console.log("Deploying strategy for chain", config.base.chain);

        /// 2. Deploy the Curve Strategy contract.
        /// Accountant is passed directly to avoid chicken-and-egg deployment issues with ProtocolController timelock.
        strategy = address(
            _deployWithCreate3(
                isL2 ? type(CurveStrategyL2).name : type(CurveStrategy).name,
                abi.encodePacked(
                    isL2 ? type(CurveStrategyL2).creationCode : type(CurveStrategy).creationCode,
                    isL2
                        ? abi.encode(address(protocolController), address(accountant), config.base.locker, address(gateway))
                        : abi.encode(
                            address(protocolController), address(accountant), config.base.locker, address(gateway), config.base.minter
                        )
                )
            )
        );

        /// 3. Check if the strategy is only boost.
        if (config.convex.isOnlyBoost) {
            console.log("Deploying convex sidecar for chain", config.base.chain);
            /// 3a. Deploy the Convex Sidecar implementation.
            sidecarImplementation = address(
                _deployWithCreate3(
                    isL2 ? type(ConvexSidecarL2).name : type(ConvexSidecar).name,
                    abi.encodePacked(
                        isL2 ? type(ConvexSidecarL2).creationCode : type(ConvexSidecar).creationCode,
                        abi.encode(
                            address(accountant), address(protocolController), config.convex.cvx, config.convex.booster
                        )
                    )
                )
            );

            console.log("Deploying convex sidecar factory for chain", config.base.chain);

            /// 3b. Deploy the Convex Sidecar factory.
            sidecarFactory = address(
                _deployWithCreate3(
                    isL2 ? type(ConvexSidecarFactoryL2).name : type(ConvexSidecarFactory).name,
                    abi.encodePacked(
                        isL2 ? type(ConvexSidecarFactoryL2).creationCode : type(ConvexSidecarFactory).creationCode,
                        abi.encode(address(sidecarImplementation), address(protocolController), config.convex.booster)
                    )
                )
            );

            /// 3c. Deploy the OnlyBoostAllocator contract.
            console.log("Deploying only boost allocator for chain", config.base.chain);

            allocator = OnlyBoostAllocator(
                _deployWithCreate3(
                    type(OnlyBoostAllocator).name,
                    abi.encodePacked(
                        type(OnlyBoostAllocator).creationCode,
                        abi.encode(
                            config.base.locker,
                            address(gateway),
                            address(protocolController),
                            sidecarFactory,
                            config.base.boostProvider,
                            config.convex.convexBoostHolder,
                            PROTOCOL_ID,
                            config.base.veCrv
                        )
                    )
                )
            );
        }

        /// 5. Deploy Reward Receiver Implementation.
        console.log("Deploying reward receiver implementation for chain", config.base.chain);

        isL2
            ? rewardReceiverImplementation = RewardReceiver(
                _deployWithCreate3(type(RewardReceiverL2).name, abi.encodePacked(type(RewardReceiverL2).creationCode))
            )
            : rewardReceiverImplementation = RewardReceiver(
                _deployWithCreate3(type(RewardReceiver).name, abi.encodePacked(type(RewardReceiver).creationCode))
            );

        bytes memory factoryParams = isL2
            ? abi.encode(
                admin,
                address(protocolController),
                address(accountant),
                address(rewardVaultImplementation),
                address(rewardReceiverImplementation),
                config.base.locker,
                address(gateway),
                config.convex.booster,
                sidecarFactory,
                address(registrar)
            )
            : abi.encode(
                CurveFactory.ConstructorParams({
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
                })
            );

        console.log("Deploying factory for chain", config.base.chain);

        factory = address(
            _deployWithCreate3(
                isL2 ? type(CurveFactoryL2).name : type(CurveFactory).name,
                abi.encodePacked(
                    isL2 ? type(CurveFactoryL2).creationCode : type(CurveFactory).creationCode, factoryParams
                )
            )
        );

        console.log("Setting protocol fee percent for chain", config.base.chain);

        /// 17%
        accountant.setProtocolFeePercent(0.17e18);

        if (isL2) {
            accountant.setHarvestFeePercent(0);
        }
    }
}
