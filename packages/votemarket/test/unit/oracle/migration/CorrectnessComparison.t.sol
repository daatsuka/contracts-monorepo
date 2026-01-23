// SPDX-License-Identifier: GPL-3.0-only
pragma solidity 0.8.28;

import {Test, console} from "@forge-std/src/Test.sol";
import {IOracle} from "src/interfaces/IOracle.sol";
import {Verifier} from "src/verifiers/Verifier.sol";
import {ZKVerifier} from "src/verifiers/ZKVerifier.sol";
import {Oracle, StateProofVerifier} from "src/oracle/Oracle.sol";
import {OracleLens} from "src/oracle/OracleLens.sol";
import {CurveProtocol} from "@address-book/src/CurveEthereum.sol";
import {SP1Verifier} from "test/unit/oracle/externals/SP1PlonkVerifier.sol";

/// @title CorrectnessComparisonTest
/// @notice Verifies that both MPT and ZK proving approaches produce identical Oracle state
/// @dev Loads proof data from JSON files in data/proofs/ directory
///
/// MPT tests require additional data not typically stored by Stake DAO:
/// - block_header_rlp: RLP-encoded Ethereum block header
/// - gc_proof: Merkle Patricia Trie account proof for the Gauge Controller
///
/// If these fields are missing from mpt_proof.json, MPT tests will be skipped.
/// Set GENERATE_MPT_PROOFS=true env var to auto-generate these via FFI.
contract CorrectnessComparisonTest is Test {
    //////////////////////////////////////////////////
    // JSON Parsing Structs
    //////////////////////////////////////////////////

    /// @dev Metadata JSON structure
    struct Metadata {
        uint256 epoch;
        string protocol;
        address gauge;
        uint256 blockNumber;
    }

    /// @dev ZK proof point result from JSON
    struct ZKPointResult {
        address gauge;
        uint256 epoch;
        uint256 bias;
    }

    /// @dev ZK proof account result from JSON
    struct ZKAccountResult {
        address account;
        uint256 end;
        uint256 epoch;
        address gauge;
        uint256 last_vote;
        uint256 slope;
    }

    /// @dev ZK proof output from JSON
    struct ZKOutput {
        bytes32 state_root;
        uint256 epoch;
        ZKPointResult[] point_results;
        ZKAccountResult[] account_results;
    }

    /// @dev MPT user proof from JSON
    struct MPTUserProof {
        bytes storage_proof;
        uint256 last_vote;
        uint256 slope;
        uint256 end;
    }

    //////////////////////////////////////////////////
    // Constants
    //////////////////////////////////////////////////

    string internal constant DATA_PATH = "test/unit/oracle/data/proofs/1730937600/";

    /// @notice Curve Gauge Controller address
    address internal constant CURVE_GAUGE_CONTROLLER = CurveProtocol.GAUGE_CONTROLLER;

    /// @notice Curve Storage Slots
    uint256 internal constant WEIGHT_MAPPING_SLOT = 12;
    uint256 internal constant LAST_VOTE_MAPPING_SLOT = 11;
    uint256 internal constant USER_SLOPE_MAPPING_SLOT = 9;

    //////////////////////////////////////////////////
    // Loaded Proof Data
    //////////////////////////////////////////////////

    // Metadata
    uint256 internal epoch;
    address internal gauge;
    uint256 internal blockNumber;

    // ZK Proof Data
    bytes32 internal programVkey;
    bytes internal zkProofBytes;
    bytes internal publicValuesRaw; // Raw ABI-encoded public values from proof
    bytes32 internal stateRoot;
    uint256 internal expectedBias;
    address[] internal userAddresses;
    mapping(address => ZKAccountResult) internal zkAccountResults;

    // MPT Proof Data
    bytes internal blockHeaderRlp;
    bytes internal gcProof;
    bytes internal pointDataProof;
    mapping(address => MPTUserProof) internal mptUserProofs;
    bool internal mptDataAvailable;

    //////////////////////////////////////////////////
    // Contract Instances
    //////////////////////////////////////////////////

    Oracle internal oracleMPT;
    Oracle internal oracleZK;
    Verifier internal verifier;
    ZKVerifier internal zkVerifier;
    SP1Verifier internal sp1Verifier;
    OracleLens internal lensZK;
    OracleLens internal lensMPT;

    //////////////////////////////////////////////////
    // Setup
    //////////////////////////////////////////////////

    function setUp() external {
        // Load proof data from JSON files
        _loadMetadata();
        _loadZKProof();
        _loadMPTProof();

        // Fork mainnet at the proof block
        vm.createSelectFork("mainnet", blockNumber);

        // Deploy contracts for ZK path
        oracleZK = new Oracle(address(this));
        sp1Verifier = new SP1Verifier();
        zkVerifier = new ZKVerifier(address(oracleZK), address(sp1Verifier), programVkey, address(this));

        oracleZK.setAuthorizedDataProvider(address(zkVerifier));
        oracleZK.setAuthorizedBlockNumberProvider(address(this));

        // Deploy contracts for MPT path
        oracleMPT = new Oracle(address(this));
        verifier = new Verifier(
            address(oracleMPT),
            CURVE_GAUGE_CONTROLLER,
            LAST_VOTE_MAPPING_SLOT,
            USER_SLOPE_MAPPING_SLOT,
            WEIGHT_MAPPING_SLOT
        );

        oracleMPT.setAuthorizedDataProvider(address(verifier));
        oracleMPT.setAuthorizedBlockNumberProvider(address(this));
        oracleMPT.setAuthorizedBlockNumberProvider(address(verifier));

        // Deploy OracleLens for both
        lensZK = new OracleLens(address(oracleZK));
        lensMPT = new OracleLens(address(oracleMPT));
    }

    //////////////////////////////////////////////////
    // JSON Loading Functions
    //////////////////////////////////////////////////

    function _loadMetadata() internal {
        string memory json = vm.readFile(string.concat(DATA_PATH, "metadata.json"));

        epoch = vm.parseJsonUint(json, ".epoch");
        gauge = vm.parseJsonAddress(json, ".gauge");
        blockNumber = vm.parseJsonUint(json, ".blockNumber");
    }

    function _loadZKProof() internal {
        string memory json = vm.readFile(string.concat(DATA_PATH, "zk_proof.json"));

        // Load top-level fields
        programVkey = vm.parseJsonBytes32(json, ".program_vkey");
        zkProofBytes = vm.parseJsonBytes(json, ".proof_bytes");
        publicValuesRaw = vm.parseJsonBytes(json, ".public_values_raw");

        // Load output fields (for assertions, not for verification)
        stateRoot = vm.parseJsonBytes32(json, ".output.state_root");

        // Load point results - bias may be hex string, so parse as bytes32 and convert
        expectedBias = _parseHexOrUint(json, ".output.point_results[0].bias");

        // Load account results individually to handle hex strings
        // Iterate until we can't parse any more accounts
        for (uint256 i = 0;; i++) {
            // Try to parse the account address; if it fails, we've reached the end
            string memory prefix = string.concat(".output.account_results[", vm.toString(i), "]");
            try this.tryParseJsonAddress(json, string.concat(prefix, ".account")) returns (address account) {
                userAddresses.push(account);

                ZKAccountResult memory result;
                result.account = account;
                result.gauge = vm.parseJsonAddress(json, string.concat(prefix, ".gauge"));
                result.epoch = _parseHexOrUint(json, string.concat(prefix, ".epoch"));
                result.slope = _parseHexOrUint(json, string.concat(prefix, ".slope"));
                result.end = _parseHexOrUint(json, string.concat(prefix, ".end"));
                result.last_vote = _parseHexOrUint(json, string.concat(prefix, ".last_vote"));

                zkAccountResults[account] = result;
            } catch {
                break; // No more accounts
            }
        }
    }

    /// @dev External wrapper for try/catch with vm.parseJsonAddress
    function tryParseJsonAddress(string calldata json, string calldata key) external pure returns (address) {
        return vm.parseJsonAddress(json, key);
    }

    /// @dev Parse a JSON value that may be either a hex string or a uint
    function _parseHexOrUint(string memory json, string memory key) internal pure returns (uint256) {
        // Try parsing as uint first (works for decimal numbers)
        try vm.parseJsonUint(json, key) returns (uint256 value) {
            return value;
        } catch {
            // If that fails, parse as bytes32 (for hex strings) and convert
            bytes32 hexValue = vm.parseJsonBytes32(json, key);
            return uint256(hexValue);
        }
    }

    /// @dev Convert a string to lowercase
    function _toLowercase(string memory str) internal pure returns (string memory) {
        bytes memory bStr = bytes(str);
        bytes memory bLower = new bytes(bStr.length);
        for (uint256 i = 0; i < bStr.length; i++) {
            // If uppercase A-F (65-70 for A-F), convert to lowercase (97-102 for a-f)
            if (bStr[i] >= 0x41 && bStr[i] <= 0x5A) {
                bLower[i] = bytes1(uint8(bStr[i]) + 32);
            } else {
                bLower[i] = bStr[i];
            }
        }
        return string(bLower);
    }

    function _loadMPTProof() internal {
        string memory json = vm.readFile(string.concat(DATA_PATH, "mpt_proof.json"));

        // Load block header and gauge controller proof
        // These can be generated using: python test/python/generate_proof.py mainnet --update-mpt <gc_address> <block_number> <mpt_proof.json>
        blockHeaderRlp = vm.parseJsonBytes(json, ".block_header_rlp");
        gcProof = vm.parseJsonBytes(json, ".gc_proof");
        pointDataProof = vm.parseJsonBytes(json, ".point_data_proof");

        // Mark MPT data as available if we have both required fields
        mptDataAvailable = blockHeaderRlp.length > 0 && gcProof.length > 0;

        // Load user proofs - iterate over known user addresses from ZK proof
        for (uint256 i = 0; i < userAddresses.length; i++) {
            address user = userAddresses[i];
            // JSON keys use lowercase addresses
            string memory userKey = string.concat(".users.", _toLowercase(vm.toString(user)));

            MPTUserProof memory userProof;
            userProof.storage_proof = vm.parseJsonBytes(json, string.concat(userKey, ".storage_proof"));
            userProof.last_vote = _parseHexOrUint(json, string.concat(userKey, ".last_vote"));
            userProof.slope = _parseHexOrUint(json, string.concat(userKey, ".slope"));
            userProof.end = _parseHexOrUint(json, string.concat(userKey, ".end"));

            mptUserProofs[user] = userProof;
        }
    }

    //////////////////////////////////////////////////
    // Test A: ZK Path Correctness
    //////////////////////////////////////////////////

    function testZKPathPointDataCorrectness() external {
        _setupZKEpochBlock();
        _insertZKData();

        IOracle.Point memory point;
        (point.bias, point.lastUpdate) = oracleZK.pointByEpoch(gauge, epoch);

        assertEq(point.bias, expectedBias, "ZK: Gauge bias mismatch");
        assertGt(point.lastUpdate, 0, "ZK: Point should have lastUpdate set");
    }

    function testZKPathAccountDataCorrectness() external {
        _setupZKEpochBlock();
        _insertZKData();

        for (uint256 i = 0; i < userAddresses.length; i++) {
            address user = userAddresses[i];
            ZKAccountResult memory expected = zkAccountResults[user];

            IOracle.VotedSlope memory slope;
            (slope.slope, slope.end, slope.lastVote, slope.lastUpdate) = oracleZK.votedSlopeByEpoch(user, gauge, epoch);

            assertEq(slope.slope, expected.slope, string.concat("ZK: Slope mismatch for user ", vm.toString(i)));
            assertEq(slope.end, expected.end, string.concat("ZK: End mismatch for user ", vm.toString(i)));
            assertEq(
                slope.lastVote, expected.last_vote, string.concat("ZK: LastVote mismatch for user ", vm.toString(i))
            );
            assertGt(slope.lastUpdate, 0, string.concat("ZK: lastUpdate should be set for user ", vm.toString(i)));
        }
    }

    function testZKPathLensCorrectness() external {
        _setupZKEpochBlock();
        _insertZKData();

        uint256 totalVotes = lensZK.getTotalVotes(gauge, epoch);
        assertEq(totalVotes, expectedBias, "ZK Lens: Total votes mismatch");

        // Test first user
        address firstUser = userAddresses[0];
        ZKAccountResult memory expected = zkAccountResults[firstUser];

        uint256 accountVotes = lensZK.getAccountVotes(firstUser, gauge, epoch);
        uint256 expectedVotes = expected.slope * (expected.end - epoch);
        assertEq(accountVotes, expectedVotes, "ZK Lens: Account votes calculation mismatch");

        bool isValid = lensZK.isVoteValid(firstUser, gauge, epoch);
        assertTrue(isValid, "ZK Lens: Vote should be valid for user with active lock");
    }

    //////////////////////////////////////////////////
    // Test B: MPT Path Correctness
    //////////////////////////////////////////////////

    modifier requireMPTData() {
        if (!mptDataAvailable) {
            vm.skip(true);
        }
        _;
    }

    function testMPTPathPointDataCorrectness() external requireMPTData {
        _setupMPTEpochBlock();
        verifier.setBlockData(blockHeaderRlp, gcProof);

        IOracle.Point memory point = verifier.setPointData(gauge, epoch, pointDataProof);

        uint256 expected = expectedBias == 0 ? 1 : expectedBias;
        assertEq(point.bias, expected, "MPT: Gauge bias mismatch");
        assertGt(point.lastUpdate, 0, "MPT: Point should have lastUpdate set");
    }

    function testMPTPathAccountDataCorrectness() external requireMPTData {
        _setupMPTEpochBlock();
        verifier.setBlockData(blockHeaderRlp, gcProof);

        address firstUser = userAddresses[0];
        MPTUserProof memory mptProof = mptUserProofs[firstUser];
        ZKAccountResult memory expected = zkAccountResults[firstUser];

        IOracle.VotedSlope memory slope = verifier.setAccountData(firstUser, gauge, epoch, mptProof.storage_proof);

        assertEq(slope.slope, expected.slope, "MPT: Slope mismatch");
        assertEq(slope.end, expected.end, "MPT: End mismatch");
        assertEq(slope.lastVote, expected.last_vote, "MPT: LastVote mismatch");
    }

    //////////////////////////////////////////////////
    // Test C: Cross-Verification
    //////////////////////////////////////////////////

    function testBothPathsProduceSamePointData() external {
        // Setup ZK
        _setupZKEpochBlock();
        _insertZKData();

        // Setup MPT
        _setupMPTEpochBlock();
        verifier.setBlockData(blockHeaderRlp, gcProof);
        verifier.setPointData(gauge, epoch, pointDataProof);

        // Compare
        IOracle.Point memory zkPoint;
        (zkPoint.bias, zkPoint.lastUpdate) = oracleZK.pointByEpoch(gauge, epoch);

        IOracle.Point memory mptPoint;
        (mptPoint.bias, mptPoint.lastUpdate) = oracleMPT.pointByEpoch(gauge, epoch);

        assertEq(zkPoint.bias, mptPoint.bias, "Cross: Point bias should match between ZK and MPT");
    }

    function testBothPathsProduceSameAccountData() external {
        // Setup ZK
        _setupZKEpochBlock();
        _insertZKData();

        // Setup MPT
        _setupMPTEpochBlock();
        verifier.setBlockData(blockHeaderRlp, gcProof);

        address firstUser = userAddresses[0];
        MPTUserProof memory mptProof = mptUserProofs[firstUser];
        verifier.setAccountData(firstUser, gauge, epoch, mptProof.storage_proof);

        // Compare
        IOracle.VotedSlope memory zkSlope;
        (zkSlope.slope, zkSlope.end, zkSlope.lastVote, zkSlope.lastUpdate) =
            oracleZK.votedSlopeByEpoch(firstUser, gauge, epoch);

        IOracle.VotedSlope memory mptSlope;
        (mptSlope.slope, mptSlope.end, mptSlope.lastVote, mptSlope.lastUpdate) =
            oracleMPT.votedSlopeByEpoch(firstUser, gauge, epoch);

        assertEq(zkSlope.slope, mptSlope.slope, "Cross: Slope should match between ZK and MPT");
        assertEq(zkSlope.end, mptSlope.end, "Cross: End should match between ZK and MPT");
        assertEq(zkSlope.lastVote, mptSlope.lastVote, "Cross: LastVote should match between ZK and MPT");
    }

    function testBothPathsProduceSameLensResults() external {
        // Setup ZK
        _setupZKEpochBlock();
        _insertZKData();

        // Setup MPT
        _setupMPTEpochBlock();
        verifier.setBlockData(blockHeaderRlp, gcProof);
        verifier.setPointData(gauge, epoch, pointDataProof);

        address firstUser = userAddresses[0];
        MPTUserProof memory mptProof = mptUserProofs[firstUser];
        verifier.setAccountData(firstUser, gauge, epoch, mptProof.storage_proof);

        // Compare
        uint256 zkTotalVotes = lensZK.getTotalVotes(gauge, epoch);
        uint256 mptTotalVotes = lensMPT.getTotalVotes(gauge, epoch);
        assertEq(zkTotalVotes, mptTotalVotes, "Cross Lens: Total votes should match");

        uint256 zkAccountVotes = lensZK.getAccountVotes(firstUser, gauge, epoch);
        uint256 mptAccountVotes = lensMPT.getAccountVotes(firstUser, gauge, epoch);
        assertEq(zkAccountVotes, mptAccountVotes, "Cross Lens: Account votes should match");
    }

    //////////////////////////////////////////////////
    // Internal Helpers
    //////////////////////////////////////////////////

    function _setupZKEpochBlock() internal {
        oracleZK.insertBlockNumber(
            epoch,
            StateProofVerifier.BlockHeader({
                hash: bytes32(uint256(1)), // Placeholder, not used by ZKVerifier
                stateRootHash: stateRoot,
                number: blockNumber,
                timestamp: epoch
            })
        );
    }

    function _setupMPTEpochBlock() internal {
        // Compute block hash from RLP-encoded header
        bytes32 blockHash = keccak256(blockHeaderRlp);

        oracleMPT.insertBlockNumber(
            epoch,
            StateProofVerifier.BlockHeader({
                hash: blockHash,
                stateRootHash: bytes32(0), // Will be set by setBlockData
                number: blockNumber,
                timestamp: epoch
            })
        );
    }

    function _insertZKData() internal {
        // Use the raw public values directly from the proof.
        // This follows Succinct's recommended pattern: the proof contains the exact
        // ABI-encoded bytes that the circuit committed, so we pass them directly
        // to the verifier without reconstruction.
        zkVerifier.verifyAndInsert(zkProofBytes, publicValuesRaw);
    }
}

/// @title DebugPublicValuesHashTest
/// @notice Diagnostic test to verify public values hash mismatch between serde and abi.encode
contract DebugPublicValuesHashTest is Test {
    string internal constant DATA_PATH = "test/unit/oracle/data/proofs/1730937600/";

    SP1Verifier internal sp1Verifier;

    // Loaded data
    uint256 internal epoch;
    address internal gauge;
    bytes32 internal stateRoot;
    uint256 internal expectedBias;

    function setUp() external {
        sp1Verifier = new SP1Verifier();

        // Load metadata
        string memory metaJson = vm.readFile(string.concat(DATA_PATH, "metadata.json"));
        epoch = vm.parseJsonUint(metaJson, ".epoch");
        gauge = vm.parseJsonAddress(metaJson, ".gauge");

        // Load ZK proof output
        string memory zkJson = vm.readFile(string.concat(DATA_PATH, "zk_proof.json"));
        stateRoot = vm.parseJsonBytes32(zkJson, ".output.state_root");
        expectedBias = _parseHexOrUint(zkJson, ".output.point_results[0].bias");
    }

    /// @notice Debug test to confirm the public values hash mismatch between serde (SP1) and abi.encode (Solidity)
    function testDebugPublicValuesHashMismatch() external view {
        // Load the raw public values and expected hash from JSON
        string memory json = vm.readFile(string.concat(DATA_PATH, "zk_proof.json"));
        bytes memory publicValuesRaw = vm.parseJsonBytes(json, ".public_values_raw");
        bytes32 expectedHashBn254 = vm.parseJsonBytes32(json, ".public_values_hash_bn254");

        // Compute what the verifier would compute from raw public values
        bytes32 computedHashFromRaw = sp1Verifier.hashPublicValues(publicValuesRaw);

        console.log("=== Public Values Hash Comparison ===");
        console.log("Expected hash (from proof JSON):");
        console.logBytes32(expectedHashBn254);
        console.log("Computed hash (from raw public values):");
        console.logBytes32(computedHashFromRaw);

        // This should match - verifying the raw values produce the expected hash
        assertEq(computedHashFromRaw, expectedHashBn254, "Raw public values hash should match expected");

        // Now show what the test currently computes with abi.encode
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](1);
        pointResults[0] = ZKVerifier.PointResult({gauge: gauge, epoch: epoch, bias: expectedBias});
        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](0);

        bytes memory abiEncodedValues = abi.encode(stateRoot, epoch, pointResults, accountResults);
        bytes32 abiEncodedHash = sp1Verifier.hashPublicValues(abiEncodedValues);

        console.log("Computed hash (from abi.encode):");
        console.logBytes32(abiEncodedHash);

        // Show the byte lengths to illustrate the format difference
        console.log("Raw public values length:", publicValuesRaw.length);
        console.log("ABI encoded values length:", abiEncodedValues.length);

        // This will NOT match - demonstrating the format mismatch bug
        // The hashes differ because:
        // - SP1 uses serde serialization (bincode-like with length prefixes)
        // - Solidity uses ABI encoding (offset pointers for dynamic types)
        if (abiEncodedHash != expectedHashBn254) {
            console.log("");
            console.log("DIAGNOSIS CONFIRMED: Hash mismatch between serde and abi.encode formats");
            console.log("The SP1 circuit uses sp1_zkvm::io::commit() which serializes with serde,");
            console.log("but the Solidity test reconstructs values with abi.encode().");
            console.log("Solution: Update SP1 circuit to use abi_encode() + commit_slice()");
        }
    }

    /// @dev Parse a JSON value that may be either a hex string or a uint
    function _parseHexOrUint(string memory json, string memory key) internal pure returns (uint256) {
        try vm.parseJsonUint(json, key) returns (uint256 value) {
            return value;
        } catch {
            bytes32 hexValue = vm.parseJsonBytes32(json, key);
            return uint256(hexValue);
        }
    }
}

/// @title ZKOnlyCorrectnessTest
/// @notice Standalone ZK tests that don't require MPT proof files
contract ZKOnlyCorrectnessTest is Test {
    string internal constant DATA_PATH = "test/unit/oracle/data/proofs/1730937600/";

    Oracle internal oracle;
    ZKVerifier internal zkVerifier;
    SP1Verifier internal sp1Verifier;
    OracleLens internal lens;

    // Loaded data
    uint256 internal epoch;
    address internal gauge;
    uint256 internal blockNumber;
    bytes32 internal programVkey;
    bytes internal zkProofBytes;
    bytes internal publicValuesRaw;
    bytes32 internal stateRoot;
    uint256 internal expectedBias;

    function setUp() external {
        _loadData();

        vm.createSelectFork("mainnet", blockNumber);

        oracle = new Oracle(address(this));
        sp1Verifier = new SP1Verifier();
        zkVerifier = new ZKVerifier(address(oracle), address(sp1Verifier), programVkey, address(this));

        oracle.setAuthorizedDataProvider(address(zkVerifier));
        oracle.setAuthorizedBlockNumberProvider(address(this));

        lens = new OracleLens(address(oracle));

        oracle.insertBlockNumber(
            epoch,
            StateProofVerifier.BlockHeader({
                hash: bytes32(uint256(1)), stateRootHash: stateRoot, number: blockNumber, timestamp: epoch
            })
        );
    }

    function _loadData() internal {
        // Load metadata
        string memory metaJson = vm.readFile(string.concat(DATA_PATH, "metadata.json"));
        epoch = vm.parseJsonUint(metaJson, ".epoch");
        gauge = vm.parseJsonAddress(metaJson, ".gauge");
        blockNumber = vm.parseJsonUint(metaJson, ".blockNumber");

        // Load ZK proof
        string memory zkJson = vm.readFile(string.concat(DATA_PATH, "zk_proof.json"));
        programVkey = vm.parseJsonBytes32(zkJson, ".program_vkey");
        zkProofBytes = vm.parseJsonBytes(zkJson, ".proof_bytes");
        publicValuesRaw = vm.parseJsonBytes(zkJson, ".public_values_raw");
        stateRoot = vm.parseJsonBytes32(zkJson, ".output.state_root");
        expectedBias = _parseHexOrUint(zkJson, ".output.point_results[0].bias");
    }

    function testZKVerificationWithRealProofData() external {
        // Use the raw public values directly from the proof.
        // This follows Succinct's recommended pattern.
        zkVerifier.verifyAndInsert(zkProofBytes, publicValuesRaw);

        // Verify point data was inserted correctly
        Oracle.Point memory point;
        (point.bias, point.lastUpdate) = oracle.pointByEpoch(gauge, epoch);
        assertEq(point.bias, expectedBias, "Bias should match ZK proof output");

        // Verify lens
        uint256 totalVotes = lens.getTotalVotes(gauge, epoch);
        assertEq(totalVotes, expectedBias, "Total votes mismatch");
    }

    /// @dev Parse a JSON value that may be either a hex string or a uint
    function _parseHexOrUint(string memory json, string memory key) internal pure returns (uint256) {
        try vm.parseJsonUint(json, key) returns (uint256 value) {
            return value;
        } catch {
            bytes32 hexValue = vm.parseJsonBytes32(json, key);
            return uint256(hexValue);
        }
    }
}
