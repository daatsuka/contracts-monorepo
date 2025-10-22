// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";

import {ProtocolContext} from "src/ProtocolContext.sol";

/// @title RewardReceiverMigrationModule.
/// @author Stake DAO
/// @custom:github @stake-dao
/// @custom:contact contact@stakedao.org

/// @notice RewardReceiverMigrationModule is a module that migrates the reward receiver from a legacy reward receiver to a new reward receiver.
contract RewardReceiverMigrationModule is ProtocolContext {
    /// @notice The factory address.
    address public immutable FACTORY;

    /// @notice The implementation address of the reward receiver.
    address public immutable REWARD_RECEIVER_IMPLEMENTATION;

    /// @notice Throws if the gauge was already migrated.
    error AlreadyMigrated();

    constructor(bytes4 _protocolId, address _protocolController, address _locker, address _gateway)
        ProtocolContext(_protocolId, _protocolController, _locker, _gateway)
    {}

    /// One migration per vault.
    /// Steps for the migration:
    ///
    /// 1. Flush residual rewards using `ConvexSidecar.claimExtraRewards()`
    /// 2. Freeze new Convex deposits using `OnlyBoostAllocator.setLockerOnly(gauge, true)`
    /// 3. Disable old sidecar in the ProtocolController using `removeValidAllocationTarget(gauge, oldSidecar)`
    /// 3. Rebalance the vault/strategy to drain the old sidecar
    /// 4. Clone new receiver contract and update the ProtocolController mapping
    /// 5. Update the Curve gauge target using `set_rewards_receiver(NEW_RECEIVER)`
    /// 6. Deploy new sidecar using `ConvexSidecarFactory.create(gauge, abi.encode(pid))` using the new ConvexSidecarFactory contract
    /// 7. Enable new sidecar in the ProtocolController using `setValidAllocationTarget(gauge, newSidecar)`
    /// 8. Reenable Convex allocations using `OnlyBoostAllocator.setLockerOnly(gauge, false)`
    /// 9. Repopulate the new sidecar using `Strategy.rebalance(gauge)`
    function migrate(address gauge) external {
        /// 1. Check if the migration is possible.
        _checkMigration(gauge);
    }

    /// @notice Checks if the migration is possible.
    /// @dev The migration is onlu possible if the gauge was not already migrated.
    function _checkMigration(address gauge) internal view {
        require(
            PROTOCOL_CONTROLLER.rewardReceiver(gauge) != getRewardReceiverAddress(gauge, FACTORY)
                && PROTOCOL_CONTROLLER.rewardReceiver(gauge) != getRewardReceiverAddress(gauge, address(this)),
            AlreadyMigrated()
        );
    }

    /// @notice Computes the reward receiver address for a given gauge and deployer.
    /// @param gauge The gauge to get the reward receiver address for.
    /// @param deployer The deployer of the reward receiver (factory or module).
    /// @return rewardReceiver The address of the reward receiver.
    function getRewardReceiverAddress(address gauge, address deployer) internal view returns (address rewardReceiver) {
        address asset = getAsset(gauge);
        bytes32 salt = keccak256(abi.encodePacked(asset, gauge));
        return Clones.predictDeterministicAddress(REWARD_RECEIVER_IMPLEMENTATION, salt, deployer);
    }

    function getAsset(address gauge) internal view returns (address) {
        return ILiquidityGauge(gauge).lp_token();
    }
}
