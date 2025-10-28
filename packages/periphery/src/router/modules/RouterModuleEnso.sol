// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {IRouterModule} from "src/interfaces/IRouterModule.sol";

/// @title RouterModuleEnso
/// @notice A minimalist module that allows for the zapping of tokens using the Enso router
contract RouterModuleEnso is IRouterModule {
    string public constant name = type(RouterModuleEnso).name;
    string public constant version = "1.0.0";
    address public immutable ENSO_ROUTER;

    error InvalidAddress();

    constructor(address ensoRouter) {
        require(ensoRouter != address(0), InvalidAddress());
        ENSO_ROUTER = ensoRouter;
    }

    /// @notice Zaps from one token to another using the Enso router
    /// @param value The amount of value to send to the Enso router
    /// @param data The data to call the Enso router with
    /// @return response The response from the Enso router
    /// @dev This module must holds the token to be zapped in and must have approved the Enso router.
    ///      In order to do so, call the `RouterModuleERC20Management` module beforehand.
    ///      ```solidity
    ///      RouterModuleERC20Management.transferFromApprove(tokenIn, msg.sender, address(this), ENSO_ROUTER, amount);
    ///      ```
    function zap(uint256 value, bytes calldata data) external payable returns (bytes memory response) {
        response = Address.functionCallWithValue(ENSO_ROUTER, data, value);
    }
}
