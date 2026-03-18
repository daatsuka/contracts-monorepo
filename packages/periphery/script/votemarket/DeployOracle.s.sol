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

    address public laPoste = 0xF0000058000021003E4754dCA700C766DE7601C2;

    address public constant CREATE3_FACTORY = address(0xba5Ed099633D3B313e4D5F7bdc1305d3c28ba5Ed);
    address public constant OP_STACK_L1_BLOCK = 0x4200000000000000000000000000000000000015;

    /// @dev Optimism chain ID — the only chain with a native L1 oracle that dispatches to others.
    uint256 public constant OPTIMISM_CHAIN_ID = 10;

    L1BlockOracleUpdater public l1BlockOracleUpdater;

    struct ChainConfig {
        string rpcAlias;
        bool hasNativeL1Oracle;
    }

    function _getChains() internal pure returns (ChainConfig[] memory) {
        ChainConfig[] memory chains = new ChainConfig[](3);
        chains[0] = ChainConfig("arbitrum", false);
        chains[1] = ChainConfig("optimism", true);
        chains[2] = ChainConfig("base", true);
        return chains;
    }

    /// @dev Returns the oracle addresses for each chain, matching the order of _getChains().
    function _getOracles(uint256 chainIndex) internal pure returns (address[] memory) {
        // Shared oracles across all chains.
        address oracle0 = 0x36F5B50D70df3D3E1c7E1BAf06c32119408Ef7D8;
        address oracle1 = 0x000000009f42db5807378c374da13c54C856c29c;
        address oracle2 = 0x000000009271842F0D4Db92a7Ef5544D1F70bC1A;
        address oracle3 = 0x16048a62aaEB91b922f1020469B7bA200c1c41E9;
        address oracle4 = 0x34D9e39c3B2F5BC2C973814531E8C8c9184Ed73A;
        address oracle5 = 0x00C1967Ff183ae659095b82E47Fd6b242e49Da46;

        if (chainIndex == 0) {
            // Arbitrum — 6 oracles
            address[] memory oracles = new address[](6);
            oracles[0] = oracle0;
            oracles[1] = oracle1;
            oracles[2] = oracle2;
            oracles[3] = oracle3;
            oracles[4] = oracle4;
            oracles[5] = oracle5;
            return oracles;
        } else if (chainIndex == 1) {
            // Optimism — 4 oracles
            address[] memory oracles = new address[](4);
            oracles[0] = oracle0;
            oracles[1] = oracle1;
            oracles[2] = oracle2;
            oracles[3] = oracle3;
            return oracles;
        } else if (chainIndex == 2) {
            // Base — 5 oracles
            address[] memory oracles = new address[](5);
            oracles[0] = oracle0;
            oracles[1] = oracle1;
            oracles[2] = oracle2;
            oracles[3] = oracle3;
            oracles[4] = oracle5;
            return oracles;
        } else {
            revert("Invalid chain index");
        }
    }

    function run() public {
        ChainConfig[] memory chains = _getChains();

        bytes32 salt = bytes32(0x606a503e5178908f10597894b35b2be8685eab900045239010c8fdff04afcecf);

        for (uint256 i = 0; i < chains.length; i++) {
            vm.createSelectFork(vm.rpcUrl(chains[i].rpcAlias));

            address l1BlockOracle = chains[i].hasNativeL1Oracle ? OP_STACK_L1_BLOCK : address(0);
            address[] memory oracles = _getOracles(i);

            bytes memory initCode =
                abi.encodePacked(type(L1BlockOracleUpdater).creationCode, abi.encode(l1BlockOracle, laPoste, oracles));

            vm.broadcast(deployer);
            l1BlockOracleUpdater = L1BlockOracleUpdater(ICreate3Factory(CREATE3_FACTORY).deployCreate3(salt, initCode));

            // Authorize the new updater on all oracles.
            for (uint256 j = 0; j < oracles.length; j++) {
                vm.broadcast(deployer);
                Oracle(oracles[j]).setAuthorizedBlockNumberProvider(address(l1BlockOracleUpdater));
            }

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
