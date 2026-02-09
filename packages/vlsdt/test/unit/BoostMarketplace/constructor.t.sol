// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostMarketplace} from "src/BoostMarketplace.sol";
import {IBoostMarketplace} from "src/interfaces/IBoostMarketplace.sol";
import {MockBoostRegistry} from "test/mocks/MockBoostRegistry.sol";

contract BoostMarketplace__Constructor is Test {
    MockBoostRegistry public registry;

    function setUp() public {
        registry = new MockBoostRegistry();
    }

    function test_RevertGiven_BoostRegistryIsZero() external {
        vm.expectRevert(IBoostMarketplace.ZERO_ADDRESS.selector);
        new BoostMarketplace(
            address(0),
            makeAddr("governance"),
            makeAddr("feeCollector"),
            1e18,
            0.1e18,
            52
        );
    }

    function test_RevertGiven_GovernanceIsZero() external {
        vm.expectRevert(IBoostMarketplace.ZERO_ADDRESS.selector);
        new BoostMarketplace(
            address(registry),
            address(0),
            makeAddr("feeCollector"),
            1e18,
            0.1e18,
            52
        );
    }

    function test_RevertGiven_MaxDurationExceedsRegistryCap() external {
        vm.expectRevert(IBoostMarketplace.EXCEEDS_REGISTRY_MAX_DURATION.selector);
        new BoostMarketplace(
            address(registry),
            makeAddr("governance"),
            makeAddr("feeCollector"),
            1e18,
            0.1e18,
            53
        );
    }

    function test_InitializesCorrectly() external {
        address gov = makeAddr("governance");
        address collector = makeAddr("feeCollector");

        BoostMarketplace marketplace = new BoostMarketplace(
            address(registry),
            gov,
            collector,
            1e18,
            0.1e18,
            52
        );

        assertEq(address(marketplace.BOOST_REGISTRY()), address(registry));
        assertEq(marketplace.governance(), gov);
        assertEq(marketplace.feeCollector(), collector);
        assertEq(marketplace.minOrderAmount(), 1e18);
        assertEq(marketplace.minFillAmount(), 0.1e18);
        assertEq(marketplace.maxDurationWeeks(), 52);
        assertEq(marketplace.nextListingId(), 1);
        assertEq(marketplace.nextOfferId(), 1);
    }
}
