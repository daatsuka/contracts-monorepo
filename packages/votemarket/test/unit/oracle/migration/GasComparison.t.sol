// SPDX-License-Identifier: GPL-3.0-only
pragma solidity 0.8.28;

import {Test, console} from "@forge-std/src/Test.sol";
import {ZKVerifier} from "src/verifiers/ZKVerifier.sol";
import {Oracle, StateProofVerifier} from "src/oracle/Oracle.sol";

/// @title GasComparisonTest
/// @notice Compares gas consumption between MPT-based proofs and ZK-based proofs
/// for both Curve and Balancer protocols.
contract GasComparisonTest is Test {
    ////////////////////////////////////////////////////////////////////////////////
    // CONSTANTS
    ////////////////////////////////////////////////////////////////////////////////

    uint256 constant FORK_BLOCK = 423_918_572;
    address constant SP1_VERIFIER_GATEWAY = 0x3B6041173B80E77f038f3F2C0f9744f04837185e;
    bytes32 constant PROGRAM_VKEY = 0x00448714119471bb39b1dc6372b9e1b43c326a0867d2b14cbab9819bcea6d4ff;
    address constant GOVERNANCE = 0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765;
    address constant MPT_SENDER = 0x90569D8A1cF801709577B24dA526118f0C83Fc75;
    address constant ALL_MIGHT = 0x0000000a3Fc396B89e4c11841B39D9dff85a5D05;

    // Protocol-specific oracles
    address constant CRV_ORACLE = 0x36F5B50D70df3D3E1c7E1BAf06c32119408Ef7D8;
    address constant BAL_ORACLE = 0x000000009f42db5807378c374da13c54C856c29c;

    // Data paths
    string constant DATA_PATH = "test/unit/oracle/data/proofs/1769040000/";

    ////////////////////////////////////////////////////////////////////////////////
    // STRUCTS
    ////////////////////////////////////////////////////////////////////////////////

    struct GasResult {
        uint256 mptGas;
        uint256 zkGas;
    }

    // Note: Fields must be in alphabetical order for vm.parseJson decoding
    struct MPTTransaction {
        bytes calldata_;
        address from;
        address target;
        address to;
    }

    ////////////////////////////////////////////////////////////////////////////////
    // SETUP
    ////////////////////////////////////////////////////////////////////////////////

    function setUp() public {
        vm.createSelectFork("arbitrum", FORK_BLOCK);
    }

    ////////////////////////////////////////////////////////////////////////////////
    // MAIN TEST
    ////////////////////////////////////////////////////////////////////////////////

    function test_gas_comparison() public {
        GasResult memory curveResult = _measureProtocol("curve", CRV_ORACLE);
        GasResult memory balancerResult = _measureProtocol("balancer", BAL_ORACLE);

        _printResults(curveResult, balancerResult);
    }

    ////////////////////////////////////////////////////////////////////////////////
    // INTERNAL FUNCTIONS
    ////////////////////////////////////////////////////////////////////////////////

    function _measureProtocol(string memory protocol, address oracle) internal returns (GasResult memory result) {
        // Take snapshot before MPT measurement
        uint256 snapshotId = vm.snapshotState();

        // Measure MPT gas
        result.mptGas = _measureMPTGas(protocol);

        // Revert to snapshot
        vm.revertToState(snapshotId);

        // Measure ZK gas
        result.zkGas = _measureZKGas(protocol, oracle);
    }

    ////////////////////////////////////////////////////////////////////////////////
    // MPT GAS MEASUREMENT
    ////////////////////////////////////////////////////////////////////////////////

    function _measureMPTGas(string memory protocol) internal returns (uint256 totalGas) {
        bytes[] memory transactions = _loadMPTTransactions(protocol);

        vm.startPrank(MPT_SENDER);
        for (uint256 i = 0; i < transactions.length; i++) {
            uint256 gasBefore = gasleft();
            (bool success,) = ALL_MIGHT.call(transactions[i]);
            require(success, "MPT tx failed");
            totalGas += gasBefore - gasleft();
        }
        vm.stopPrank();
    }

    function _loadMPTTransactions(string memory protocol) internal view returns (bytes[] memory) {
        string memory json = vm.readFile(string.concat(DATA_PATH, "mpt_tx.json"));
        string memory key = string.concat(".", protocol);

        // Parse JSON array to get transaction data
        bytes memory txArrayRaw = vm.parseJson(json, key);
        MPTTransaction[] memory txs = abi.decode(txArrayRaw, (MPTTransaction[]));

        bytes[] memory calldatas = new bytes[](txs.length);
        for (uint256 i = 0; i < txs.length; i++) {
            calldatas[i] = txs[i].calldata_;
        }

        return calldatas;
    }

    ////////////////////////////////////////////////////////////////////////////////
    // ZK GAS MEASUREMENT
    ////////////////////////////////////////////////////////////////////////////////

    function _measureZKGas(string memory protocol, address oracle) internal returns (uint256 gasUsed) {
        // Load ZK proof data
        (bytes memory proofBytes, bytes memory publicValues, bytes32 stateRoot, uint256 epoch) = _loadZKProof(protocol);

        // Deploy ZKVerifier
        ZKVerifier zkVerifier = new ZKVerifier(oracle, SP1_VERIFIER_GATEWAY, PROGRAM_VKEY, address(this));

        // Authorize via governance (both providers required)
        vm.startPrank(GOVERNANCE);
        Oracle(oracle).setAuthorizedBlockNumberProvider(address(this)); // For insertBlockNumber
        Oracle(oracle).setAuthorizedDataProvider(address(zkVerifier)); // For ZKVerifier
        vm.stopPrank();

        // Insert epoch block data (required before ZK verification)
        Oracle(oracle)
            .insertBlockNumber(
                epoch,
                StateProofVerifier.BlockHeader({
                    hash: bytes32(0), stateRootHash: stateRoot, number: block.number, timestamp: epoch
                })
            );

        // Measure ZK verification gas
        uint256 gasBefore = gasleft();
        zkVerifier.verifyAndInsert(proofBytes, publicValues);
        gasUsed = gasBefore - gasleft();
    }

    function _loadZKProof(string memory protocol)
        internal
        view
        returns (bytes memory proofBytes, bytes memory publicValues, bytes32 stateRoot, uint256 epoch)
    {
        string memory filename = string.concat(DATA_PATH, protocol, "_epoch_1769040000_proof.json");
        string memory json = vm.readFile(filename);

        proofBytes = vm.parseJsonBytes(json, ".proof_bytes");
        publicValues = vm.parseJsonBytes(json, ".public_values_raw");
        stateRoot = vm.parseJsonBytes32(json, ".output.state_root");
        epoch = vm.parseJsonUint(json, ".output.epoch");
    }

    ////////////////////////////////////////////////////////////////////////////////
    // OUTPUT HELPERS
    ////////////////////////////////////////////////////////////////////////////////

    function _printResults(GasResult memory curve, GasResult memory balancer) internal pure {
        console.log("");
        console.log(
            unicode"╔════════════════════════════════════════════════════════════════╗"
        );
        console.log(unicode"║                   GAS COMPARISON: MPT vs ZK                    ║");
        console.log(
            unicode"╠════════════╦═══════════════╦═══════════════╦═══════════════════╣"
        );
        console.log(unicode"║ Protocol   ║ MPT Gas       ║ ZK Gas        ║ Savings (%)       ║");
        console.log(
            unicode"╠════════════╬═══════════════╬═══════════════╬═══════════════════╣"
        );

        _printProtocolRow("Curve", curve);
        _printProtocolRow("Balancer", balancer);

        console.log(
            unicode"╠════════════╬═══════════════╬═══════════════╬═══════════════════╣"
        );

        uint256 totalMPT = curve.mptGas + balancer.mptGas;
        uint256 totalZK = curve.zkGas + balancer.zkGas;
        _printTotalRow(totalMPT, totalZK);

        console.log(
            unicode"╚════════════╩═══════════════╩═══════════════╩═══════════════════╝"
        );
        console.log("");
    }

    function _printProtocolRow(string memory name, GasResult memory result) internal pure {
        int256 savings = int256(result.mptGas) - int256(result.zkGas);
        int256 savingsPercent = (savings * 100) / int256(result.mptGas);

        // Build row string manually since console.log only supports up to 4 args
        string memory row = string.concat(
            unicode"║ ",
            _padRight(name, 10),
            unicode" ║ ",
            _padRight(_formatNumber(result.mptGas), 13),
            unicode" ║ ",
            _padRight(_formatNumber(result.zkGas), 13),
            unicode" ║ ",
            _padRight(_formatPercent(savingsPercent), 17),
            unicode" ║"
        );
        console.log(row);
    }

    function _printTotalRow(uint256 totalMPT, uint256 totalZK) internal pure {
        int256 savings = int256(totalMPT) - int256(totalZK);
        int256 savingsPercent = (savings * 100) / int256(totalMPT);

        string memory row = string.concat(
            unicode"║ ",
            _padRight("TOTAL", 10),
            unicode" ║ ",
            _padRight(_formatNumber(totalMPT), 13),
            unicode" ║ ",
            _padRight(_formatNumber(totalZK), 13),
            unicode" ║ ",
            _padRight(_formatPercent(savingsPercent), 17),
            unicode" ║"
        );
        console.log(row);
    }

    function _formatNumber(uint256 num) internal pure returns (string memory) {
        return vm.toString(num);
    }

    function _formatPercent(int256 percent) internal pure returns (string memory) {
        if (percent >= 0) {
            return string.concat(vm.toString(uint256(percent)), "%");
        } else {
            return string.concat("-", vm.toString(uint256(-percent)), "%");
        }
    }

    function _padRight(string memory str, uint256 length) internal pure returns (string memory) {
        bytes memory strBytes = bytes(str);
        if (strBytes.length >= length) {
            return str;
        }

        bytes memory result = new bytes(length);
        for (uint256 i = 0; i < strBytes.length; i++) {
            result[i] = strBytes[i];
        }
        for (uint256 i = strBytes.length; i < length; i++) {
            result[i] = " ";
        }
        return string(result);
    }
}
