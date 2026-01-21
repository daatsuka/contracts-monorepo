// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

interface IZKVerifier {
    function verifyAndInsert(bytes calldata proofBytes, bytes calldata publicValues) external;
    function updateProgramVKey(bytes32 newVKey) external;
}
