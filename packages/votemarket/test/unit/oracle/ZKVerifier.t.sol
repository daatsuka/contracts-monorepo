// SPDX-License-Identifier: GPL-3.0-only
pragma solidity 0.8.28;

import {Test} from "@forge-std/src/Test.sol";
import {IOracle} from "src/interfaces/IOracle.sol";
import {Oracle} from "src/oracle/Oracle.sol";
import {ZKVerifier} from "src/verifiers/ZKVerifier.sol";
import {StateProofVerifier} from "src/utils/StateProofVerifier.sol";
import {MockSP1Verifier} from "test/mocks/MockSP1Verifier.sol";

/// @title ZKVerifierTest
/// @notice Unit tests for the ZKVerifier contract.
contract ZKVerifierTest is Test {
    Oracle public oracle;
    IOracle public oracleInterface;
    ZKVerifier public zkVerifier;
    MockSP1Verifier public mockSP1Verifier;

    bytes32 internal constant PROGRAM_VKEY = keccak256("test-program-vkey");
    bytes32 internal constant STATE_ROOT = keccak256("test-state-root");

    address internal constant GAUGE_1 = address(0x1111111111111111111111111111111111111111);
    address internal constant GAUGE_2 = address(0x2222222222222222222222222222222222222222);
    address internal constant ACCOUNT_1 = address(0xaAaAaAaaAaAaAaaAaAAAAAAAAaaaAaAaAaaAaaAa);
    address internal constant ACCOUNT_2 = address(0xbBbBBBBbbBBBbbbBbbBbbbbBBbBbbbbBbBbbBBbB);

    uint256 internal epoch;

    /// @dev Encode public values in the format expected by ZKVerifier.
    /// The SP1 circuit uses `PublicValues::abi_encode()` which wraps the struct
    /// with an offset pointer. This helper replicates that format.
    function _encodePublicValues(
        bytes32 stateRoot,
        uint256 _epoch,
        ZKVerifier.PointResult[] memory pointResults,
        ZKVerifier.AccountResult[] memory accountResults
    ) internal pure returns (bytes memory) {
        bytes memory innerData = abi.encode(stateRoot, _epoch, pointResults, accountResults);
        // Prepend with offset (32 bytes pointing to start of data)
        return abi.encodePacked(uint256(32), innerData);
    }

    function setUp() public {
        // Set a deterministic timestamp for epoch calculation
        vm.warp(1700000000); // Some timestamp
        epoch = block.timestamp / 1 weeks * 1 weeks;

        // Deploy Oracle
        oracle = new Oracle(address(this));
        oracleInterface = IOracle(address(oracle));

        // Deploy Mock SP1 Verifier
        mockSP1Verifier = new MockSP1Verifier();

        // Deploy ZKVerifier
        zkVerifier = new ZKVerifier(address(oracle), address(mockSP1Verifier), PROGRAM_VKEY, address(this));

        // Authorize ZKVerifier as a data provider
        oracle.setAuthorizedDataProvider(address(zkVerifier));
        oracle.setAuthorizedBlockNumberProvider(address(this));

        // Set up the epoch block in Oracle (required for insertions)
        oracle.insertBlockNumber(
            epoch,
            StateProofVerifier.BlockHeader({
                hash: keccak256("block-hash"), stateRootHash: STATE_ROOT, number: 12345678, timestamp: epoch
            })
        );
    }

    ////////////////////////////////////////////////////////////////////////////////////
    // SETUP TESTS
    ////////////////////////////////////////////////////////////////////////////////////

    function testInitialSetup() public view {
        assertEq(address(zkVerifier.ORACLE()), address(oracle));
        assertEq(address(zkVerifier.SP1_VERIFIER()), address(mockSP1Verifier));
        assertEq(zkVerifier.vKey(), PROGRAM_VKEY);
    }

    ////////////////////////////////////////////////////////////////////////////////////
    // POINT DATA TESTS
    ////////////////////////////////////////////////////////////////////////////////////

    function testVerifyAndInsertPointData() public {
        // Create point results
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](1);
        pointResults[0] = ZKVerifier.PointResult({gauge: GAUGE_1, epoch: epoch, bias: 1000 ether});

        // Empty account results
        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](0);

        // Encode public values
        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);

        // Mock proof bytes
        bytes memory proofBytes = abi.encode("valid-proof");

        // Verify and insert
        zkVerifier.verifyAndInsert(proofBytes, publicValues);

        // Check the data was inserted
        IOracle.Point memory point = oracleInterface.pointByEpoch(GAUGE_1, epoch);
        assertEq(point.bias, 1000 ether);
        assertGt(point.lastUpdate, 0);
    }

    function testVerifyAndInsertMultiplePointData() public {
        // Create multiple point results
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](2);
        pointResults[0] = ZKVerifier.PointResult({gauge: GAUGE_1, epoch: epoch, bias: 1000 ether});
        pointResults[1] = ZKVerifier.PointResult({gauge: GAUGE_2, epoch: epoch, bias: 2000 ether});

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](0);

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        zkVerifier.verifyAndInsert(proofBytes, publicValues);

        // Check both gauges
        IOracle.Point memory point1 = oracleInterface.pointByEpoch(GAUGE_1, epoch);
        IOracle.Point memory point2 = oracleInterface.pointByEpoch(GAUGE_2, epoch);
        assertEq(point1.bias, 1000 ether);
        assertEq(point2.bias, 2000 ether);
    }

    function testPointDataZeroBiasBecomesOne() public {
        // When bias is 0, it should be set to 1 to prevent rollover issues
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](1);
        pointResults[0] = ZKVerifier.PointResult({gauge: GAUGE_1, epoch: epoch, bias: 0});

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](0);

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        zkVerifier.verifyAndInsert(proofBytes, publicValues);

        IOracle.Point memory point = oracleInterface.pointByEpoch(GAUGE_1, epoch);
        assertEq(point.bias, 1);
    }

    ////////////////////////////////////////////////////////////////////////////////////
    // ACCOUNT DATA TESTS
    ////////////////////////////////////////////////////////////////////////////////////

    function testVerifyAndInsertAccountData() public {
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](0);

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](1);
        accountResults[0] = ZKVerifier.AccountResult({
            account: ACCOUNT_1,
            gauge: GAUGE_1,
            epoch: epoch,
            slope: 100,
            end: epoch + 52 weeks, // 1 year lock
            lastVote: epoch - 1 weeks
        });

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        zkVerifier.verifyAndInsert(proofBytes, publicValues);

        IOracle.VotedSlope memory slope = oracleInterface.votedSlopeByEpoch(ACCOUNT_1, GAUGE_1, epoch);
        assertEq(slope.slope, 100);
        assertEq(slope.end, epoch + 52 weeks);
        assertEq(slope.lastVote, epoch - 1 weeks);
        assertGt(slope.lastUpdate, 0);
    }

    function testVerifyAndInsertMultipleAccountData() public {
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](0);

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](2);
        accountResults[0] = ZKVerifier.AccountResult({
            account: ACCOUNT_1,
            gauge: GAUGE_1,
            epoch: epoch,
            slope: 100,
            end: epoch + 52 weeks,
            lastVote: epoch - 1 weeks
        });
        accountResults[1] = ZKVerifier.AccountResult({
            account: ACCOUNT_2,
            gauge: GAUGE_1,
            epoch: epoch,
            slope: 200,
            end: epoch + 26 weeks,
            lastVote: epoch - 2 weeks
        });

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        zkVerifier.verifyAndInsert(proofBytes, publicValues);

        IOracle.VotedSlope memory slope1 = oracleInterface.votedSlopeByEpoch(ACCOUNT_1, GAUGE_1, epoch);
        IOracle.VotedSlope memory slope2 = oracleInterface.votedSlopeByEpoch(ACCOUNT_2, GAUGE_1, epoch);

        assertEq(slope1.slope, 100);
        assertEq(slope2.slope, 200);
    }

    ////////////////////////////////////////////////////////////////////////////////////
    // COMBINED DATA TESTS
    ////////////////////////////////////////////////////////////////////////////////////

    function testVerifyAndInsertCombinedData() public {
        // Both point and account data in single proof
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](1);
        pointResults[0] = ZKVerifier.PointResult({gauge: GAUGE_1, epoch: epoch, bias: 1500 ether});

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](1);
        accountResults[0] = ZKVerifier.AccountResult({
            account: ACCOUNT_1,
            gauge: GAUGE_1,
            epoch: epoch,
            slope: 150,
            end: epoch + 52 weeks,
            lastVote: epoch - 1 weeks
        });

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        zkVerifier.verifyAndInsert(proofBytes, publicValues);

        IOracle.Point memory point = oracleInterface.pointByEpoch(GAUGE_1, epoch);
        IOracle.VotedSlope memory slope = oracleInterface.votedSlopeByEpoch(ACCOUNT_1, GAUGE_1, epoch);

        assertEq(point.bias, 1500 ether);
        assertEq(slope.slope, 150);
    }

    //////////////////////////////////////////////////////////////////////////////////
    // ERROR CASES
    ////////////////////////////////////////////////////////////////////////////////////

    function testRevertOnInvalidProof() public {
        // Configure mock to reject proofs
        mockSP1Verifier.setShouldRevert(true);

        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](1);
        pointResults[0] = ZKVerifier.PointResult({gauge: GAUGE_1, epoch: epoch, bias: 1000 ether});

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](0);

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("invalid-proof");

        vm.expectRevert(MockSP1Verifier.INVALID_PROOF.selector);
        zkVerifier.verifyAndInsert(proofBytes, publicValues);
    }

    function testRevertOnStateRootMismatch() public {
        bytes32 wrongStateRoot = keccak256("wrong-state-root");

        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](1);
        pointResults[0] = ZKVerifier.PointResult({gauge: GAUGE_1, epoch: epoch, bias: 1000 ether});

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](0);

        bytes memory publicValues = _encodePublicValues(wrongStateRoot, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        vm.expectRevert(ZKVerifier.STATE_ROOT_MISMATCH.selector);
        zkVerifier.verifyAndInsert(proofBytes, publicValues);
    }

    function testRevertOnEpochNotSet() public {
        uint256 unsetEpoch = epoch + 52 weeks; // Far future epoch not set in Oracle

        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](1);
        pointResults[0] = ZKVerifier.PointResult({gauge: GAUGE_1, epoch: unsetEpoch, bias: 1000 ether});

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](0);

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, unsetEpoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        vm.expectRevert(ZKVerifier.EPOCH_NOT_SET.selector);
        zkVerifier.verifyAndInsert(proofBytes, publicValues);
    }

    function testRevertOnDuplicatePointData() public {
        // First insertion succeeds
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](1);
        pointResults[0] = ZKVerifier.PointResult({gauge: GAUGE_1, epoch: epoch, bias: 1000 ether});

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](0);

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        zkVerifier.verifyAndInsert(proofBytes, publicValues);

        // Second insertion for same gauge/epoch should fail
        vm.expectRevert(ZKVerifier.ALREADY_REGISTERED.selector);
        zkVerifier.verifyAndInsert(proofBytes, publicValues);
    }

    function testRevertOnDuplicateAccountData() public {
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](0);

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](1);
        accountResults[0] = ZKVerifier.AccountResult({
            account: ACCOUNT_1,
            gauge: GAUGE_1,
            epoch: epoch,
            slope: 100,
            end: epoch + 52 weeks,
            lastVote: epoch - 1 weeks
        });

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        // First insertion succeeds
        zkVerifier.verifyAndInsert(proofBytes, publicValues);

        // Second insertion for same account/gauge/epoch should fail
        vm.expectRevert(ZKVerifier.ALREADY_REGISTERED.selector);
        zkVerifier.verifyAndInsert(proofBytes, publicValues);
    }

    function testRevertOnAccountEpochMismatch() public {
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](0);

        // AccountResult has a different epoch than the output epoch
        uint256 wrongEpoch = epoch + 1 weeks;
        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](1);
        accountResults[0] = ZKVerifier.AccountResult({
            account: ACCOUNT_1,
            gauge: GAUGE_1,
            epoch: wrongEpoch, // Mismatched epoch
            slope: 100,
            end: epoch + 52 weeks,
            lastVote: epoch - 1 weeks
        });

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        vm.expectRevert(ZKVerifier.EPOCH_MISMATCH.selector);
        zkVerifier.verifyAndInsert(proofBytes, publicValues);
    }

    function testRevertUnauthorizedDataProvider() public {
        // Deploy a new ZKVerifier that's NOT authorized
        ZKVerifier unauthorizedVerifier =
            new ZKVerifier(address(oracle), address(mockSP1Verifier), PROGRAM_VKEY, address(this));

        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](1);
        pointResults[0] = ZKVerifier.PointResult({gauge: GAUGE_1, epoch: epoch, bias: 1000 ether});

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](0);

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        vm.expectRevert(Oracle.NOT_AUTHORIZED_DATA_PROVIDER.selector);
        unauthorizedVerifier.verifyAndInsert(proofBytes, publicValues);
    }

    ////////////////////////////////////////////////////////////////////////////////
    // PENDLE SUPPORT TESTS (lastVote = 0)
    ////////////////////////////////////////////////////////////////////////////////

    function testPendleAccountDataWithZeroLastVote() public {
        // Pendle doesn't have last_vote, so it should be 0
        ZKVerifier.PointResult[] memory pointResults = new ZKVerifier.PointResult[](0);

        ZKVerifier.AccountResult[] memory accountResults = new ZKVerifier.AccountResult[](1);
        accountResults[0] = ZKVerifier.AccountResult({
            account: ACCOUNT_1,
            gauge: GAUGE_1,
            epoch: epoch,
            slope: 100,
            end: epoch + 52 weeks,
            lastVote: 0 // Pendle doesn't have this
        });

        bytes memory publicValues = _encodePublicValues(STATE_ROOT, epoch, pointResults, accountResults);
        bytes memory proofBytes = abi.encode("valid-proof");

        zkVerifier.verifyAndInsert(proofBytes, publicValues);

        IOracle.VotedSlope memory slope = oracleInterface.votedSlopeByEpoch(ACCOUNT_1, GAUGE_1, epoch);
        assertEq(slope.lastVote, 0);
        assertEq(slope.slope, 100);
    }
}
