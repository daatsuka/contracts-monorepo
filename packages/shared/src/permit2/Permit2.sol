/// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {IERC20, IERC20Metadata, IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {IPermit2, ISignatureTransfer} from "src/permit2/IPermit2.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";

/// @title Permit2 Library
/// @custom:contact contact@stakedao.org
library Permit2 {
    function permitTransferFrom(
        address token,
        address owner,
        address to,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) internal {
        IPermit2(CommonUniversal.PERMIT2).permitTransferFrom(
            ISignatureTransfer.PermitTransferFrom({
                permitted: ISignatureTransfer.TokenPermissions({
                    token: token,
                    amount: amount
                }),
                nonce: nonce,
                deadline: deadline
            }),
            ISignatureTransfer.SignatureTransferDetails({
                to: to,
                requestedAmount: amount
            }),
            owner,
            signature
        );
    }

    function permitTransferFrom(
        IERC20 token,
        address owner,
        address to,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) internal {
        permitTransferFrom(
            address(token),
            owner,
            to,
            amount,
            nonce,
            deadline,
            signature
        );
    }

    function permitTransferFrom(
        IERC20Metadata token,
        address owner,
        address to,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) internal {
        permitTransferFrom(
            address(token),
            owner,
            to,
            amount,
            nonce,
            deadline,
            signature
        );
    }

    function permitTransferFrom(
        IERC4626 token,
        address owner,
        address to,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) internal {
        permitTransferFrom(
            address(token),
            owner,
            to,
            amount,
            nonce,
            deadline,
            signature
        );
    }
}
