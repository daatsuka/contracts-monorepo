// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import "forge-std/src/Test.sol";
import "src/votemarket/oracle/L1BlockOracleUpdater.sol";
import "@votemarket/src/interfaces/IOracle.sol";
import "@votemarket/src/utils/StateProofVerifier.sol";

/// @dev Minimal mock oracle that stores block headers by epoch.
contract MockOracle {
    mapping(uint256 => StateProofVerifier.BlockHeader) public _epochBlockNumber;
    mapping(address => bool) public authorizedBlockNumberProviders;

    function epochBlockNumber(uint256 epoch) external view returns (StateProofVerifier.BlockHeader memory) {
        return _epochBlockNumber[epoch];
    }

    function insertBlockNumber(uint256 epoch, StateProofVerifier.BlockHeader memory blockData) external {
        require(authorizedBlockNumberProviders[msg.sender], "NOT_AUTHORIZED");
        _epochBlockNumber[epoch] = blockData;
    }

    function setAuthorizedBlockNumberProvider(address provider) external {
        authorizedBlockNumberProviders[provider] = true;
    }

    function revokeAuthorizedBlockNumberProvider(address provider) external {
        authorizedBlockNumberProviders[provider] = false;
    }
}

/// @dev Minimal mock L1 block oracle (OP Stack precompile).
contract MockL1Block {
    uint256 public number;
    bytes32 public hash;
    uint256 public timestamp;

    function set(uint256 _number, bytes32 _hash, uint256 _timestamp) external {
        number = _number;
        hash = _hash;
        timestamp = _timestamp;
    }
}

/// @dev Minimal mock LaPoste that calls receiveMessage on the target.
contract MockLaPoste {
    function deliverMessage(address target, uint256 chainId, address sender, bytes memory data) external {
        L1BlockOracleUpdater(target).receiveMessage(chainId, sender, data);
    }
}

contract L1BlockOracleUpdaterTest is Test {
    L1BlockOracleUpdater public updater;
    MockOracle public oracle1;
    MockOracle public oracle2;
    MockL1Block public l1Block;
    MockLaPoste public laPoste;

    address public gov = makeAddr("governance");
    address public attacker = makeAddr("attacker");

    uint256 constant BLOCK_NUMBER = 21000000;
    bytes32 constant BLOCK_HASH = bytes32(uint256(0xdeadbeef));
    // A timestamp that falls outside the 2h governance window (mid-day, 12:00 UTC).
    // 1773360000 / 86400 = 20525 days → epoch = 20525 * 86400 = 1773360000, so that IS the start.
    // Use +12h to be safely outside the window.
    uint256 constant BLOCK_TIMESTAMP = 1773403200; // 1773360000 + 43200 (12h past UTC midnight)

    function setUp() public {
        oracle1 = new MockOracle();
        oracle2 = new MockOracle();
        l1Block = new MockL1Block();
        laPoste = new MockLaPoste();

        l1Block.set(BLOCK_NUMBER, BLOCK_HASH, BLOCK_TIMESTAMP);

        address[] memory oracles = new address[](2);
        oracles[0] = address(oracle1);
        oracles[1] = address(oracle2);

        vm.prank(gov);
        updater = new L1BlockOracleUpdater(address(l1Block), address(laPoste), gov, oracles);

        // Authorize the updater as a block number provider on both oracles.
        oracle1.setAuthorizedBlockNumberProvider(address(updater));
        oracle2.setAuthorizedBlockNumberProvider(address(updater));

        // Whitelist source chains used in tests.
        vm.startPrank(gov);
        updater.setAllowedSourceChain(10, true);
        updater.setAllowedSourceChain(42161, true);
        updater.setAllowedSourceChain(8453, true);
        vm.stopPrank();

        // Allow the test contract to call update functions.
        vm.prank(gov);
        updater.setAllowedCaller(address(this), true);

        // Warp to a time outside the governance window.
        vm.warp(BLOCK_TIMESTAMP);
    }

    // ─── receiveMessage: sender validation ──────────────────────────

    function test_receiveMessage_revertsOnArbitrarySenderFromL1() public {
        bytes memory data = abi.encode(BLOCK_NUMBER, BLOCK_HASH, BLOCK_TIMESTAMP);

        // Attacker sends cross-chain message from chainId 1 (Ethereum mainnet).
        // Chain 1 is not whitelisted — must revert.
        vm.expectRevert(L1BlockOracleUpdater.ChainNotAllowed.selector);
        laPoste.deliverMessage(address(updater), 1, attacker, data);
    }

    function test_receiveMessage_revertsOnArbitrarySenderFromAnyChain() public {
        bytes memory data = abi.encode(BLOCK_NUMBER, BLOCK_HASH, BLOCK_TIMESTAMP);

        vm.expectRevert(L1BlockOracleUpdater.WrongSender.selector);
        laPoste.deliverMessage(address(updater), 42161, attacker, data);

        vm.expectRevert(L1BlockOracleUpdater.WrongSender.selector);
        laPoste.deliverMessage(address(updater), 8453, attacker, data);

        vm.expectRevert(L1BlockOracleUpdater.WrongSender.selector);
        laPoste.deliverMessage(address(updater), 10, attacker, data);
    }

    function test_receiveMessage_acceptsSelf() public {
        bytes memory data = abi.encode(BLOCK_NUMBER, BLOCK_HASH, BLOCK_TIMESTAMP);

        // address(this) on the sending chain == address(updater) on the receiving chain (CREATE3).
        laPoste.deliverMessage(address(updater), 10, address(updater), data);

        uint256 epoch = (BLOCK_TIMESTAMP / 1 weeks) * 1 weeks;
        StateProofVerifier.BlockHeader memory stored = oracle1.epochBlockNumber(epoch);
        assertEq(stored.number, BLOCK_NUMBER);
        assertEq(stored.hash, BLOCK_HASH);
        assertEq(stored.timestamp, BLOCK_TIMESTAMP);
    }

    function test_receiveMessage_revertsWhenNotLaPoste() public {
        bytes memory data = abi.encode(BLOCK_NUMBER, BLOCK_HASH, BLOCK_TIMESTAMP);

        vm.prank(attacker);
        vm.expectRevert(L1BlockOracleUpdater.NotLaPoste.selector);
        updater.receiveMessage(1, address(updater), data);
    }

    // ─── receiveMessage: pause ──────────────────────────────────────

    function test_receiveMessage_revertsWhenPaused() public {
        vm.prank(gov);
        updater.setPaused(true);

        bytes memory data = abi.encode(BLOCK_NUMBER, BLOCK_HASH, BLOCK_TIMESTAMP);

        vm.expectRevert(L1BlockOracleUpdater.Paused.selector);
        laPoste.deliverMessage(address(updater), 10, address(updater), data);
    }

    // ─── updateL1BlockNumber ────────────────────────────────────────

    function test_updateL1BlockNumber() public {
        (uint256 number, bytes32 hash, uint256 timestamp) = updater.updateL1BlockNumber();

        assertEq(number, BLOCK_NUMBER);
        assertEq(hash, BLOCK_HASH);
        assertEq(timestamp, BLOCK_TIMESTAMP);

        uint256 epoch = (BLOCK_TIMESTAMP / 1 weeks) * 1 weeks;
        StateProofVerifier.BlockHeader memory stored = oracle1.epochBlockNumber(epoch);
        assertEq(stored.number, BLOCK_NUMBER);

        stored = oracle2.epochBlockNumber(epoch);
        assertEq(stored.number, BLOCK_NUMBER);
    }

    function test_updateL1BlockNumber_revertsWhenPaused() public {
        vm.prank(gov);
        updater.setPaused(true);

        vm.expectRevert(L1BlockOracleUpdater.Paused.selector);
        updater.updateL1BlockNumber();
    }

    function test_updateL1BlockNumber_onlyAllowedCaller() public {
        // Non-allowed caller should be rejected.
        vm.prank(attacker);
        vm.expectRevert(L1BlockOracleUpdater.NotAllowedCaller.selector);
        updater.updateL1BlockNumber();

        // Governance should succeed.
        vm.prank(gov);
        updater.updateL1BlockNumber();
    }

    function test_updateL1BlockNumber_allowedCallerSucceeds() public {
        address bot = makeAddr("bot");

        vm.prank(gov);
        updater.setAllowedCaller(bot, true);

        vm.prank(bot);
        (uint256 number,,) = updater.updateL1BlockNumber();
        assertEq(number, BLOCK_NUMBER);
    }

    function test_updateL1BlockNumber_noNativeOracle() public {
        // Deploy an updater with L1_BLOCK_ORACLE = address(0) (like Arbitrum).
        address[] memory oracles = new address[](1);
        oracles[0] = address(oracle1);

        vm.prank(gov);
        L1BlockOracleUpdater noOracle = new L1BlockOracleUpdater(address(0), address(laPoste), gov, oracles);

        vm.prank(gov);
        vm.expectRevert(L1BlockOracleUpdater.L1BlockOracleNotSet.selector);
        noOracle.updateL1BlockNumber();
    }

    // ─── First write wins (race condition) ──────────────────────────

    function test_firstWriteWins() public {
        bytes memory data1 = abi.encode(BLOCK_NUMBER, BLOCK_HASH, BLOCK_TIMESTAMP);
        laPoste.deliverMessage(address(updater), 10, address(updater), data1);

        uint256 epoch = (BLOCK_TIMESTAMP / 1 weeks) * 1 weeks;
        StateProofVerifier.BlockHeader memory stored = oracle1.epochBlockNumber(epoch);
        assertEq(stored.number, BLOCK_NUMBER);

        // Second write with different data for the same epoch — should be ignored.
        uint256 otherBlock = 99999999;
        bytes32 otherHash = bytes32(uint256(0xcafe));
        bytes memory data2 = abi.encode(otherBlock, otherHash, BLOCK_TIMESTAMP);
        laPoste.deliverMessage(address(updater), 10, address(updater), data2);

        stored = oracle1.epochBlockNumber(epoch);
        assertEq(stored.number, BLOCK_NUMBER, "second write should not overwrite");
    }

    // ─── Pause ──────────────────────────────────────────────────────

    function test_setPaused() public {
        vm.prank(gov);
        updater.setPaused(true);
        assertTrue(updater.paused());

        vm.prank(gov);
        updater.setPaused(false);
        assertFalse(updater.paused());
    }

    function test_setPaused_onlyGovernance() public {
        vm.prank(attacker);
        vm.expectRevert(L1BlockOracleUpdater.NotGovernance.selector);
        updater.setPaused(true);
    }

    // ─── Oracle management ──────────────────────────────────────────

    function test_addOracle() public {
        MockOracle oracle3 = new MockOracle();
        assertEq(updater.oraclesLength(), 2);

        vm.prank(gov);
        updater.addOracle(address(oracle3));
        assertEq(updater.oraclesLength(), 3);
    }

    function test_addOracle_onlyGovernance() public {
        vm.prank(attacker);
        vm.expectRevert(L1BlockOracleUpdater.NotGovernance.selector);
        updater.addOracle(address(oracle1));
    }

    function test_addOracle_zeroAddress() public {
        vm.prank(gov);
        vm.expectRevert(L1BlockOracleUpdater.ZeroAddress.selector);
        updater.addOracle(address(0));
    }

    function test_removeOracle() public {
        assertEq(updater.oraclesLength(), 2);

        vm.prank(gov);
        updater.removeOracle(0);

        assertEq(updater.oraclesLength(), 1);
        // oracle2 shifted to index 0.
        assertEq(address(updater.oracles(0)), address(oracle2));
    }

    function test_removeOracle_outOfBounds() public {
        vm.prank(gov);
        vm.expectRevert(L1BlockOracleUpdater.OracleIndexOutOfBounds.selector);
        updater.removeOracle(5);
    }

    function test_removeOracle_onlyGovernance() public {
        vm.prank(attacker);
        vm.expectRevert(L1BlockOracleUpdater.NotGovernance.selector);
        updater.removeOracle(0);
    }

    // ─── Governance transfer ────────────────────────────────────────

    function test_transferAndAcceptGovernance() public {
        address newGov = makeAddr("newGov");

        vm.prank(gov);
        updater.transferGovernance(newGov);

        vm.prank(newGov);
        updater.acceptGovernance();

        assertEq(updater.governance(), newGov);
    }

    function test_transferGovernance_zeroAddress() public {
        vm.prank(gov);
        vm.expectRevert(L1BlockOracleUpdater.ZeroAddress.selector);
        updater.transferGovernance(address(0));
    }

    function test_acceptGovernance_notFutureGovernance() public {
        vm.prank(attacker);
        vm.expectRevert(L1BlockOracleUpdater.NotGovernance.selector);
        updater.acceptGovernance();
    }

    // ─── Constructor ────────────────────────────────────────────────

    function test_constructor_zeroLaPoste() public {
        address[] memory oracles = new address[](0);
        vm.expectRevert(L1BlockOracleUpdater.ZeroAddress.selector);
        new L1BlockOracleUpdater(address(l1Block), address(0), gov, oracles);
    }

    function test_constructor_zeroOracle() public {
        address[] memory oracles = new address[](1);
        oracles[0] = address(0);
        vm.expectRevert(L1BlockOracleUpdater.ZeroAddress.selector);
        new L1BlockOracleUpdater(address(l1Block), address(laPoste), gov, oracles);
    }

    // ─── Source chain whitelist ─────────────────────────────────────

    function test_receiveMessage_revertsOnDisallowedChain() public {
        bytes memory data = abi.encode(BLOCK_NUMBER, BLOCK_HASH, BLOCK_TIMESTAMP);

        // Chain 999 is not whitelisted.
        vm.expectRevert(L1BlockOracleUpdater.ChainNotAllowed.selector);
        laPoste.deliverMessage(address(updater), 999, address(updater), data);
    }

    function test_setAllowedSourceChain() public {
        assertFalse(updater.allowedSourceChains(999));

        vm.prank(gov);
        updater.setAllowedSourceChain(999, true);
        assertTrue(updater.allowedSourceChains(999));

        vm.prank(gov);
        updater.setAllowedSourceChain(999, false);
        assertFalse(updater.allowedSourceChains(999));
    }

    function test_setAllowedSourceChain_onlyGovernance() public {
        vm.prank(attacker);
        vm.expectRevert(L1BlockOracleUpdater.NotGovernance.selector);
        updater.setAllowedSourceChain(999, true);
    }

    function test_event_SourceChainUpdated() public {
        vm.expectEmit(true, false, false, true);
        emit L1BlockOracleUpdater.SourceChainUpdated(999, true);
        vm.prank(gov);
        updater.setAllowedSourceChain(999, true);
    }

    // ─── Allowed callers ──────────────────────────────────────────────

    function test_setAllowedCaller() public {
        address bot = makeAddr("bot");
        assertFalse(updater.allowedCallers(bot));

        vm.prank(gov);
        updater.setAllowedCaller(bot, true);
        assertTrue(updater.allowedCallers(bot));

        vm.prank(gov);
        updater.setAllowedCaller(bot, false);
        assertFalse(updater.allowedCallers(bot));
    }

    function test_setAllowedCaller_onlyGovernance() public {
        vm.prank(attacker);
        vm.expectRevert(L1BlockOracleUpdater.NotGovernance.selector);
        updater.setAllowedCaller(attacker, true);
    }

    function test_setAllowedCaller_zeroAddress() public {
        vm.prank(gov);
        vm.expectRevert(L1BlockOracleUpdater.ZeroAddress.selector);
        updater.setAllowedCaller(address(0), true);
    }

    function test_event_CallerUpdated() public {
        address bot = makeAddr("bot");
        vm.expectEmit(true, false, false, true);
        emit L1BlockOracleUpdater.CallerUpdated(bot, true);
        vm.prank(gov);
        updater.setAllowedCaller(bot, true);
    }

    // ─── Empty oracles (dispatch-only mode) ────────────────────────

    function test_updateL1BlockNumber_emptyOraclesSucceeds() public {
        address[] memory empty = new address[](0);

        vm.prank(gov);
        L1BlockOracleUpdater emptyUpdater = new L1BlockOracleUpdater(address(l1Block), address(laPoste), gov, empty);

        vm.prank(gov);
        (uint256 number, bytes32 hash, uint256 timestamp) = emptyUpdater.updateL1BlockNumber();
        assertEq(number, BLOCK_NUMBER);
        assertEq(hash, BLOCK_HASH);
        assertEq(timestamp, BLOCK_TIMESTAMP);
    }

    // ─── Events ─────────────────────────────────────────────────────

    function test_event_L1BlockUpdated() public {
        uint256 epoch = (BLOCK_TIMESTAMP / 1 weeks) * 1 weeks;

        vm.expectEmit(true, false, false, true);
        emit L1BlockOracleUpdater.L1BlockUpdated(epoch, BLOCK_NUMBER, BLOCK_HASH, BLOCK_TIMESTAMP);
        updater.updateL1BlockNumber();
    }

    function test_event_OracleAdded() public {
        MockOracle oracle3 = new MockOracle();

        vm.expectEmit(true, false, false, false);
        emit L1BlockOracleUpdater.OracleAdded(address(oracle3));
        vm.prank(gov);
        updater.addOracle(address(oracle3));
    }

    function test_event_OracleRemoved() public {
        vm.expectEmit(true, false, false, false);
        emit L1BlockOracleUpdater.OracleRemoved(address(oracle1));
        vm.prank(gov);
        updater.removeOracle(0);
    }

    function test_event_SetPaused() public {
        vm.expectEmit(false, false, false, true);
        emit L1BlockOracleUpdater.SetPaused(true);
        vm.prank(gov);
        updater.setPaused(true);
    }

    function test_event_GovernanceTransferred() public {
        address newGov = makeAddr("newGov");

        vm.expectEmit(true, false, false, false);
        emit L1BlockOracleUpdater.GovernanceTransferred(newGov);
        vm.prank(gov);
        updater.transferGovernance(newGov);
    }

    function test_event_GovernanceAccepted() public {
        address newGov = makeAddr("newGov");

        vm.prank(gov);
        updater.transferGovernance(newGov);

        vm.expectEmit(true, false, false, false);
        emit L1BlockOracleUpdater.GovernanceAccepted(newGov);
        vm.prank(newGov);
        updater.acceptGovernance();
    }
}
