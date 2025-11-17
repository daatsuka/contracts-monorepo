// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity 0.8.28;

import {HandlerContext} from "@safe/contracts/handler/HandlerContext.sol";
import {ERC1155TokenReceiver} from "@safe/contracts/interfaces/ERC1155TokenReceiver.sol";
import {ERC777TokensRecipient} from "@safe/contracts/interfaces/ERC777TokensRecipient.sol";
import {ERC721TokenReceiver} from "@safe/contracts/interfaces/ERC721TokenReceiver.sol";
import {IERC165} from "@safe/contracts/interfaces/IERC165.sol";

/// @dev The TokenCallbackHandler from the @safe repository exposes non-virtual functions
contract TokenCallbackHandler is
    HandlerContext,
    ERC1155TokenReceiver,
    ERC777TokensRecipient,
    ERC721TokenReceiver,
    IERC165
{
    /**
     * @inheritdoc ERC1155TokenReceiver
     */
    function onERC1155Received(address, address, uint256, uint256, bytes calldata)
        external
        view
        virtual
        override
        onlyFallback
        returns (bytes4)
    {
        return 0xf23a6e61;
    }

    /**
     * @inheritdoc ERC1155TokenReceiver
     */
    function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata)
        external
        view
        virtual
        override
        onlyFallback
        returns (bytes4)
    {
        return 0xbc197c81;
    }

    /**
     * @inheritdoc ERC721TokenReceiver
     */
    function onERC721Received(address, address, uint256, bytes calldata)
        external
        virtual
        override
        onlyFallback
        returns (bytes4)
    {
        return 0x150b7a02;
    }

    /**
     * @inheritdoc ERC777TokensRecipient
     * @dev Account that wishes to receive the tokens also needs to register the implementer (this contract) via the ERC-1820 interface registry.
     *      From the standard: "This is done by calling the setInterfaceImplementer function on the ERC-1820 registry with the holder address as
     *      the address, the keccak256 hash of ERC777TokensSender (0x29ddb589b1fb5fc7cf394961c1adf5f8c6454761adf795e67fe149f658abe895) as the
     *      interface hash, and the address of the contract implementing the ERC777TokensSender as the implementer."
     */
    function tokensReceived(address, address, address, uint256, bytes calldata, bytes calldata)
        external
        pure
        virtual
        override
    {
        // We implement this for completeness, doesn't really have any value
    }

    /**
     * @inheritdoc IERC165
     */
    function supportsInterface(bytes4 interfaceId) external view virtual override returns (bool) {
        return interfaceId == type(ERC1155TokenReceiver).interfaceId
            || interfaceId == type(ERC721TokenReceiver).interfaceId || interfaceId == type(IERC165).interfaceId;
    }
}

interface IYieldBasisReceiver {
    function onYieldBasisVeReceived(address from) external;
}

/// @title YieldBasisFallbackHandler
/// @notice Token callback handler extended to notify the Yield Basis depositor when the Safe receives a veNFT.
contract YieldBasisFallbackHandler is TokenCallbackHandler {
    /// @notice Thrown when the depositor callback reverts.
    error DepositorCallFailed(bytes revertData);

    /// @notice Thrown when a zero address is provided.
    error ZeroAddress();

    /// @notice Thrown when the caller is not the Safe.
    error NotSafe();

    /// @notice Thrown when the appended caller is not the ve token contract.
    error NotVeToken();

    /// @notice Address of the Safe contract.
    address public immutable SAFE;

    /// @notice Address of the depositor that should be called on veNFT receptions.
    address public immutable DEPOSITOR;

    /// @notice Address of the Yield Basis voting escrow contract.
    address public immutable VE_TOKEN;

    constructor(address depositor, address veToken, address safe) {
        require(depositor != address(0) && veToken != address(0) && safe != address(0), ZeroAddress());

        DEPOSITOR = depositor;
        VE_TOKEN = veToken;
        SAFE = safe;
    }

    /// @inheritdoc ERC721TokenReceiver
    function onERC721Received(address, address from, uint256, bytes calldata)
        external
        override
        onlyFallback
        returns (bytes4)
    {
        require(msg.sender == SAFE, NotSafe());
        require(_msgSender() == VE_TOKEN, NotVeToken());

        IYieldBasisReceiver(DEPOSITOR).onYieldBasisVeReceived(from);

        return 0x150b7a02;
    }
}
