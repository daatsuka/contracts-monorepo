// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

/// External Libraries
import "@solady/src/utils/Multicallable.sol";
import "src/votemarket/bundler/Bridge.sol";
import "src/votemarket/bundler/RLPVerifier.sol";
import "src/votemarket/bundler/VM.sol";

/// @notice A multicall wrapper for the VM and Verifier contracts to help with batch operations.
contract Bundler is VM, RLPVerifier, Multicallable, Bridge {
    constructor(address _laPoste) Bridge(_laPoste) {}

    function multicall(bytes[] calldata data) public payable virtual override returns (bytes[] memory) {
        _multicallDirectReturn(_multicall(data));
    }
}
