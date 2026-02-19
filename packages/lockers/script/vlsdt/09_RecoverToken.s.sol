// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Script} from "forge-std/src/Script.sol";
import {FeeDistributor} from "src/vlSDT/FeeDistributor.sol";

contract RecoverToken is Script {
    function run() public {
        address[] memory feeDistributors = vm.envAddress("FEE_DISTRIBUTORS", ",");
        address token = vm.envAddress("TOKEN");

        vm.startBroadcast();
        for (uint256 i; i < feeDistributors.length; i++) {
            FeeDistributor feeDistributor = FeeDistributor(feeDistributors[i]);
            uint256 balance = IERC20(token).balanceOf(address(feeDistributor));
            require(balance > 0, "No tokens to recover");

            feeDistributor.recoverToken(token);
        }
        vm.stopBroadcast();

        for (uint256 i; i < feeDistributors.length; i++) {
            require(IERC20(token).balanceOf(feeDistributors[i]) == 0, "Tokens not recovered");
        }
    }
}
