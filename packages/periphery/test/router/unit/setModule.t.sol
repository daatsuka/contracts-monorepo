// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IRouterModule} from "src/router/interfaces/IRouterModule.sol";
import {Router} from "src/router/Router.sol";
import {RouterBaseTest} from "test/router/unit/RouterBaseTest.t.sol";

contract Router__setModule is RouterBaseTest {
    function setModule(uint8 identifier, address _module, bool safe) internal virtual {
        router.setModule(identifier, _module, safe);
    }

    function test_RevertsIfTheCallerIsNotTheOwner(address caller) external {
        // it reverts if the caller is not the owner

        vm.assume(caller != owner);
        vm.label(caller, "caller");

        // expect the OwnableUnauthorizedAccount error to be reverted
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, caller));

        // prank the caller and set the module
        vm.prank(caller);
        setModule(uint8(0x01), makeAddr("module"), false);
    }

    function test_SetsTheModuleAtTheCorrectLocation(uint8 identifier) external {
        // it sets the module at the correct location

        // calculate the expected location of the module
        bytes32 buffer = bytes32(uint256(keccak256("STAKEDAO.STAKING.V2.ROUTER.V1")));
        bytes32 expectedLocation = bytes32(uint256(buffer) + uint256(identifier));

        // set the module
        _prankOwner();
        setModule(identifier, address(module), false);

        // assert the module is set at the correct location
        bytes32 storageSlotValue = vm.load(address(router), expectedLocation);
        assertEq(storageSlotValue, bytes32(uint256(uint160(address(module)))));
    }

    function test_EmitsAModuleSetEvent(uint8 identifier, string memory moduleName) external {
        // it emits a ModuleSet event
        vm.assume(bytes(moduleName).length != 0);

        // mock the module name to the fuzzed value
        vm.mockCall(address(module), abi.encodeWithSelector(IRouterModule.name.selector), abi.encode(moduleName));

        // expect the ModuleSet event to be emitted
        vm.expectEmit(true, true, true, true);
        emit Router.ModuleSet(identifier, address(module), moduleName);

        // set the module
        _prankOwner();
        setModule(identifier, address(module), false);
    }

    function test_RevertsIfTheModuleIsAlreadySet(uint8 identifier) external {
        // it reverts if the module is already set

        // set the module
        _prankOwner();
        setModule(identifier, address(module), false);

        // try to set the module again
        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(Router.IdentifierAlreadyUsed.selector, identifier));
        setModule(identifier, address(module), true);
    }
}
