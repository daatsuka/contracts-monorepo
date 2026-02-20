// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {BalancerProtocol, BalancerLocker, BalancerStrategy} from "@address-book/src/BalancerEthereum.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {StrategiesCommon} from "@address-book/src/StrategiesEthereum.sol";

import {BalancerFactory} from "src/integrations/balancer/BalancerFactory.sol";
import {CreateX} from "@shared/src/create/CreateX.sol";

/// @title DeployBalancerFactoryV5
/// @notice Deploys BalancerFactory via CREATE3 with REWARD_ROUTER set.
/// @dev Uses V5 salt suffix (V2 and V4 are taken).
///      Only change from previous factory: rewardRouter is set to StrategiesCommon.REWARD_ROUTER.
contract DeployBalancerFactoryV5 is Script {
    bytes4 internal constant PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    /// @notice Base salt prefix for all CREATE3 deployments
    string internal constant BASE_SALT = "STAKEDAO.STRATEGIES";

    /// @notice Existing infrastructure (from address-book)
    address public constant PROTOCOL_CONTROLLER = StrategiesCommon.PROTOCOL_CONTROLLER;
    address public constant ACCOUNTANT = BalancerStrategy.ACCOUNTANT;
    address public constant GATEWAY = BalancerStrategy.GATEWAY;
    address public constant LOCKER = BalancerLocker.LOCKER;
    address public constant REGISTRAR = StrategiesCommon.REGISTRAR;
    address public constant AURA_SIDECAR_FACTORY = BalancerStrategy.AURA_SIDECAR_FACTORY;

    /// @notice Shared implementations
    address public constant REWARD_VAULT_IMPLEMENTATION = BalancerStrategy.REWARD_VAULT_IMPLEMENTATION;
    address public constant REWARD_RECEIVER_IMPLEMENTATION = StrategiesCommon.REWARD_RECEIVER_IMPLEMENTATION;

    /// @notice Reward router (the fix)
    address public constant REWARD_ROUTER = StrategiesCommon.REWARD_ROUTER;

    /// @notice Protocol addresses
    address public constant GAUGE_CONTROLLER = BalancerProtocol.GAUGE_CONTROLLER;
    address public constant AURA = AuraProtocol.AURA;
    address public constant AURA_BOOSTER = AuraProtocol.BOOSTER;

    /// @notice Old factory address (for reference)
    address public constant OLD_FACTORY = BalancerStrategy.FACTORY;

    /// @notice Flag to indicate if running in test mode
    bool public isTest;

    /// @notice Set test mode to use prank instead of broadcast
    function setTestMode(bool _isTest) external {
        isTest = _isTest;
    }

    function run() public returns (address newFactory) {
        address deployer = 0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62;

        console.log("==============================================");
        console.log("BALANCER FACTORY V5 DEPLOYMENT");
        console.log("==============================================");
        console.log("");
        console.log("Deployer:", deployer);
        console.log("Old Factory:", OLD_FACTORY);
        console.log("Reward Router:", REWARD_ROUTER);
        console.log("");

        // Compute expected address before deployment
        bytes32 salt = _getSaltV5();
        address expectedAddress = CreateX.computeCreate3Address(salt);
        console.log("Expected new factory address:", expectedAddress);

        if (isTest) {
            vm.startPrank(deployer);
        } else {
            vm.startBroadcast(deployer);
        }

        // Deploy new factory with V5 salt
        newFactory = _deployFactory();

        if (isTest) {
            vm.stopPrank();
        } else {
            vm.stopBroadcast();
        }

        console.log("");
        console.log("==============================================");
        console.log("DEPLOYMENT SUCCESSFUL");
        console.log("==============================================");
        console.log("");
        console.log("New Factory:", newFactory);
        console.log("");
        console.log("NEXT STEPS:");
        console.log("1. Run MigrateBalancerReceivers.s.sol to deploy new receiver clones");
        console.log("2. Run GenerateBalancerReceiverUpgradeData.s.sol to generate timelock calldata");
        console.log("3. Schedule and execute timelock batch to swap factories and receivers");
        console.log("");
    }

    function _deployFactory() internal returns (address) {
        BalancerFactory.ConstructorParams memory params = BalancerFactory.ConstructorParams({
            gaugeController: GAUGE_CONTROLLER,
            aura: AURA,
            auraBooster: AURA_BOOSTER,
            protocolController: PROTOCOL_CONTROLLER,
            accountant: ACCOUNTANT,
            vaultImplementation: REWARD_VAULT_IMPLEMENTATION,
            rewardReceiverImplementation: REWARD_RECEIVER_IMPLEMENTATION,
            rewardReceiverMigrationModule: address(0),
            rewardRouter: REWARD_ROUTER,
            locker: LOCKER,
            gateway: GATEWAY,
            auraSidecarFactory: AURA_SIDECAR_FACTORY,
            registrar: REGISTRAR
        });

        bytes32 salt = _getSaltV5();
        bytes memory bytecode = abi.encodePacked(type(BalancerFactory).creationCode, abi.encode(params));

        return CreateX.deployCreate3(salt, bytecode);
    }

    /// @notice Generates the V5 salt for CREATE3 deployment
    function _getSaltV5() internal pure returns (bytes32) {
        return keccak256(abi.encodePacked(BASE_SALT, ".", PROTOCOL_ID, ".", "BalancerFactory", ".V1.0.0.", "V5"));
    }

    /// @notice Computes the address where the new factory will be deployed
    function computeNewFactoryAddress() public view returns (address) {
        bytes32 salt = _getSaltV5();
        return CreateX.computeCreate3Address(salt);
    }
}
