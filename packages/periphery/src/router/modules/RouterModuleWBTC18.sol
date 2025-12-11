// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {RouterModuleBase} from "src/router/modules/RouterModuleBase.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

/// @title RouterModuleWBTC18
/// @notice Router module for unwrapping WBTC18 (18 decimals) to WBTC (8 decimals)
contract RouterModuleWBTC18 is RouterModuleBase {
    string public constant name = type(RouterModuleWBTC18).name;
    string public constant version = "1.0.0";

    error UnwrapFailed();

    /// @notice Unwrap all router WBTC18 to WBTC and send to msg.sender
    /// @dev Must be composed with claimFor() in same tx to avoid leftover tokens being swept by others
    function unwrap() external onlyDelegateCall {
        uint256 balance = IERC20(Common.WBTC18).balanceOf(address(this));
        if (balance == 0) return;
        if (!IWBTC18(Common.WBTC18).withdrawTo(msg.sender, balance)) revert UnwrapFailed();
    }
}

interface IWBTC18 {
    function withdrawTo(address account, uint256 amount) external returns (bool);
}
