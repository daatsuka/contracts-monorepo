// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Test, console} from "forge-std/src/Test.sol";
import {IBoostRegistry} from "src/interfaces/IBoostRegistry.sol";
import {vlSDT} from "src/vlSDT.sol";
import {vlSDTHandler} from "test/invariant/vlSDTHandler.sol";
import {ActorManager} from "test/invariant/ActorManager.sol";
import {MockERC20} from "test/mocks/MockERC20.sol";

/// @title vlSDTInvariantTest
/// @notice Invariant tests for the vlSDT contract
/// @dev Tests critical properties that must hold across randomized sequences of operations
contract vlSDTInvariantTest is Test {
    // =============================================================
    //                        CONTRACTS
    // =============================================================

    vlSDT public vlsdt;
    IERC20 public sdt;
    vlSDTHandler public handler;
    ActorManager public actorManager;

    // =============================================================
    //                        CONSTANTS
    // =============================================================

    uint256 public constant NUM_ACTORS = 5;
    address public governance;

    // =============================================================
    //                        SETUP
    // =============================================================

    function setUp() external {
        // Deploy a mock ERC20 at the hardcoded SDT address so vlSDT can transfer it
        governance = makeAddr("governance");
        deployCodeTo("test/mocks/MockERC20.sol:MockERC20", abi.encode("Stake DAO Token", "SDT", uint8(18)), DAO.SDT);
        sdt = IERC20(DAO.SDT);

        // Deploy vlSDT with a mocked BoostRegistry
        address boostRegistry = makeAddr("boostRegistry");
        vm.mockCall(boostRegistry, abi.encodeWithSelector(IBoostRegistry.delegatedOut.selector), abi.encode(uint256(0)));
        vlsdt = new vlSDT(governance, boostRegistry);

        // Deploy actor manager
        actorManager = new ActorManager(address(sdt), address(vlsdt), NUM_ACTORS);

        // Deploy handler
        handler = new vlSDTHandler(vlsdt, address(sdt), actorManager);

        // Configure target contract (handler only)
        targetContract(address(handler));

        // Target specific functions
        bytes4[] memory selectors = new bytes4[](7);
        selectors[0] = vlSDTHandler.stake.selector;
        selectors[1] = vlSDTHandler.stakeFor.selector;
        selectors[2] = vlSDTHandler.unstake.selector;
        selectors[3] = vlSDTHandler.cancelUnstake.selector;
        selectors[4] = vlSDTHandler.withdraw.selector;
        selectors[5] = vlSDTHandler.warpTime.selector;
        selectors[6] = vlSDTHandler.setOperatorAuthorization.selector;

        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));

        // Label addresses
        vm.label(address(vlsdt), "vlSDT");
        vm.label(address(sdt), "SDT");
        vm.label(address(handler), "Handler");
        vm.label(address(actorManager), "ActorManager");
    }

    // =============================================================
    //                   BALANCE CONSERVATION INVARIANTS
    // =============================================================

    /// @notice Total supply must equal sum of all user balances
    /// @dev Critical invariant: totalSupply == Σ balanceOf(user)
    function invariant_totalSupplyEqualsSumOfBalances() external view {
        uint256 sum = 0;
        address[] memory actors = actorManager.getActors();

        for (uint256 i = 0; i < actors.length; i++) {
            sum += vlsdt.balanceOf(actors[i]);
        }

        assertEq(vlsdt.totalSupply(), sum, "totalSupply != sum of balances");
    }

    /// @notice SDT balance of vlSDT must equal totalSupply + sum of active request amounts
    /// @dev Critical invariant: SDT.balanceOf(vlSDT) == totalSupply() + Σ activeRequest.amount
    ///      Because staked SDT backs both circulating vlSDT (totalSupply) and pending unstakes (requests)
    function invariant_sdtBalanceEqualsTotalSupplyPlusActiveRequests() external view {
        uint256 sdtBalance = sdt.balanceOf(address(vlsdt));
        uint256 activeRequestSum = handler.ghost_sumActiveRequestAmounts();
        uint256 totalSupply = vlsdt.totalSupply();

        assertEq(sdtBalance, totalSupply + activeRequestSum, "SDT balance != totalSupply + active requests");
    }

    /// @notice Net flow must be conserved: staked - unstaked + cancelled == totalSupply + activeRequests
    function invariant_netFlowConservation() external view {
        uint256 totalStaked = handler.ghost_totalStaked();
        uint256 totalUnstaked = handler.ghost_totalUnstaked();
        uint256 totalCancelled = handler.ghost_totalCancelled();
        uint256 totalWithdrawn = handler.ghost_totalWithdrawn();

        // Staked SDT goes into the system
        // Unstaked amounts go into pending requests (reduce vlSDT supply)
        // Cancelled amounts return to vlSDT supply
        // Withdrawn amounts leave the system

        uint256 sdtInSystem = sdt.balanceOf(address(vlsdt));
        uint256 vlsdtSupply = vlsdt.totalSupply();

        // Total SDT that entered = staked
        // Total SDT that left = withdrawn
        // SDT still in contract = staked - withdrawn
        assertEq(sdtInSystem, totalStaked - totalWithdrawn, "SDT in contract != staked - withdrawn");

        // vlSDT supply = staked - unstaked + cancelled
        assertEq(
            vlsdtSupply, totalStaked - totalUnstaked + totalCancelled, "vlSDT supply != staked - unstaked + cancelled"
        );
    }

    // =============================================================
    //                   VOTING POWER INVARIANTS
    // =============================================================

    /// @notice balanceOfAt at current timestamp equals balanceOf
    /// @dev High priority: balanceOfAt(user, now) == balanceOf(user)
    function invariant_balanceOfAtCurrentEqualsBalanceOf() external view {
        address[] memory interacted = actorManager.getInteractedActors();

        for (uint256 i = 0; i < interacted.length; i++) {
            address user = interacted[i];
            uint256 balanceOf = vlsdt.balanceOf(user);
            uint256 balanceOfAt = vlsdt.balanceOfAt(user, block.timestamp);

            assertEq(balanceOfAt, balanceOf, "balanceOfAt(now) != balanceOf");
        }
    }

    // =============================================================
    //                   CHECKPOINT INVARIANTS
    // =============================================================

    /// @notice totalSupplyAt at current timestamp equals totalSupply
    /// @dev High priority: totalSupplyAt(now) == totalSupply()
    function invariant_totalSupplyAtCurrentEqualsTotalSupply() external view {
        uint256 totalSupply = vlsdt.totalSupply();
        uint256 totalSupplyAt = vlsdt.totalSupplyAt(block.timestamp);

        assertEq(totalSupplyAt, totalSupply, "totalSupplyAt(now) != totalSupply");
    }

    /// @notice Checkpoint timestamps must be strictly increasing per user
    /// @dev Medium priority: Each new checkpoint has a later timestamp
    function invariant_checkpointTimestampsIncreasing() external view {
        address[] memory interacted = actorManager.getInteractedActors();

        for (uint256 i = 0; i < interacted.length; i++) {
            address user = interacted[i];
            uint256 numCp = vlsdt.numCheckpoints(user);

            if (numCp > 1) {
                uint48 prevTimestamp;
                for (uint256 j = 0; j < numCp; j++) {
                    (uint48 timestamp,) = vlsdt.checkpoints(user, j);
                    if (j > 0) {
                        // Timestamps should be strictly increasing (or equal for same-block updates, but OZ handles that)
                        assertGe(timestamp, prevTimestamp, "Checkpoint timestamps not increasing");
                    }
                    prevTimestamp = timestamp;
                }
            }
        }
    }

    // =============================================================
    //                   NONCE INVARIANTS
    // =============================================================

    /// @notice Nonce only increases, never decreases
    /// @dev High priority: nonce >= ghost_lastSeenNonce
    function invariant_nonceOnlyIncreases() external view {
        uint96 currentNonce = vlsdt.nonce();
        uint96 lastSeen = handler.ghost_lastSeenNonce();

        assertGe(currentNonce, lastSeen, "Nonce decreased");
    }

    /// @notice Nonce should equal 1 + number of unstakes
    function invariant_nonceEqualsUnstakeCount() external view {
        uint96 currentNonce = vlsdt.nonce();
        uint256 unstakeCount = handler.calls_unstake();

        assertEq(currentNonce, 1 + unstakeCount, "Nonce != 1 + unstake count");
    }

    // =============================================================
    //                   REQUEST INTEGRITY INVARIANTS
    // =============================================================

    /// @notice All active requests must have non-zero amounts
    /// @dev Medium priority: Active requests have amount > 0
    function invariant_activeRequestsHaveNonZeroAmount() external view {
        uint256[] memory ids = handler.getActiveRequestIds();

        for (uint256 i = 0; i < ids.length; i++) {
            (uint160 amount,,) = vlsdt.unstakeRequests(ids[i]);
            assertGt(amount, 0, "Active request has zero amount");
        }
    }

    /// @notice Request deadlines should be creation_time + 8 weeks
    /// @dev Medium priority: Validates deadline calculation
    function invariant_requestDeadlinesAreCorrect() external view {
        uint256[] memory ids = handler.getActiveRequestIds();

        for (uint256 i = 0; i < ids.length; i++) {
            uint256 id = ids[i];
            (, uint48 deadline,) = vlsdt.unstakeRequests(id);
            uint256 expectedDeadline = handler.ghost_requestDeadline(id);

            assertEq(deadline, expectedDeadline, "Request deadline mismatch");
        }
    }

    /// @notice Active request amounts in handler must match contract state
    function invariant_requestAmountsMatchContract() external view {
        uint256[] memory ids = handler.getActiveRequestIds();

        for (uint256 i = 0; i < ids.length; i++) {
            uint256 id = ids[i];
            (uint160 contractAmount,,) = vlsdt.unstakeRequests(id);
            uint256 handlerAmount = handler.ghost_requestAmount(id);

            assertEq(contractAmount, handlerAmount, "Request amount mismatch");
        }
    }

    /// @notice Request ID encodes the correct owner
    function invariant_requestIdEncodesOwner() external view {
        uint256[] memory ids = handler.getActiveRequestIds();

        for (uint256 i = 0; i < ids.length; i++) {
            uint256 id = ids[i];
            address encodedOwner = address(uint160(id));
            address expectedOwner = handler.ghost_requestOwner(id);

            assertEq(encodedOwner, expectedOwner, "Request ID encodes wrong owner");
        }
    }

    // =============================================================
    //                   NON-TRANSFERABILITY INVARIANT
    // =============================================================

    /// @notice Allowance is always zero (non-transferable)
    function invariant_allowanceAlwaysZero() external view {
        address[] memory actors = actorManager.getActors();

        for (uint256 i = 0; i < actors.length; i++) {
            for (uint256 j = 0; j < actors.length; j++) {
                if (i != j) {
                    assertEq(vlsdt.allowance(actors[i], actors[j]), 0, "Allowance is non-zero");
                }
            }
        }
    }

    // =============================================================
    //                   OPERATOR INVARIANTS
    // =============================================================

    /// @notice Operator state in vlSDT must match what the handler set
    /// @dev Verifies that ghost_operatorAuthorized tracks contract state correctly
    function invariant_operatorStateMatchesHandler() external view {
        address[] memory actors = actorManager.getActors();

        for (uint256 i = 0; i < actors.length; i++) {
            address actor = actors[i];
            bool contractState = vlsdt.isOperator(actor);
            bool handlerState = handler.ghost_operatorAuthorized(actor);

            assertEq(contractState, handlerState, "Operator state mismatch between contract and handler");
        }
    }

    // =============================================================
    //                   AFTER INVARIANT HOOK
    // =============================================================

    /// @notice Log final state for debugging
    function afterInvariant() external view {
        console.log("=== Invariant Test Summary ===");
        console.log("Total operations:", handler.ghost_totalOperations());
        console.log("  - Stakes:", handler.calls_stake());
        console.log("  - Unstakes:", handler.calls_unstake());
        console.log("  - Cancels:", handler.calls_cancelUnstake());
        console.log("  - Withdraws:", handler.calls_withdraw());
        console.log("  - Time warps:", handler.calls_warpTime());
        console.log("  - Operator sets:", handler.calls_setOperatorAuthorization());
        console.log("");
        console.log("Final state:");
        console.log("  - Total supply:", vlsdt.totalSupply());
        console.log("  - SDT balance:", sdt.balanceOf(address(vlsdt)));
        console.log("  - Active requests:", handler.activeRequestCount());
        console.log("  - Mature requests:", handler.matureRequestCount());
        console.log("  - Current nonce:", vlsdt.nonce());
        console.log("");
        console.log("Ghost variables:");
        console.log("  - Total staked:", handler.ghost_totalStaked());
        console.log("  - Total unstaked:", handler.ghost_totalUnstaked());
        console.log("  - Total cancelled:", handler.ghost_totalCancelled());
        console.log("  - Total withdrawn:", handler.ghost_totalWithdrawn());
    }
}
