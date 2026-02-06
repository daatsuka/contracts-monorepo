// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Test} from "forge-std/src/Test.sol";

/// @title ActorManager
/// @notice Manages a pool of actors for invariant testing
/// @dev Creates N actors with SDT balances and provides actor selection via seed
contract ActorManager is Test {
    /// @notice Array of all actors
    address[] public actors;

    /// @notice Mapping to track which actors have interacted with the contract
    mapping(address actor => bool) public hasInteracted;

    /// @notice Array of actors that have interacted
    address[] public interactedActors;

    /// @notice SDT token address
    address public immutable sdt;

    /// @notice vlSDT contract address
    address public immutable vlSDT;

    /// @notice Initial SDT balance per actor
    uint256 public constant INITIAL_BALANCE = 1_000_000e18;

    constructor(address _sdt, address _vlSDT, uint256 numActors) {
        sdt = _sdt;
        vlSDT = _vlSDT;

        // Create actors with SDT balances
        for (uint256 i; i < numActors; i++) {
            address actor = makeAddr(string.concat("actor", vm.toString(i)));
            actors.push(actor);

            // Give actor SDT balance
            deal(sdt, actor, INITIAL_BALANCE, true);

            // Approve vlSDT to spend SDT
            vm.prank(actor);
            IERC20(sdt).approve(vlSDT, type(uint256).max);
        }
    }

    /// @notice Select an actor based on a seed
    /// @param seed Random seed for selection
    /// @return actor The selected actor address
    function getActor(uint256 seed) external view returns (address actor) {
        actor = actors[seed % actors.length];
    }

    /// @notice Get actor at specific index
    /// @param index The index of the actor
    /// @return actor The actor address
    function getActorAt(uint256 index) external view returns (address actor) {
        actor = actors[index];
    }

    /// @notice Get number of actors
    /// @return count The number of actors
    function actorCount() external view returns (uint256 count) {
        count = actors.length;
    }

    /// @notice Mark an actor as having interacted
    /// @param actor The actor address
    function markInteracted(address actor) external {
        if (!hasInteracted[actor]) {
            hasInteracted[actor] = true;
            interactedActors.push(actor);
        }
    }

    /// @notice Get all actors that have interacted
    /// @return The array of interacted actors
    function getInteractedActors() external view returns (address[] memory) {
        return interactedActors;
    }

    /// @notice Get number of interacted actors
    /// @return count The number of interacted actors
    function interactedActorCount() external view returns (uint256 count) {
        count = interactedActors.length;
    }

    /// @notice Get all actors
    /// @return The array of all actors
    function getActors() external view returns (address[] memory) {
        return actors;
    }
}
