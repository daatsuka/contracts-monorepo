// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {EnumerableSet} from "@openzeppelin/contracts/utils/structs/EnumerableSet.sol";
import {Test} from "forge-std/src/Test.sol";
import {vlSDT} from "src/vlSDT/vlSDT.sol";
import {ActorManager} from "test/invariant/vlSDT/ActorManager.sol";

/// @title vlSDTHandler
/// @notice Handler contract for guiding the fuzzer in vlSDT invariant tests
/// @dev Tracks ghost variables and provides bounded operations
contract vlSDTHandler is Test {
    using EnumerableSet for EnumerableSet.UintSet;

    // =============================================================
    //                        CONTRACTS
    // =============================================================

    vlSDT public immutable vlsdt;
    IERC20 public immutable sdt;
    ActorManager public immutable actorManager;
    address public immutable owner;

    // =============================================================
    //                        GHOST VARIABLES
    // =============================================================

    /// @notice Sum of all successful stakes
    uint256 public ghost_totalStaked;

    /// @notice Sum of all successful unstakes
    uint256 public ghost_totalUnstaked;

    /// @notice Sum of all successful withdrawals
    uint256 public ghost_totalWithdrawn;

    /// @notice Sum of all cancelled amounts
    uint256 public ghost_totalCancelled;

    /// @notice Last seen nonce value
    uint96 public ghost_lastSeenNonce;

    /// @notice Total number of operations performed
    uint256 public ghost_totalOperations;

    /// @notice Set of active unstake request IDs
    EnumerableSet.UintSet internal _activeRequestIds;

    /// @notice Mapping of request ID to owner
    mapping(uint256 id => address owner) public ghost_requestOwner;

    /// @notice Mapping of request ID to amount
    mapping(uint256 id => uint256 amount) public ghost_requestAmount;

    /// @notice Mapping of request ID to deadline
    mapping(uint256 id => uint256 deadline) public ghost_requestDeadline;

    /// @notice Mapping of actor to their active request IDs
    mapping(address actor => EnumerableSet.UintSet) internal _actorRequestIds;

    /// @notice Set of addresses that have been authorized as operators by the owner handler
    mapping(address operator => bool) public ghost_operatorAuthorized;

    // =============================================================
    //                        CALL COUNTERS
    // =============================================================

    uint256 public calls_stake;
    uint256 public calls_unstake;
    uint256 public calls_cancelUnstake;
    uint256 public calls_withdraw;
    uint256 public calls_warpTime;
    uint256 public calls_setOperatorAuthorization;

    // =============================================================
    //                        CONSTRUCTOR
    // =============================================================

    constructor(vlSDT _vlsdt, address _sdt, ActorManager _actorManager) {
        vlsdt = _vlsdt;
        sdt = IERC20(_sdt);
        actorManager = _actorManager;
        owner = _vlsdt.owner();
        ghost_lastSeenNonce = _vlsdt.nonce();
    }

    // =============================================================
    //                        HANDLER FUNCTIONS
    // =============================================================

    /// @notice Stake SDT to receive vlSDT
    /// @param amount The amount to stake (will be bounded)
    /// @param actorSeed Seed for actor selection
    function stake(uint256 amount, uint256 actorSeed) external {
        // Select actor
        address actor = actorManager.getActor(actorSeed);
        actorManager.markInteracted(actor);

        // Bound amount to actor's SDT balance
        uint256 sdtBalance = sdt.balanceOf(actor);
        if (sdtBalance == 0) return;

        amount = bound(amount, 1, sdtBalance);

        // Perform stake
        vm.prank(actor);
        vlsdt.stake(amount, actor);

        // Update ghost variables
        ghost_totalStaked += amount;
        ghost_totalOperations++;
        calls_stake++;
    }

    /// @notice Stake SDT for another recipient
    /// @param amount The amount to stake (will be bounded)
    /// @param actorSeed Seed for caller selection
    /// @param recipientSeed Seed for recipient selection
    function stakeFor(uint256 amount, uint256 actorSeed, uint256 recipientSeed) external {
        // Select caller and recipient
        address caller = actorManager.getActor(actorSeed);
        address recipient = actorManager.getActor(recipientSeed);
        actorManager.markInteracted(caller);
        actorManager.markInteracted(recipient);

        // Bound amount to caller's SDT balance
        uint256 sdtBalance = sdt.balanceOf(caller);
        if (sdtBalance == 0) return;

        amount = bound(amount, 1, sdtBalance);

        // Perform stake
        vm.prank(caller);
        vlsdt.stake(amount, recipient);

        // Update ghost variables
        ghost_totalStaked += amount;
        ghost_totalOperations++;
        calls_stake++;
    }

    /// @notice Request to unstake vlSDT
    /// @param amount The amount to unstake (will be bounded)
    /// @param actorSeed Seed for actor selection
    function unstake(uint256 amount, uint256 actorSeed) external {
        // Select actor
        address actor = actorManager.getActor(actorSeed);
        actorManager.markInteracted(actor);

        // Bound amount to actor's vlSDT balance
        uint256 vlsdtBalance = vlsdt.balanceOf(actor);
        if (vlsdtBalance == 0) return;

        amount = bound(amount, 1, vlsdtBalance);

        // Perform unstake
        vm.prank(actor);
        uint256 id = vlsdt.unstake(amount);

        // Update ghost variables
        ghost_totalUnstaked += amount;
        ghost_totalOperations++;
        ghost_lastSeenNonce = vlsdt.nonce();
        calls_unstake++;

        // Track request
        _activeRequestIds.add(id);
        _actorRequestIds[actor].add(id);
        ghost_requestOwner[id] = actor;
        ghost_requestAmount[id] = amount;
        ghost_requestDeadline[id] = block.timestamp + vlsdt.unstakeDelay();
    }

    /// @notice Cancel an active unstake request
    /// @param idSeed Seed for request ID selection
    /// @param actorSeed Seed for actor selection (used to select from actor's requests)
    function cancelUnstake(uint256 idSeed, uint256 actorSeed) external {
        // Select actor
        address actor = actorManager.getActor(actorSeed);

        // Get actor's active requests
        uint256 numActorRequests = _actorRequestIds[actor].length();
        if (numActorRequests == 0) return;

        // Select a request from actor's requests
        uint256 index = idSeed % numActorRequests;
        uint256 id = _actorRequestIds[actor].at(index);

        uint256 amount = ghost_requestAmount[id];

        // Perform cancel
        vm.prank(actor);
        vlsdt.cancelUnstake(id);

        // Update ghost variables
        ghost_totalCancelled += amount;
        ghost_totalOperations++;
        calls_cancelUnstake++;

        // Remove from tracking
        _activeRequestIds.remove(id);
        _actorRequestIds[actor].remove(id);
        delete ghost_requestOwner[id];
        delete ghost_requestAmount[id];
        delete ghost_requestDeadline[id];
    }

    /// @notice Withdraw mature unstake requests
    /// @param idSeed Seed for request ID selection
    /// @param actorSeed Seed for actor selection
    function withdraw(uint256 idSeed, uint256 actorSeed) external {
        // Select actor
        address actor = actorManager.getActor(actorSeed);

        // Get actor's active requests
        uint256 numActorRequests = _actorRequestIds[actor].length();
        if (numActorRequests == 0) return;

        // Select a request from actor's requests
        uint256 index = idSeed % numActorRequests;
        uint256 id = _actorRequestIds[actor].at(index);

        // Check if request is mature
        if (block.timestamp < ghost_requestDeadline[id]) return;

        uint256 amount = ghost_requestAmount[id];

        // Perform withdraw
        vm.prank(actor);
        vlsdt.withdraw(id, actor);

        // Update ghost variables
        ghost_totalWithdrawn += amount;
        ghost_totalOperations++;
        calls_withdraw++;

        // Remove from tracking
        _activeRequestIds.remove(id);
        _actorRequestIds[actor].remove(id);
        delete ghost_requestOwner[id];
        delete ghost_requestAmount[id];
        delete ghost_requestDeadline[id];
    }

    /// @notice Authorize or revoke an operator (owner-only action)
    /// @param actorSeed Seed for operator address selection
    /// @param authorized Whether to authorize or revoke
    function setOperatorAuthorization(uint256 actorSeed, bool authorized) external {
        address operator = actorManager.getActor(actorSeed);

        vm.prank(owner);
        vlsdt.setOperatorAuthorization(operator, authorized);

        ghost_operatorAuthorized[operator] = authorized;
        ghost_totalOperations++;
        calls_setOperatorAuthorization++;
    }

    /// @notice Advance time to test deadline scenarios
    /// @param seconds_ Number of seconds to warp (will be bounded)
    function warpTime(uint256 seconds_) external {
        // Bound to reasonable range (0 to 16 weeks)
        seconds_ = bound(seconds_, 0, 16 weeks);

        vm.warp(block.timestamp + seconds_);

        ghost_totalOperations++;
        calls_warpTime++;
    }

    // =============================================================
    //                        VIEW FUNCTIONS
    // =============================================================

    /// @notice Get all active request IDs
    /// @return ids Array of active request IDs
    function getActiveRequestIds() external view returns (uint256[] memory ids) {
        uint256 length = _activeRequestIds.length();
        ids = new uint256[](length);
        for (uint256 i = 0; i < length; i++) {
            ids[i] = _activeRequestIds.at(i);
        }
    }

    /// @notice Get number of active requests
    /// @return count Number of active requests
    function activeRequestCount() external view returns (uint256 count) {
        count = _activeRequestIds.length();
    }

    /// @notice Get the sum of all active request amounts
    /// @return sum The sum of active request amounts
    function ghost_sumActiveRequestAmounts() external view returns (uint256 sum) {
        uint256 length = _activeRequestIds.length();
        for (uint256 i = 0; i < length; i++) {
            uint256 id = _activeRequestIds.at(i);
            sum += ghost_requestAmount[id];
        }
    }

    /// @notice Get the number of mature (withdrawable) requests
    /// @return count Number of mature requests
    function matureRequestCount() external view returns (uint256 count) {
        uint256 length = _activeRequestIds.length();
        for (uint256 i = 0; i < length; i++) {
            uint256 id = _activeRequestIds.at(i);
            if (block.timestamp >= ghost_requestDeadline[id]) {
                count++;
            }
        }
    }

    /// @notice Get actor's active request count
    /// @param actor The actor address
    /// @return count Number of active requests for actor
    function actorRequestCount(address actor) external view returns (uint256 count) {
        count = _actorRequestIds[actor].length();
    }

    /// @notice Get actor's request IDs
    /// @param actor The actor address
    /// @return ids Array of request IDs
    function getActorRequestIds(address actor) external view returns (uint256[] memory ids) {
        uint256 length = _actorRequestIds[actor].length();
        ids = new uint256[](length);
        for (uint256 i = 0; i < length; i++) {
            ids[i] = _actorRequestIds[actor].at(i);
        }
    }
}
