// SPDX-License-Identifier: GPL-3.0-only
pragma solidity 0.8.28;

import {ISP1Verifier} from "@sp1-contracts/ISP1Verifier.sol";

/// @title MockSP1Verifier
/// @notice A mock SP1 verifier for testing purposes.
/// @dev Can be configured to accept/reject proofs for testing different scenarios.
contract MockSP1Verifier is ISP1Verifier {
    bool public shouldRevert;
    bytes32 public expectedProgramVKey;
    mapping(bytes32 => bool) public validProofHashes;

    error INVALID_PROOF();

    constructor() {
        shouldRevert = false;
    }

    /// @notice Set whether the verifier should reject all proofs.
    function setShouldRevert(bool _shouldRevert) external {
        shouldRevert = _shouldRevert;
    }

    /// @notice Set the expected program verification key.
    function setExpectedProgramVKey(bytes32 _vkey) external {
        expectedProgramVKey = _vkey;
    }

    /// @notice Mark a specific proof hash as valid.
    function setValidProofHash(bytes32 proofHash, bool valid) external {
        validProofHashes[proofHash] = valid;
    }

    /// @notice Verify a proof (mock implementation).
    /// @dev Always succeeds unless shouldRevert is true or proof hash is invalid.
    function verifyProof(bytes32 programVKey, bytes calldata publicValues, bytes calldata proofBytes) external view {
        if (shouldRevert) revert INVALID_PROOF();

        // If expectedProgramVKey is set, verify it matches
        if (expectedProgramVKey != bytes32(0) && programVKey != expectedProgramVKey) {
            revert INVALID_PROOF();
        }

        // If specific proof hashes are configured, verify the proof hash
        bytes32 proofHash = keccak256(abi.encode(programVKey, publicValues, proofBytes));
        if (validProofHashes[proofHash]) {
            return; // Valid proof
        }
    }
}
