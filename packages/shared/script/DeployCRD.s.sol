// SPDX-License-Identifier: Unlicense
pragma solidity ^0.8.19;

import "forge-std/src/Test.sol";
import "forge-std/src/Script.sol";
import {External} from "@address-book/src/ExternalPolygon.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {CampaignRewardsDistributor} from "src/distributors/CampaignRewardsDistributor.sol";

interface ImmutableCreate2Factory {
    function safeCreate2(bytes32, bytes memory) external;
}

contract DeployCRD is Script, Test {
    address public OWNER = address(0x428419Ad92317B09FE00675F181ac09c87D16450);

    function run() public {
        vm.startBroadcast();

        ImmutableCreate2Factory factory = ImmutableCreate2Factory(External.CREATE2_FACTORY);

        bytes32 initalizeCode = keccak256(
            abi.encodePacked(
                type(CampaignRewardsDistributor).creationCode, abi.encode(OWNER, 0, bytes32(0), bytes32(0))
            )
        );
        console.logBytes32(initalizeCode);

        bytes32 salt = bytes32(
            abi.encodePacked(
                bytes20(OWNER), // must match caller
                uint96(5) // free entropy
            )
        );

        address expectedAddress = computeCreate2Address(
            salt,
            keccak256(
                abi.encodePacked(
                    type(CampaignRewardsDistributor).creationCode, abi.encode(OWNER, 0, bytes32(0), bytes32(0))
                )
            ),
            address(factory)
        );

        _deployMerkleDistributor(factory, salt, expectedAddress);

        vm.stopBroadcast();
    }

    function _deployMerkleDistributor(ImmutableCreate2Factory factory, bytes32 salt, address expectedAddress) internal {
        factory.safeCreate2(
            salt,
            abi.encodePacked(
                type(CampaignRewardsDistributor).creationCode, abi.encode(OWNER, 0, bytes32(0), bytes32(0))
            )
        );

        CampaignRewardsDistributor cRD = CampaignRewardsDistributor(address(expectedAddress));

        if (address(cRD.owner()) != OWNER) revert("NOPE");

        cRD.setAuthorizedProvider(address(0xF0000058000021003E4754dCA700C766DE7601C2));
        cRD.setRootUpdater(address(0x0000000a3Fc396B89e4c11841B39D9dff85a5D05), true);
    }
}
