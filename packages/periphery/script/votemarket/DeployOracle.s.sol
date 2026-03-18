// SPDX-License-Identifier: GPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {Oracle} from "@votemarket/src/oracle/Oracle.sol";
import {L1BlockOracleUpdater} from "src/votemarket/oracle/L1BlockOracleUpdater.sol";

interface ICreate3Factory {
    function deployCreate3(bytes32 salt, bytes memory code) external returns (address);
    function computeCreate3Address(bytes32 salt, address deployer) external view returns (address);
}

/// @notice Deploys L1BlockOracleUpdater on each L2 chain.
/// OP Stack chains (Optimism, Base) get the native L1 block oracle precompile.
/// Other chains (Arbitrum, Polygon) get address(0) and rely on cross-L2 dispatch.
contract DeployOracle is Script {
    address public deployer = 0x606A503e5178908F10597894B35b2Be8685EAB90;
    address public governance = 0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765;

    address public oracle = 0x36F5B50D70df3D3E1c7E1BAf06c32119408Ef7D8;

    address public laPoste = 0xF0000058000021003E4754dCA700C766DE7601C2;

    address public old_L1BlockOracleUpdater = 0xb104D3A146F909D9D722005A5BDb17E570C88C6A;

    address public constant CREATE3_FACTORY = address(0xba5Ed099633D3B313e4D5F7bdc1305d3c28ba5Ed);
    address public constant OP_STACK_L1_BLOCK = 0x4200000000000000000000000000000000000015;

    L1BlockOracleUpdater public l1BlockOracleUpdater;

    /// @dev Optimism chain ID — the only chain with a native L1 oracle that dispatches to others.
    uint256 public constant OPTIMISM_CHAIN_ID = 10;

    struct ChainConfig {
        string rpcAlias;
        bool hasNativeL1Oracle; // true for OP Stack chains
    }

    function _getChains() internal pure returns (ChainConfig[] memory) {
        ChainConfig[] memory chains = new ChainConfig[](4);
        chains[0] = ChainConfig("arbitrum", false);
        chains[1] = ChainConfig("optimism", true);
        chains[2] = ChainConfig("base", true);
        chains[3] = ChainConfig("polygon", false);
        return chains;
    }

    function run() public {
        ChainConfig[] memory chains = _getChains();

        bytes32 salt = bytes32(0x606a503e5178908f10597894b35b2be8685eab900045239010c8fdff04afcecf);

        for (uint256 i = 0; i < chains.length; i++) {
            vm.createSelectFork(vm.rpcUrl(chains[i].rpcAlias));

            address l1BlockOracle = chains[i].hasNativeL1Oracle ? OP_STACK_L1_BLOCK : address(0);

            address[] memory oracles = new address[](1);
            oracles[0] = oracle;

            bytes memory initCode =
                abi.encodePacked(type(L1BlockOracleUpdater).creationCode, abi.encode(l1BlockOracle, laPoste, oracles));

            vm.broadcast(deployer);
            l1BlockOracleUpdater = L1BlockOracleUpdater(ICreate3Factory(CREATE3_FACTORY).deployCreate3(salt, initCode));

            vm.broadcast(deployer);
            Oracle(oracle).setAuthorizedBlockNumberProvider(address(l1BlockOracleUpdater));

            vm.broadcast(deployer);
            Oracle(oracle).revokeAuthorizedBlockNumberProvider(old_L1BlockOracleUpdater);

            // Whitelist Optimism as the only allowed source chain for cross-chain messages.
            vm.broadcast(deployer);
            l1BlockOracleUpdater.setAllowedSourceChain(OPTIMISM_CHAIN_ID, true);

            // Transfer governance to the multisig.
            vm.broadcast(deployer);
            l1BlockOracleUpdater.transferGovernance(governance);

            // On OP Stack chains, immediately read from the native oracle.
            if (chains[i].hasNativeL1Oracle) {
                vm.broadcast(deployer);
                l1BlockOracleUpdater.updateL1BlockNumber();
            }
        }
    }
}
