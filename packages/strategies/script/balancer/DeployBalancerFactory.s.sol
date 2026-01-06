// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Script.sol";

import {BalancerProtocol, BalancerLocker, BalancerStrategy} from "@address-book/src/BalancerEthereum.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";

import {BalancerFactory} from "src/integrations/balancer/BalancerFactory.sol";
import {CreateX} from "@shared/src/create/CreateX.sol";

/// @title DeployBalancerFactory
/// @notice Deploys BalancerFactory via CREATE3.
/// @dev Uses V2 salt suffix to get a different address from the initially deployed factory.
contract DeployBalancerFactory is Script {
    bytes4 internal constant PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    /// @notice Base salt prefix for all CREATE3 deployments
    string internal constant BASE_SALT = "STAKEDAO.STRATEGIES";

    /// @notice Existing infrastructure (from address-book)
    address public constant PROTOCOL_CONTROLLER = CurveStrategy.PROTOCOL_CONTROLLER;
    address public constant ACCOUNTANT = BalancerStrategy.ACCOUNTANT;
    address public constant GATEWAY = BalancerStrategy.GATEWAY;
    address public constant LOCKER = BalancerLocker.LOCKER;
    address public constant REGISTRAR = CurveStrategy.REGISTRAR;
    address public constant AURA_SIDECAR_FACTORY = BalancerStrategy.AURA_SIDECAR_FACTORY;

    /// @notice Shared implementations (from Curve)
    address public constant REWARD_VAULT_IMPLEMENTATION = CurveStrategy.REWARD_VAULT_IMPLEMENTATION;
    address public constant REWARD_RECEIVER_IMPLEMENTATION = CurveStrategy.REWARD_RECEIVER_IMPLEMENTATION;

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
        console.log("BALANCER FACTORY V2 DEPLOYMENT");
        console.log("==============================================");
        console.log("");
        console.log("Deployer:", deployer);
        console.log("Old Factory:", OLD_FACTORY);
        console.log("");

        // Compute expected address before deployment
        bytes32 salt = _getSaltV2();
        address expectedAddress = CreateX.computeCreate3Address(salt);
        console.log("Expected new factory address:", expectedAddress);

        if (isTest) {
            vm.startPrank(deployer);
        } else {
            vm.startBroadcast(deployer);
        }

        // Deploy new factory with V2 salt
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
        console.log("1. Enable new factory as module on Gateway (via GOVERNANCE)");
        console.log("2. Run GenerateFactoryCorrectionData.s.sol to generate timelock calldata");
        console.log("3. Schedule and execute correction timelock to swap factories");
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
            rewardRouter: address(0),
            locker: LOCKER,
            gateway: GATEWAY,
            auraSidecarFactory: AURA_SIDECAR_FACTORY,
            registrar: REGISTRAR
        });

        bytes32 salt = _getSaltV2();
        bytes memory bytecode = abi.encodePacked(type(BalancerFactory).creationCode, abi.encode(params));

        return CreateX.deployCreate3(salt, bytecode);
    }

    /// @notice Generates the V2 salt for CREATE3 deployment
    function _getSaltV2() internal pure returns (bytes32) {
        return keccak256(abi.encodePacked(BASE_SALT, ".", PROTOCOL_ID, ".", "BalancerFactory", ".V1.0.0.", "V2"));
    }

    /// @notice Computes the address where the new factory will be deployed
    function computeNewFactoryAddress() public view returns (address) {
        bytes32 salt = _getSaltV2();
        return CreateX.computeCreate3Address(salt);
    }
}
