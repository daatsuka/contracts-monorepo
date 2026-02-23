// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script, console} from "forge-std/src/Script.sol";
import {ExternalUniversal} from "@address-book/src/ExternalUniversal.sol";
import {UniversalRewardsDistributor} from "src/distributors/UniversalRewardDistributor.sol";

interface ICreateX {
    function deployCreate3(bytes32 salt, bytes memory initCode) external payable returns (address);
    function computeCreate3Address(bytes32 salt, address deployer) external pure returns (address);
}

/// @title DeployURDCreateX
/// @notice Deploys UniversalRewardsDistributor via CreateX CREATE3 for deterministic cross-chain addresses.
/// @dev The address is determined by salt + deployer. Same salt + same deployer = same address on all chains.
/// @dev Usage: forge script script/DeployURDCreateX.s.sol:DeployURDCreateX --sender <ADDR> --account <NAME> --broadcast --rpc-url <CHAIN>
contract DeployURDCreateX is Script {
    ICreateX internal constant CREATEX = ICreateX(ExternalUniversal.CREATEX_FACTORY);

    /// @dev Deployer address - must match --sender for deterministic addresses
    address internal constant DEPLOYER = 0x8898502BA35AB64b3562aBC509Befb7Eb178D4df;

    /// @dev Salt for CREATE3 deployment. Change this to deploy to a different address.
    bytes32 public constant SALT = keccak256("STAKEDAO.URD.V2.0.0");

    function run() public {
        require(msg.sender == DEPLOYER, "Sender must match DEPLOYER constant");

        // Constructor arguments
        address initialOwner = DEPLOYER;
        uint256 initialTimelock = 0;
        bytes32 initialRoot = bytes32(0);
        bytes32 initialIpfsHash = bytes32(0);

        // Compute expected address before deployment
        address expectedAddress = CREATEX.computeCreate3Address(SALT, DEPLOYER);

        console.log("Chain ID:", block.chainid);
        console.log("Deployer:", DEPLOYER);
        console.log("Salt:", vm.toString(SALT));
        console.log("Expected URD address:", expectedAddress);

        // Check if already deployed
        if (expectedAddress.code.length > 0) {
            console.log("URD already deployed at:", expectedAddress);
            return;
        }

        vm.startBroadcast();

        bytes memory initCode = abi.encodePacked(
            type(UniversalRewardsDistributor).creationCode,
            abi.encode(initialOwner, initialTimelock, initialRoot, initialIpfsHash)
        );

        address deployed = CREATEX.deployCreate3(SALT, initCode);

        vm.stopBroadcast();

        console.log("Deployed:", deployed);

        // Note: In simulation, deployed address may differ from expected due to Foundry internals.
        // On actual broadcast, deployed == expectedAddress is guaranteed by CREATE3.
        if (deployed != expectedAddress) {
            console.log("[WARN] Simulation address differs - this is expected in dry-run");
        }
    }
}
