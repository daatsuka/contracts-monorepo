// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {IOracle} from "src/interfaces/IOracle.sol";
import {StateProofVerifier} from "src/utils/StateProofVerifier.sol";
import {Ownable} from "@solady/src/auth/Ownable.sol";
import {ISP1Verifier} from "@sp1-contracts/ISP1Verifier.sol";
import {IZKVerifier} from "src/interfaces/IZKVerifier.sol";

/// @title ZKVerifier
/// @notice Verifies SP1 ZK proofs and inserts validated data into the Oracle.
/// @dev This contract complements the existing MPT verifier, allowing ZK-based
/// proof submission as an alternative to on-chain MPT verification.
///
/// The ZK circuit (SP1 program) verifies Merkle-Patricia Trie proofs off-chain
/// and commits semantic data (gauge points, user votes) as public values.
/// This contract validates the proof and inserts the data into the Oracle.
contract ZKVerifier is IZKVerifier, Ownable {
    ////////////////////////////////////////////////////////////////////////////////
    // STRUCTS (must match SP1 program output encoding)
    ////////////////////////////////////////////////////////////////////////////////

    /// @notice Verified gauge point data from the ZK circuit.
    struct PointResult {
        address gauge;
        uint256 epoch;
        uint256 bias;
    }

    /// @notice Verified account voting data from the ZK circuit.
    struct AccountResult {
        address account;
        address gauge;
        uint256 epoch;
        uint256 slope;
        uint256 end;
        uint256 lastVote;
    }

    /// @notice The decoded public values from the ZK proof.
    struct ZKOutput {
        bytes32 stateRoot;
        uint256 epoch;
        PointResult[] pointResults;
        AccountResult[] accountResults;
    }

    ////////////////////////////////////////////////////////////////////////////////
    // IMMUTABLES
    ////////////////////////////////////////////////////////////////////////////////

    /// @notice The Oracle contract where verified data is stored.
    IOracle public immutable ORACLE;

    /// @notice The SP1 verifier contract (Succinct's deployed verifier).
    ISP1Verifier public immutable SP1_VERIFIER;

    /// @notice The verification key for the SP1 program.
    /// @dev This is computed when the SP1 program is built and identifies
    /// the specific circuit that generated the proof. The VKEY is deterministic
    /// and only changes when the circuit is updated.
    bytes32 public vKey;

    ////////////////////////////////////////////////////////////////////////////////
    // ERRORS
    ////////////////////////////////////////////////////////////////////////////////

    error STATE_ROOT_MISMATCH();
    error ALREADY_REGISTERED();
    error EPOCH_NOT_SET();
    error EPOCH_MISMATCH();

    ////////////////////////////////////////////////////////////////////////////////
    // CONSTRUCTOR
    ////////////////////////////////////////////////////////////////////////////////

    /// @notice Initialize the ZK verifier with Oracle and SP1 verifier addresses.
    /// @param _oracle Address of the Oracle contract.
    /// @param _sp1Verifier Address of the SP1 verifier contract.
    /// @param _programVKey The verification key for the SP1 program.
    /// @param _owner The owner of the contract.
    constructor(address _oracle, address _sp1Verifier, bytes32 _programVKey, address _owner) {
        ORACLE = IOracle(_oracle);
        SP1_VERIFIER = ISP1Verifier(_sp1Verifier);
        vKey = _programVKey;
        _initializeOwner(_owner);
    }

    ////////////////////////////////////////////////////////////////////////////////
    // EXTERNAL FUNCTIONS
    ////////////////////////////////////////////////////////////////////////////////

    /// @notice Verify a ZK proof and insert validated data into the Oracle.
    /// @param proofBytes The SP1 proof bytes.
    /// @param publicValues The ABI-encoded public values from the ZK circuit.
    /// @dev The public values must be ABI-encoded as:
    /// abi.encode(bytes32 stateRoot, uint256 epoch, PointResult[], AccountResult[])
    function verifyAndInsert(bytes calldata proofBytes, bytes calldata publicValues) external {
        SP1_VERIFIER.verifyProof(vKey, publicValues, proofBytes);
        ZKOutput memory output = _decodePublicValues(publicValues);
        _validateStateRoot(output.epoch, output.stateRoot);

        for (uint256 i; i < output.pointResults.length; i++) {
            _insertPoint(output.pointResults[i], output.epoch);
        }

        for (uint256 i; i < output.accountResults.length; i++) {
            _insertAccountData(output.accountResults[i], output.epoch);
        }
    }

    /// @notice Update the program verification key.
    /// @param newVKey The new program verification key.
    function updateProgramVKey(bytes32 newVKey) external onlyOwner {
        vKey = newVKey;
    }

    ////////////////////////////////////////////////////////////////////////////////
    // INTERNAL FUNCTIONS
    ////////////////////////////////////////////////////////////////////////////////

    /// @notice Decode the ABI-encoded public values from the ZK circuit.
    /// @param publicValues The raw public values bytes.
    /// @return output The decoded ZK output struct.
    function _decodePublicValues(bytes calldata publicValues) internal pure returns (ZKOutput memory output) {
        // Skip the first 32 bytes (offset pointer from struct encoding)
        (output.stateRoot, output.epoch, output.pointResults, output.accountResults) =
            abi.decode(publicValues[32:], (bytes32, uint256, PointResult[], AccountResult[]));
    }

    /// @notice Validate that the state root matches the Oracle's stored epoch block.
    /// @param epoch The epoch to validate.
    /// @param stateRoot The state root from the ZK proof.
    function _validateStateRoot(uint256 epoch, bytes32 stateRoot) internal view {
        StateProofVerifier.BlockHeader memory storedBlock = ORACLE.epochBlockNumber(epoch);

        require(storedBlock.number != 0, EPOCH_NOT_SET());
        require(storedBlock.stateRootHash == stateRoot, STATE_ROOT_MISMATCH());
    }

    /// @notice Insert verified point data into the Oracle.
    /// @param result The point result from the ZK proof.
    /// @param epoch The epoch for this data (used for validation).
    function _insertPoint(PointResult memory result, uint256 epoch) internal {
        require(result.epoch == epoch, EPOCH_MISMATCH());

        // Prevent duplicate insertion
        IOracle.Point memory existingPoint = ORACLE.pointByEpoch(result.gauge, result.epoch);
        require(existingPoint.lastUpdate == 0, ALREADY_REGISTERED());

        uint256 bias = result.bias;
        // Add 1 wei if bias is 0 to prevent rollover issues (matching MPT verifier behavior)
        if (bias == 0) bias = 1;

        ORACLE.insertPoint(result.gauge, result.epoch, IOracle.Point({bias: bias, lastUpdate: block.timestamp}));
    }

    /// @notice Insert verified account data into the Oracle.
    /// @param result The account result from the ZK proof.
    /// @param epoch The epoch for this data.
    function _insertAccountData(AccountResult memory result, uint256 epoch) internal {
        require(result.epoch == epoch, EPOCH_MISMATCH());

        // Prevent duplicate insertion
        IOracle.VotedSlope memory existingSlope = ORACLE.votedSlopeByEpoch(result.account, result.gauge, epoch);
        require(existingSlope.lastUpdate == 0, ALREADY_REGISTERED());

        ORACLE.insertAddressEpochData(
            result.account,
            result.gauge,
            epoch,
            IOracle.VotedSlope({
                slope: result.slope, end: result.end, lastVote: result.lastVote, lastUpdate: block.timestamp
            })
        );
    }
}
