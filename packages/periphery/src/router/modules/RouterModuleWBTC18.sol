// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {RouterModuleBase} from "src/router/modules/RouterModuleBase.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";

/// @title RouterModuleWBTC18
/// @notice Router module for unwrapping WBTC18 to WBTC
/// @dev WBTC18 is an 18-decimal wrapper around WBTC (8 decimals) used to avoid
///      precision loss when distributing gauge rewards. This module allows users
///      to unwrap WBTC18 claimed from gauges back to native WBTC.
contract RouterModuleWBTC18 is RouterModuleBase {
    string public constant name = type(RouterModuleWBTC18).name;
    string public constant version = "1.0.0";

    error UnwrapFailed();

    /// @notice Unwrap WBTC18 to WBTC and send to caller
    /// @param amount Amount of WBTC18 to unwrap (18 decimals)
    /// @dev The router must own the WBTC18 tokens when this function is called.
    ///      Typically used after calling `RouterModuleSDToken.claimFor(gauge)` which
    ///      claims gauge rewards (including WBTC18) to the router.
    ///      Conversion: wbtcAmount = wbtc18Amount / 1e10
    function unwrap(uint256 amount) external onlyDelegateCall {
        if (!IWBTC18(Common.WBTC18).withdrawTo(msg.sender, amount)) revert UnwrapFailed();
    }
}

interface IWBTC18 {
    /// @notice Unwrap WBTC18 to WBTC
    /// @param account Recipient of the unwrapped WBTC
    /// @param amount Amount of WBTC18 to unwrap (18 decimals)
    /// @return success True if the unwrap succeeded
    function withdrawTo(address account, uint256 amount) external returns (bool);
}
