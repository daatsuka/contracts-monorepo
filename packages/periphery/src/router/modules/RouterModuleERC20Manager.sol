// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IERC20, SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Permit2} from "@shared/src/permit2/Permit2.sol";
import {RouterModuleBase} from "src/router/modules/RouterModuleBase.sol";

/// @title RouterModuleERC20Manager
/// @notice A module that allows for the management of ERC20 tokens
/// @dev    This module is expected to be used in composition with the other modules of the router.
contract RouterModuleERC20Manager is RouterModuleBase {
    using SafeERC20 for IERC20;
    using Permit2 for IERC20;

    string public constant name = type(RouterModuleERC20Manager).name;
    string public constant version = "1.1.0";

    function approve(IERC20 token, address spender, uint256 amount) public onlyDelegateCall {
        token.approve(spender, amount);
    }

    function forceApprove(IERC20 token, address spender, uint256 amount) public onlyDelegateCall {
        token.forceApprove(spender, amount);
    }

    function transfer(IERC20 token, address to, uint256 amount) external onlyDelegateCall {
        token.safeTransfer(to, amount);
    }

    function transferFrom(IERC20 token, address from, address to, uint256 amount) public onlyDelegateCall {
        token.safeTransferFrom(from, to, amount);
    }

    function transferFromApprove(IERC20 token, address from, address to, address spender, uint256 amount)
        external
        onlyDelegateCall
    {
        transferFrom(token, from, to, amount);
        approve(token, spender, amount);
    }

    function transferFromForceApprove(IERC20 token, address from, address to, address spender, uint256 amount)
        external
        onlyDelegateCall
    {
        transferFrom(token, from, to, amount);
        forceApprove(token, spender, amount);
    }

    function transferFromPermit2(
        IERC20 token,
        address from,
        address to,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) public onlyDelegateCall {
        token.permitTransferFrom(from, to, amount, nonce, deadline, signature);
    }

    function transferFromPermit2Approve(
        IERC20 token,
        address from,
        address to,
        address spender,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) external onlyDelegateCall {
        transferFromPermit2(token, from, to, amount, nonce, deadline, signature);
        approve(token, spender, amount);
    }
}
