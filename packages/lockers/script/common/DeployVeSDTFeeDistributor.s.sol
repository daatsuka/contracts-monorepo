// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;
import {Script} from "forge-std/src/Script.sol";


contract DeployFeeDistributorUSDC is Script {
    function run() public returns (address) {
        vm.broadcast();
        return deployCode("FeeDistributor.vy", abi.encode(
            0x0C30476f66034E11782938DF8e4384970B6c9e8a, // veSDT
            1766016000,                                 // Dec 18, 2025 (Thursday)
            0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48, // USDC
            0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765, // admin
            0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765  // emergency_return
        ));
    }
}