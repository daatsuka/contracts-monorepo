// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {console} from "forge-std/src/console.sol";

import {DAO} from "@address-book/src/DaoBase.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";

import {AllMight} from "src/AllMight.sol";

interface ICreate3Factory {
    function deployCreate3(bytes32 salt, bytes memory creationCode) external payable returns (address deployed);
    function computeCreate3Address(bytes32 salt, address deployer) external pure returns (address computedAddress);
}

/// @title DeployAllMight
/// @notice Deploy AllMight to the same address across multiple chains using CREATE3
contract DeployAllMight is Script {
    /// @notice CREATE3 factory address (must be the same on all target chains)
    address public constant CREATE3_FACTORY = CommonUniversal.CREATE3_FACTORY;

    /// @notice Chains to deploy on (must be configured in foundry.toml rpc_endpoints)
    string[] public chains = ["mainnet", "arbitrum", "optimism", "base", "sonic"];

    /// @notice Deployer address used for CREATE3 address derivation and broadcasting
    /// @dev Set this to your keystore account address and run with
    ///      `--sender <DEPLOYER> --account <keystoreName> --broadcast`
    address internal constant DEPLOYER = address(0x8898502BA35AB64b3562aBC509Befb7Eb178D4df);

    /// @notice Deterministic salt for AllMight
    /// @dev Keep this constant to guarantee the same address across chains
    function deploymentSalt() public pure returns (bytes32) {
        // Namespace: STAKEDAO.AUTOMATION.V1.{ContractName}
        return keccak256(abi.encodePacked("STAKEDAO.AUTOMATION.V1.", type(AllMight).name));
    }

    /// @notice Entrypoint: deploy AllMight on every chain listed in `chains`
    function run() public {
        require(DEPLOYER != address(0), "Set DEPLOYER constant to your sender");
        bytes32 salt = deploymentSalt();
        bytes memory creationCode = abi.encodePacked(type(AllMight).creationCode, abi.encode(DAO.GOVERNANCE));

        console.log("CREATE3 Factory:", CREATE3_FACTORY);
        console.log("Salt:", vm.toString(salt));
        console.log("Deployer:", DEPLOYER);
        console.log("DAO.ALL_MIGHT (address-book):", DAO.ALL_MIGHT);

        for (uint256 i = 0; i < chains.length; ++i) {
            _deployOnChain(chains[i], salt, creationCode);
        }
    }

    function _deployOnChain(
        string memory chain,
        bytes32 salt,
        bytes memory creationCode
    ) internal {
        console.log("");
        console.log(string.concat("Deploying AllMight on ", chain, "..."));
        vm.createSelectFork(chain);

        if (CREATE3_FACTORY.code.length == 0) {
            console.log("[ERROR] CREATE3 factory not deployed on", CREATE3_FACTORY);
            console.log("        Add or fix RPC, or ensure factory exists on this chain");
            return;
        }

        address expected = ICreate3Factory(CREATE3_FACTORY).computeCreate3Address(salt, DEPLOYER);
        console.log("Predicted:", expected);

        // Use Foundry keystore signer configured via --sender/--account
        vm.startBroadcast(DEPLOYER);
        address deployed = ICreate3Factory(CREATE3_FACTORY).deployCreate3(salt, creationCode);
        vm.stopBroadcast();

        console.log("Deployed:", deployed);
        if (deployed != expected) {
            console.log("[WARN] Deployed address differs from expected prediction");
        }
    }
}
