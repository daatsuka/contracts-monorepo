// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";
import {IPermit2, ISignatureTransfer} from "@shared/src/permit2/IPermit2.sol";
import {Vm} from "forge-std/src/Vm.sol";
import {Test} from "forge-std/src/Test.sol";

contract Permit2TestLibrary is Test {
    bytes32 constant PERMIT2_TOKEN_PERMISSIONS_TYPEHASH =
        keccak256("TokenPermissions(address token,uint256 amount)");
    bytes32 constant PERMIT2_TRANSFER_FROM_TYPEHASH =
        keccak256(
            "PermitTransferFrom(TokenPermissions permitted,address spender,uint256 nonce,uint256 deadline)TokenPermissions(address token,uint256 amount)"
        );

    function _utils_generatePermit2Payload(
        address from,
        address to,
        uint256 amount
    )
        internal
        returns (
            ISignatureTransfer.PermitTransferFrom memory,
            bytes memory,
            address
        )
    {
        Vm.Wallet memory account = vm.createWallet(vm.randomUint());
        return
            _utils_generatePermit2Payload(
                from,
                to,
                amount,
                account.privateKey,
                vm.randomUint(),
                block.timestamp
            );
    }

    function _utils_generatePermit2Payload(
        address from,
        address to,
        uint256 amount,
        uint256 signerKey
    )
        internal
        returns (
            ISignatureTransfer.PermitTransferFrom memory,
            bytes memory,
            address
        )
    {
        return
            _utils_generatePermit2Payload(
                from,
                to,
                amount,
                signerKey,
                vm.randomUint(),
                block.timestamp
            );
    }

    function _utils_generatePermit2Payload(
        address from,
        address to,
        uint256 amount,
        uint256 signerKey,
        uint256 nonce,
        uint256 deadline
    )
        internal
        view
        returns (
            ISignatureTransfer.PermitTransferFrom memory permit,
            bytes memory signature,
            address signer
        )
    {
        permit = ISignatureTransfer.PermitTransferFrom({
            permitted: ISignatureTransfer.TokenPermissions({
                token: from,
                amount: amount
            }),
            nonce: nonce,
            deadline: deadline
        });

        signature = _signPermit(permit, to, signerKey);
        return (permit, signature, vm.addr(signerKey));
    }

    function _utils_setInitialPermit2Allowance(
        address token,
        address account
    ) internal {
        vm.prank(account);
        IERC20(token).approve(CommonUniversal.PERMIT2, type(uint256).max);
    }

    ///////////////////////////////////////////////////////////////
    // --- SIGNATURE FUNCTIONS
    ///////////////////////////////////////////////////////////////
    function _signPermit(
        ISignatureTransfer.PermitTransferFrom memory permit,
        address spender,
        uint256 signerKey
    ) internal view returns (bytes memory sig) {
        bytes32 eip712Hash = _getEIP712Hash(permit, spender);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerKey, eip712Hash);
        return abi.encodePacked(r, s, v);
    }

    function _getEIP712Hash(
        ISignatureTransfer.PermitTransferFrom memory permit,
        address spender
    ) internal view returns (bytes32 eip712Hash) {
        return
            keccak256(
                abi.encodePacked(
                    "\x19\x01",
                    IPermit2(CommonUniversal.PERMIT2).DOMAIN_SEPARATOR(),
                    keccak256(
                        abi.encode(
                            PERMIT2_TRANSFER_FROM_TYPEHASH,
                            keccak256(
                                abi.encode(
                                    PERMIT2_TOKEN_PERMISSIONS_TYPEHASH,
                                    permit.permitted.token,
                                    permit.permitted.amount
                                )
                            ),
                            spender,
                            permit.nonce,
                            permit.deadline
                        )
                    )
                )
            );
    }
}
