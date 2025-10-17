// SPDX-License-Identifier: Unlicense
pragma solidity ^0.8.19;

import "forge-std/src/Test.sol";
import "forge-std/src/Script.sol";
import {Common} from "@address-book/src/CommonPolygon.sol";
import {Merkl} from "src/distributors/Merkl.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

interface ImmutableCreate2Factory {
    function safeCreate2(bytes32, bytes memory) external;
}

contract DeployMerkl is Script, Test {

    address public USDC_MAINNET = address(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48);
    address public SDCRV_CURVE_GAUGE = address(0x26F7786de3E6D9Bd37Fcf47BE6F2bC455a21b74A);
    address public OWNER = address(0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266);

    function run() public {
        vm.startBroadcast();

        ImmutableCreate2Factory factory = ImmutableCreate2Factory(Common.CREATE2_FACTORY);

        bytes32 initalizeCode = keccak256(
            abi.encodePacked(
                type(Merkl).creationCode, abi.encode(OWNER, 0, bytes32(0), bytes32(0))
            )
        );
        console.logBytes32(initalizeCode);

        bytes32 salt = bytes32(
            abi.encodePacked(
                bytes20(OWNER), // must match caller
                uint96(5)            // free entropy
            )
        );

        address expectedAddress = computeCreate2Address(
            salt,
            keccak256(abi.encodePacked(
                type(Merkl).creationCode,
                abi.encode(OWNER, 0, bytes32(0), bytes32(0))
            )),
            address(factory)
        );

        _deployMerkleDistributor(factory, salt, expectedAddress);

        vm.stopBroadcast();
    }

    function _deployMerkleDistributor(ImmutableCreate2Factory factory, bytes32 salt, address expectedAddress)
        internal
    {
        factory.safeCreate2(
            salt,
            abi.encodePacked(
                type(Merkl).creationCode, abi.encode(OWNER, 0, bytes32(0), bytes32(0))
            )
        );

        Merkl merkl = Merkl(address(expectedAddress));

        if (address(merkl.owner()) != OWNER) revert("NOPE");

        uint256 _amount = 1000000000;

        Merkl.CrossChainIncentive memory incentive = Merkl.CrossChainIncentive({
            gauge: SDCRV_CURVE_GAUGE,
            reward: USDC_MAINNET,
            amount: _amount,
            duration: 3600, // 1h
            manager: OWNER
        });

        // Send USDC to the merkle
        IERC20(USDC_MAINNET).approve(expectedAddress, _amount);
        IERC20(USDC_MAINNET).transfer(expectedAddress, _amount);

        merkl.receiveMessage(1, OWNER, abi.encode(incentive));
    }
}