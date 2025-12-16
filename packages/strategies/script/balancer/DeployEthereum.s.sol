// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {BalancerLocker, BalancerProtocol} from "@address-book/src/BalancerEthereum.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";
import {BaseBalancerDeploy} from "script/balancer/BaseBalancerDeploy.sol";
import {IStrategy} from "@interfaces/stake-dao/IStrategyV2.sol";

/// @title DeployEthereum - Balancer staking-v2 deployment for Ethereum mainnet.
contract DeployEthereum is BaseBalancerDeploy {
    Config public _config = Config({
        base: BaseConfig({
            chain: "mainnet",
            rewardToken: BalancerProtocol.BAL,
            locker: BalancerLocker.LOCKER,
            harvestPolicy: IStrategy.HarvestPolicy.CHECKPOINT,
            minter: BalancerProtocol.MINTER,
            gaugeController: BalancerProtocol.GAUGE_CONTROLLER,
            oldStrategy: BalancerLocker.STRATEGY
        }),
        aura: AuraConfig({
            aura: AuraProtocol.AURA,
            booster: AuraProtocol.BOOSTER,
            boostProvider: BalancerProtocol.VE_BOOST,
            auraBoostHolder: AuraProtocol.VOTER_PROXY
        }),
        shared: SharedConfig({
            protocolController: CurveStrategy.PROTOCOL_CONTROLLER,
            rewardVaultImplementation: CurveStrategy.REWARD_VAULT_IMPLEMENTATION,
            rewardReceiverImplementation: CurveStrategy.REWARD_RECEIVER_IMPLEMENTATION,
            registrar: CurveStrategy.REGISTRAR
        })
    });

    constructor() BaseBalancerDeploy(_config) {
        admin = CommonUniversal.DEPLOYER_1;
        feeReceiver = DAO.TREASURY;
    }
}
