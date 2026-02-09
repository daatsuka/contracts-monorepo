// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostMarketplace} from "src/BoostMarketplace.sol";
import {MockBoostRegistry} from "test/mocks/MockBoostRegistry.sol";

contract BoostMarketplaceHarness is BoostMarketplace {
    constructor(
        address _boostRegistry,
        address _governance,
        address _feeCollector,
        uint256 _minOrderAmount,
        uint256 _minFillAmount,
        uint256 _maxDurationWeeks
    ) BoostMarketplace(_boostRegistry, _governance, _feeCollector, _minOrderAmount, _minFillAmount, _maxDurationWeeks) {}

    function exposed_calculateEndtime(uint256 durationWeeks) external view returns (uint256) {
        return _calculateEndtime(durationWeeks);
    }
}

contract BoostMarketplace__CalculateEndtime is Test {
    BoostMarketplaceHarness public harness;
    uint256 constant WEEK = 7 days;

    function setUp() public {
        MockBoostRegistry registry = new MockBoostRegistry();
        harness = new BoostMarketplaceHarness(
            address(registry),
            makeAddr("governance"),
            makeAddr("feeCollector"),
            1e18,
            0.1e18,
            52
        );
    }

    function test_CalculatesWeekAlignedEndtime() external {
        // Set timestamp to middle of a week
        uint256 midWeek = 1000 * WEEK + 3 days;
        vm.warp(midWeek);

        uint256 endtime = harness.exposed_calculateEndtime(4);

        // Should be aligned to week boundary
        assertEq(endtime % WEEK, 0);

        // Should be at least 4 weeks from now
        assertGe(endtime, block.timestamp + 4 * WEEK);

        // Should be less than 5 weeks (rounded up to next week + 4)
        assertLt(endtime, block.timestamp + 5 * WEEK);
    }

    function test_CalculatesEndtime_AtWeekBoundary() external {
        // Set timestamp exactly at week boundary
        uint256 weekBoundary = 1000 * WEEK;
        vm.warp(weekBoundary);

        uint256 endtime = harness.exposed_calculateEndtime(2);

        // At boundary, nextWeek = current boundary (already aligned), so +2 weeks total
        // Formula: nextWeek = ((ts + WEEK - 1) / WEEK) * WEEK = boundary when ts is boundary
        assertEq(endtime, weekBoundary + 2 * WEEK);
    }

    function test_CalculatesEndtime_Fuzz(uint256 timestamp, uint256 durationWeeks) external {
        timestamp = bound(timestamp, 1, type(uint64).max);
        durationWeeks = bound(durationWeeks, 1, 52);

        vm.warp(timestamp);

        uint256 endtime = harness.exposed_calculateEndtime(durationWeeks);

        // Always week-aligned
        assertEq(endtime % WEEK, 0);

        // Always in the future
        assertGt(endtime, timestamp);

        // At least durationWeeks from now
        assertGe(endtime, timestamp + durationWeeks * WEEK);
    }
}
