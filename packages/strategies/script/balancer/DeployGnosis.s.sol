// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {BalancerProtocol} from "@address-book/src/BalancerGnosis.sol";
import {AuraProtocol} from "@address-book/src/AuraGnosis.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";

import {IChildChainGaugeFactory} from "@interfaces/balancer/IChildChainGaugeFactory.sol";

import "script/balancer/BaseBalancerDeploy.sol";
import {BalancerFactoryL2} from "src/integrations/balancer/L2/BalancerFactoryL2.sol";

contract DeployGnosis is BaseBalancerDeploy {
    Config public _config = Config({
        base: BaseConfig({
            chain: "gnosis",
            rewardToken: BalancerProtocol.BAL,
            locker: address(0), // gateway acts as locker on L2
            harvestPolicy: IStrategy.HarvestPolicy.HARVEST,
            minter: BalancerProtocol.CHILD_GAUGE_FACTORY, // ChildChainGaugeFactory acts as minter
            gaugeController: BalancerProtocol.CHILD_GAUGE_FACTORY, // same (for gauge validation)
            oldStrategy: address(0)
        }),
        aura: AuraConfig({
            aura: AuraProtocol.AURA,
            booster: AuraProtocol.BOOSTER_LITE,
            boostProvider: BalancerProtocol.VE_BOOST, // VeBoostV2 (wrapped by BalancerBoostProviderAdapter)
            auraBoostHolder: AuraProtocol.VOTER_PROXY // VoterProxyLite
        }),
        shared: SharedConfig({
            protocolController: address(0), // No existing infra on Gnosis — will be deployed fresh
            rewardVaultImplementation: address(0),
            rewardReceiverImplementation: address(0),
            registrar: address(0)
        })
    });

    constructor() BaseBalancerDeploy(_config) {
        admin = CommonUniversal.DEPLOYER_1;
        feeReceiver = DAO.L2_SAFE_TREASURY;
    }

    function run() public override {
        super.run();
    }

    /// @notice Deploy fresh ProtocolController and RewardVault since no Curve infra exists on Gnosis.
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

        /// 1. Deploy Protocol Controller (first protocol on Gnosis).
        protocolController = ProtocolController(
            _deployWithCreate3(
                type(ProtocolController).name,
                abi.encodePacked(type(ProtocolController).creationCode, abi.encode(admin))
            )
        );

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

        /// 3. Deploy Reward Vault Implementation.
        rewardVaultImplementation = RewardVault(
            _deployWithCreate3(
                type(RewardVault).name,
                abi.encodePacked(
                    type(RewardVault).creationCode,
                    abi.encode(protocolId, address(protocolController), address(accountant), harvestPolicy)
                )
            )
        );

        owners = new address[](1);
        owners[0] = admin;

        /// 4. Deploy new Gateway Safe for Balancer.
        gateway = _deployGateway();

        /// 5. Deploy Registrar.
        registrar = Registrar(
            _deployWithCreate3(
                type(Registrar).name,
                abi.encodePacked(type(Registrar).creationCode, abi.encode(address(protocolController)))
            )
        );
    }

    /// @dev Vault creation is done post-deployment via timelock, since the factory
    ///      must first be registered in ProtocolController.
    function _afterSetup() internal override {
        IChildChainGaugeFactory[] memory factories = new IChildChainGaugeFactory[](1);
        factories[0] = IChildChainGaugeFactory(BalancerProtocol.CHILD_GAUGE_FACTORY);

        BalancerFactoryL2(factory).setChildChainGaugeFactories(factories);

        super._afterSetup();
    }
}
