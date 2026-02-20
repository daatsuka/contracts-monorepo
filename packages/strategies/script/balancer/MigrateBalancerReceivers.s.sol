// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";

import {StrategiesCommon} from "@address-book/src/StrategiesEthereum.sol";
import {BalancerStrategy} from "@address-book/src/BalancerEthereum.sol";

import {ProtocolController} from "src/ProtocolController.sol";

/// @title MigrateBalancerReceivers
/// @notice Deploys new RewardReceiver clones for existing Balancer gauges with REWARD_ROUTER set.
/// @dev This is permissionless — deterministic clones whose addresses depend on (implementation, data, salt).
///      The new clone uses the current receiver as legacyRewardReceiver for backward compatibility.
contract MigrateBalancerReceivers is Script {
    /// @notice Infrastructure addresses
    address public constant PROTOCOL_CONTROLLER = StrategiesCommon.PROTOCOL_CONTROLLER;
    address public constant REWARD_RECEIVER_IMPLEMENTATION = StrategiesCommon.REWARD_RECEIVER_IMPLEMENTATION;
    address public constant REWARD_ROUTER = StrategiesCommon.REWARD_ROUTER;

    /// @notice Flag to indicate if running in test mode
    bool public isTest;

    /// @notice Set test mode to use prank instead of broadcast
    function setTestMode(bool _isTest) external {
        isTest = _isTest;
    }

    /// @notice Returns the list of existing Balancer gauges to migrate.
    function getGauges() public pure returns (address[] memory gauges) {
        gauges = new address[](14);
        gauges[0] = 0x42D9eE7049F5dc573fe08330a3597Af17437EbB6;  // msUSD/msY
        gauges[1] = 0xDc2Df969EE5E66236B950F5c4c5f8aBe62035df2;  // B-80BAL-20WETH/sdBal
        gauges[2] = 0x8Fb6eF455dcB9CF747576fF36196A4c4535b81D6;  // wstETH/GOLD
        gauges[3] = 0x62A66eB9aBf7a788F48D0ce7C0C065df9e09dA19;  // WETH/rETH
        gauges[4] = 0xcf72A84EdAAE931385E84Fb4c2eDee07a32822A6;  // msUSD/USDC
        gauges[5] = 0x9fdD52eFEb601E4Bc78b89C6490505B8aC637E9f;  // USDT/GHO/USDC
        gauges[6] = 0xd5A0Eb558d62780B10Ecc202D0049B89F6145073;  // wstETH/tETH
        gauges[7] = 0x2F534f93928B99A4759a5C6a75a61b34132a06ff;  // WETH/ALCX
        gauges[8] = 0x4eB7C7fD67B9b2C24d9fF1601ccDa5A01bD40c7f;  // WETH/SDEX
        gauges[9] = 0x1CCE9d493224A19FcB5f7fBade8478630141CB54;  // wstETH/WETH
        gauges[10] = 0x70A1c01902DAb7a45dcA1098Ca76A8314dd8aDbA; // WETH/osETH
        gauges[11] = 0x275dF57d2B23d53e20322b4bb71Bf1dCb21D0A00; // WETH/AURA
        gauges[12] = 0x6bA97C44AecF7CC15B05947c172a6D797cE96693; // AAVE/WETH
        gauges[13] = 0x093E02dEC0b5A40c03D84eCdA6058AD91436923f; // WBTC/PAXG/USDC
    }

    function run() public returns (address[] memory newReceivers) {
        address deployer = 0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62;
        address[] memory gauges = getGauges();
        newReceivers = new address[](gauges.length);

        ProtocolController controller = ProtocolController(PROTOCOL_CONTROLLER);

        console.log("==============================================");
        console.log("BALANCER RECEIVER MIGRATION");
        console.log("==============================================");
        console.log("");
        console.log("Deployer:", deployer);
        console.log("RewardReceiver Implementation:", REWARD_RECEIVER_IMPLEMENTATION);
        console.log("Reward Router:", REWARD_ROUTER);
        console.log("Gauges to migrate:", gauges.length);
        console.log("");

        if (isTest) {
            vm.startPrank(deployer);
        } else {
            vm.startBroadcast(deployer);
        }

        for (uint256 i = 0; i < gauges.length; i++) {
            address gauge = gauges[i];
            address vault = controller.vault(gauge);
            address currentReceiver = controller.rewardReceiver(gauge);

            // Pack immutable args: vault | legacyReceiver (= current) | rewardRouter
            bytes memory data = abi.encodePacked(vault, currentReceiver, REWARD_ROUTER);
            bytes32 salt = keccak256(data);

            address newReceiver =
                Clones.cloneDeterministicWithImmutableArgs(REWARD_RECEIVER_IMPLEMENTATION, data, salt);

            newReceivers[i] = newReceiver;

            console.log("---");
            console.log("  Gauge:", gauge);
            console.log("  Vault:", vault);
            console.log("  Old Receiver:", currentReceiver);
            console.log("  New Receiver:", newReceiver);
        }

        if (isTest) {
            vm.stopPrank();
        } else {
            vm.stopBroadcast();
        }

        console.log("");
        console.log("==============================================");
        console.log("MIGRATION CLONES DEPLOYED");
        console.log("==============================================");
        console.log("");
        console.log("NEXT STEPS:");
        console.log("1. Run GenerateBalancerReceiverUpgradeData.s.sol to generate timelock calldata");
        console.log("2. Schedule and execute timelock batch");
        console.log("");
    }

    /// @notice Computes the new receiver address for a gauge without deploying.
    function computeNewReceiverAddress(address gauge) public view returns (address) {
        ProtocolController controller = ProtocolController(PROTOCOL_CONTROLLER);
        address vault = controller.vault(gauge);
        address currentReceiver = controller.rewardReceiver(gauge);

        bytes memory data = abi.encodePacked(vault, currentReceiver, REWARD_ROUTER);
        bytes32 salt = keccak256(data);

        return Clones.predictDeterministicAddressWithImmutableArgs(
            REWARD_RECEIVER_IMPLEMENTATION, data, salt, address(this)
        );
    }
}
