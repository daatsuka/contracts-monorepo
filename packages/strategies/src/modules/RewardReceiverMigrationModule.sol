// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";

import {ProtocolContext} from "src/ProtocolContext.sol";

import {IStrategy} from "src/interfaces/IStrategy.sol";
import {ICurveFactory} from "src/interfaces/IFactoryWithSidecar.sol";
import {ConvexSidecar} from "src/integrations/curve/ConvexSidecar.sol";
import {OnlyBoostAllocator} from "src/integrations/curve/OnlyBoostAllocator.sol";
import {ConvexSidecarFactory} from "src/integrations/curve/ConvexSidecarFactory.sol";

/// @title RewardReceiverMigrationModule.
/// @author Stake DAO
/// @custom:github @stake-dao
/// @custom:contact contact@stakedao.org

/// @notice RewardReceiverMigrationModule is a module that migrates the reward receiver from a legacy reward receiver to a new reward receiver.
contract RewardReceiverMigrationModule is ProtocolContext {

    /// @notice The old Convex sidecar factory address.
    address public immutable OLD_CONVEX_SIDECAR_FACTORY;

    /// @notice The new Convex sidecar factory address.
    address public immutable NEW_CONVEX_SIDECAR_FACTORY;

    /// @notice Error thrown when the set reward receiver fails.
    error SetRewardReceiverFailed();

    constructor(bytes4 _protocolId, address _protocolController, address _locker, address _gateway)
        ProtocolContext(_protocolId, _protocolController, _locker, _gateway)
    {}

    /// @notice Migrates the reward receiver for a given gauge.
    /// @dev Because the old ConvexSidecar implementation use reward receiver address as immutable argument, we need to migrate sidecar as well.
    function migrate(address gauge) external {

        address asset = PROTOCOL_CONTROLLER.asset(gauge);
        address factory = PROTOCOL_CONTROLLER.factory(PROTOCOL_ID);
        address newRewardReceiperImplementation = ICurveFactory(factory).REWARD_RECEIVER_IMPLEMENTATION();

        // 0. Check if the migration is possible.
        if(_isAlreadyMigrated(asset, gauge, factory, newRewardReceiperImplementation)) return;

        /// Cache required addresses.
        address vault = PROTOCOL_CONTROLLER.vault(gauge);
        address strategy = PROTOCOL_CONTROLLER.strategy(PROTOCOL_ID);
        address allocator = PROTOCOL_CONTROLLER.allocator(PROTOCOL_ID);
        address sidecarFactory = ICurveFactory(factory).CONVEX_SIDECAR_FACTORY();
        address sidecar = ConvexSidecarFactory(OLD_CONVEX_SIDECAR_FACTORY).sidecar(gauge);

        /// 1a. Flush residual rewards if the old sidecar is not zero address.
        uint pid;
        if(sidecar != address(0)) {
            /// 1b. Flush residual rewards using `ConvexSidecar.claimExtraRewards()`
            ConvexSidecar(sidecar).claimExtraRewards();

            /// 1c. Cache the pid.
            pid = ConvexSidecar(sidecar).pid();

            /// 1d. Disable old sidecar in the ProtocolController using `removeValidAllocationTarget(gauge, oldSidecar)` 
            PROTOCOL_CONTROLLER.removeValidAllocationTarget(gauge, sidecar);

            /// 1e. Freeze Convex allocations using `OnlyBoostAllocator.setLockerOnly(gauge, true)`
            OnlyBoostAllocator(allocator).setLockerOnly(gauge, true);

            /// 1f. Rebalance the strategy to drain the old sidecar.
            IStrategy(strategy).rebalance(gauge);

            /// 1g. Deploy new sidecar using `ConvexSidecarFactory.create(gauge, abi.encode(pid))` using the new ConvexSidecarFactory contract
            address newSidecar = ConvexSidecarFactory(sidecarFactory).create(gauge, abi.encode(pid));

            /// 1h. Enable new sidecar in the ProtocolController using `setValidAllocationTarget(gauge, newSidecar)`
            PROTOCOL_CONTROLLER.setValidAllocationTarget(gauge, newSidecar);

            /// 1i. Reenable Convex allocations using `OnlyBoostAllocator.setLockerOnly(gauge, false)`
            OnlyBoostAllocator(allocator).setLockerOnly(gauge, false);

            /// 1j. Repopulate the new sidecar using `Strategy.rebalance(gauge)`
            IStrategy(strategy).rebalance(gauge);
        }

        /// 2. Prepare the initialization data for the reward receiver
        /// The reward receiver needs: vault
        bytes memory data = abi.encodePacked(vault);

        /// 2b. Generate a deterministic salt based on the vault
        bytes32 salt = keccak256(abi.encodePacked(vault));

        /// 2c. Clone the reward receiver implementation with the initialization data.
        address newRewardReceiver = Clones.cloneDeterministicWithImmutableArgs(newRewardReceiperImplementation, data, salt);

        /// 3. Update the reward receiver in the ProtocolController.
        PROTOCOL_CONTROLLER.registerVault(gauge, vault, asset, newRewardReceiver, PROTOCOL_ID);

        /// 4. Set the reward receiver for the gauge.
        _setRewardReceiver(gauge, newRewardReceiver);
    }

    /// @notice Checks if the migration is possible.
    /// @dev The migration is onlu possible if the gauge was not already migrated.
    /// It should not revert. This function is used in the Factory to migrate before syncing extra rewards.
    function _isAlreadyMigrated(address asset, address gauge, address factory, address newRewardReceiperImplementation) internal view returns (bool) {
        return PROTOCOL_CONTROLLER.rewardReceiver(gauge) == getRewardReceiverAddress(asset, newRewardReceiperImplementation, gauge, factory)
            || PROTOCOL_CONTROLLER.rewardReceiver(gauge) == getRewardReceiverAddress(asset, newRewardReceiperImplementation,gauge, address(this));
    }

    /// @notice Computes the reward receiver address for a given gauge and deployer.
    /// @param gauge The gauge to get the reward receiver address for.
    /// @param deployer The deployer of the reward receiver (factory or module).
    /// @return rewardReceiver The address of the reward receiver.
    function getRewardReceiverAddress(address asset, address newRewardReceiperImplementation, address gauge, address deployer) internal pure returns (address rewardReceiver) {
        bytes32 salt = keccak256(abi.encodePacked(asset, gauge));
        return Clones.predictDeterministicAddress(newRewardReceiperImplementation, salt, deployer);
    }

    /// @notice Sets the reward receiver for a gauge.
    /// @param _gauge The gauge to set the reward receiver for.
    /// @param _rewardReceiver The reward receiver to set.
    function _setRewardReceiver(address _gauge, address _rewardReceiver) internal {
        /// Set _rewardReceiver as the reward receiver on the gauge.
        bytes memory data = abi.encodeWithSignature("set_rewards_receiver(address)", _rewardReceiver);
        require(_executeTransaction(_gauge, data), SetRewardReceiverFailed());
    }
}