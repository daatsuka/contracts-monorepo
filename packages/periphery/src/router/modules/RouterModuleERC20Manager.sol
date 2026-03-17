// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {SafeERC20, IERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Permit2} from "@shared/src/permit2/Permit2.sol";
import {RouterModuleBase} from "src/router/modules/RouterModuleBase.sol";

/// @title RouterModuleERC20Manager
/// @notice A module that allows for the management of ERC20 tokens
/// @dev    This module is expected to be used in composition with the other modules of the router.
contract RouterModuleERC20Manager is RouterModuleBase {
    using Permit2 for IERC20;
    using SafeERC20 for IERC20;

    string public constant name = type(RouterModuleERC20Manager).name;
    string public constant version = "2.2.0";

    error ETHSweepFailed();

    function transferFromPermit2(
        IERC20 token,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) public onlyDelegateCall {
        token.permitTransferFrom(msg.sender, address(this), amount, nonce, deadline, signature);
    }

    /// @notice Sweeps the tokens held by the router to the caller.
    /// @param tokens The tokens to sweep. If the router does not hold the token, the function does not throw.
    /// @dev This function should be called at the end of a composition flow.
    ///      Any unswept tokens may be considered lost, as someone else is likely to monitor
    ///      the router and automatically sweep any forgotten tokens.
    ///      Use the composition with caution to avoid losing tokens.
    function sweep(address[] calldata tokens) external onlyDelegateCall {
        for (uint256 i; i < tokens.length; i++) {
            uint256 balance = IERC20(tokens[i]).balanceOf(address(this));
            if (balance > 0) IERC20(tokens[i]).safeTransfer(msg.sender, balance);
        }
    }

    /// @notice Sweeps the ETH held by the router to the caller.
    /// @dev This function should be called at the end of a composition flow.
    ///      Any unswept ETH may be considered lost, as someone else is likely to monitor
    ///      the router and automatically sweep any forgotten ETH.
    ///      Use the composition with caution to avoid losing ETH.
    function sweepETH() external onlyDelegateCall {
        (bool isOK,) = msg.sender.call{value: address(this).balance}("");
        require(isOK, ETHSweepFailed());
    }
}
