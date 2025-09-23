// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {AccumulatorBase} from "src/AccumulatorBase.sol";
import {AccumulatorDelegable} from "src/AccumulatorDelegable.sol";
import {DelegableAccumulatorTest} from "test/unit/AccumulatorDelegable/utils/DelegableAccumulatorTest.t.sol";

contract DelegableAccumulator__setMultiplier is DelegableAccumulatorTest {
    function test_RevertsIfTheCallerIsNotTheGovernance(address caller) external {
        // it reverts if the caller is not the governance

        vm.assume(caller != governance);

        vm.prank(caller);
        vm.expectRevert(AccumulatorDelegable.NotDelegationCapSetterOrGovernance.selector);
        delegableAccumulator.setDelegationCapBpsForEpoch(14, block.timestamp / 1 weeks * 1 weeks);
    }

    function test_SetsTheMultiplier(uint256 _multiplier) external {
        // it sets the multiplier
        vm.assume(_multiplier != 0);

        vm.prank(governance);
        delegableAccumulator.setDelegationCapBpsForEpoch(_multiplier, block.timestamp * 1 weeks / 1 weeks);

        assertEq(delegableAccumulator.getDelegationCapBpsForEpoch(block.timestamp * 1 weeks / 1 weeks), _multiplier);
    }

    function test_EmitsAnEvent(uint256 _multiplier) external {
        // it emits an event

        vm.expectEmit();
        emit DelegationCapSetForEpoch(block.timestamp * 1 weeks / 1 weeks, _multiplier);

        vm.prank(governance);
        delegableAccumulator.setDelegationCapBpsForEpoch(_multiplier, block.timestamp * 1 weeks / 1 weeks);
    }

    /// @notice Emitted when the delegationCapBps is set for an epoch
    event DelegationCapSetForEpoch(uint256 epoch, uint256 newDelegationCap);
}
