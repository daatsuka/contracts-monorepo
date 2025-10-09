// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {console} from "forge-std/src/console.sol";
import {Create3} from "shared/src/create/Create3.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";
import {DAO} from "@address-book/src/DaoEthereum.sol";
import {ProtocolTimelock} from "src/governance/ProtocolTimelock.sol";

/// @title DeployProtocolTimelock
contract DeployProtocolTimelock is Script {
    //////////////////////////////////////////////////////
    // --- CONFIGURATION
    //////////////////////////////////////////////////////

    /// @notice ProtocolController address to be owned by timelock
    address public constant PROTOCOL_CONTROLLER = 0x2d8BcE1FaE00a959354aCD9eBf9174337A64d4fb;

    /// @notice Minimum delay in seconds (2 days)
    uint256 public constant MIN_DELAY = 2 days;

    /// @notice Salt for CREATE3 deployment
    bytes32 public constant SALT = keccak256("STAKEDAO.STRATEGIES.V1.ProtocolTimelock.V1.0.0");

    //////////////////////////////////////////////////////
    // --- MAIN DEPLOYMENT FUNCTION
    //////////////////////////////////////////////////////

    function run() public {
        console.log("Starting ProtocolTimelock deployment...");
        console.log("ProtocolController:", PROTOCOL_CONTROLLER);
        console.log("MinDelay:", MIN_DELAY);

        // Deploy ProtocolTimelock
        _deployProtocolTimelock();
    }

    //////////////////////////////////////////////////////
    // --- DEPLOYMENT LOGIC
    //////////////////////////////////////////////////////

    /// @notice Deploys the ProtocolTimelock using CREATE3
    /// @return timelockAddress The deployed ProtocolTimelock address
    function _deployProtocolTimelock() internal returns (address timelockAddress) {
        console.log("Deploying ProtocolTimelock...");

        // Prepare constructor arguments
        address[] memory proposers = new address[](1);
        proposers[0] = DAO.GOVERNANCE;

        address[] memory executors = new address[](1);
        executors[0] = DAO.GOVERNANCE;

        address[] memory guardians = new address[](1);
        guardians[0] = DAO.GOVERNANCE;

        // Prepare creation bytecode with constructor arguments
        bytes memory creationCode = abi.encodePacked(
            type(ProtocolTimelock).creationCode,
            abi.encode(
                MIN_DELAY,
                proposers,
                executors,
                DAO.GOVERNANCE,
                PROTOCOL_CONTROLLER
            )
        );

        // Deploy using CREATE3
        vm.broadcast();
        timelockAddress = Create3.deployCreate3(SALT, creationCode);

        console.log("ProtocolTimelock deployed at:", timelockAddress);
        
        // Verify deployment
        require(timelockAddress != address(0), "Deployment failed");
        require(timelockAddress.code.length > 0, "No code at deployed address");
    }

        /// @notice Computes the address where ProtocolTimelock will be deployed
    /// @return The computed deployment address
    function computeDeploymentAddress() public view returns (address) {
        return Create3.computeCreate3Address(SALT);
    }
}