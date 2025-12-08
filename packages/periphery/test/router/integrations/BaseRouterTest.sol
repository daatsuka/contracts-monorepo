// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {BaseTest} from "@shared/test/BaseTest.sol";
import {DeployRouter as DeployRouterScript} from "script/router/02_DeployRouter.s.sol";
import {Router} from "src/router/Router.sol";
import "src/router/modules/RouterModules.sol" as RouterModules;
import {IProtocolController} from "@strategies/src/interfaces/IProtocolController.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract BaseRouterTest is BaseTest, DeployRouterScript {
    Router internal router;
    address internal routerOwner;

    function setUp() public virtual {
        vm.startPrank(msg.sender);
        (address accountant, address enso) = _getLocalContracts(block.chainid);
        router = _run(accountant, enso);
        vm.label({account: address(router), newLabel: "Router"});
        vm.stopPrank();

        routerOwner = router.owner();
        vm.label({account: routerOwner, newLabel: "RouterOwner"});

        for (uint8 i; i < type(uint8).max; i++) {
            address module = address(router.getModule(i));
            if (module == address(0)) break;

            string memory moduleName = router.getModule(i).name();
            vm.label({account: module, newLabel: moduleName});
        }
    }

    function _cheat_setProtocolControllerAllowance(
        address protocolController,
        address target,
        address caller,
        bytes4 selector
    ) internal {
        address owner = Ownable(protocolController).owner();
        vm.prank(owner);
        IProtocolController(protocolController).setPermission(target, caller, selector, true);
    }

    /// @notice Store a new module in the router at the given identifier
    /// @param identifier The identifier of the module
    /// @param module The address of the module
    /// @dev The owner of the router is impersonated to set the module
    function _cheat_setModule(uint8 identifier, address module, bool safe) internal {
        vm.prank(routerOwner);
        router.setModule(identifier, module, safe);
    }

    /// @notice Crafts the calldata for a module call
    /// @param identifier The identifier of the module
    /// @param data The data to call the module with
    /// @return The calldata for the module call
    function _craftModuleCall(uint8 identifier, bytes memory data) internal pure returns (bytes memory) {
        return bytes.concat(bytes1(identifier), data);
    }

    /// @notice Crafts the calldata for a router call
    /// @param moduleCall1 The calldata for the only module call to be executed
    /// @return The calldata for the router call
    function _craftRouterCall(bytes memory moduleCall1) internal pure returns (bytes[] memory) {
        bytes[] memory calls = new bytes[](1);
        calls[0] = moduleCall1;
        return calls;
    }

    /// @notice Crafts the calldata for a router call with two module calls
    /// @param moduleCall1 The calldata for the first module call
    /// @param moduleCall2 The calldata for the second module call
    /// @return The calldata for the router call
    function _craftRouterCall(bytes memory moduleCall1, bytes memory moduleCall2)
        internal
        pure
        returns (bytes[] memory)
    {
        bytes[] memory calls = new bytes[](2);
        calls[0] = moduleCall1;
        calls[1] = moduleCall2;
        return calls;
    }

    /// @notice Crafts the calldata for a router call with three module calls
    /// @param moduleCall1 The calldata for the first module call
    /// @param moduleCall2 The calldata for the second module call
    /// @param moduleCall3 The calldata for the third module call
    /// @return The calldata for the router call
    function _craftRouterCall(bytes memory moduleCall1, bytes memory moduleCall2, bytes memory moduleCall3)
        internal
        pure
        returns (bytes[] memory)
    {
        bytes[] memory calls = new bytes[](3);
        calls[0] = moduleCall1;
        calls[1] = moduleCall2;
        calls[2] = moduleCall3;
        return calls;
    }

    /// @notice Crafts the calldata for a router call with four module calls
    /// @param moduleCall1 The calldata for the first module call
    /// @param moduleCall2 The calldata for the second module call
    /// @param moduleCall3 The calldata for the third module call
    /// @param moduleCall4 The calldata for the fourth module call
    /// @return The calldata for the router call
    function _craftRouterCall(
        bytes memory moduleCall1,
        bytes memory moduleCall2,
        bytes memory moduleCall3,
        bytes memory moduleCall4
    ) internal pure returns (bytes[] memory) {
        bytes[] memory calls = new bytes[](4);
        calls[0] = moduleCall1;
        calls[1] = moduleCall2;
        calls[2] = moduleCall3;
        calls[3] = moduleCall4;
        return calls;
    }
}
