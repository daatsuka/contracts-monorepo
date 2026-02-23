// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Core} from "@address-book/src/SDEthereum.sol";
import {ITransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {Script} from "forge-std/src/Script.sol";
import {IVeSDT} from "src/interfaces/IVeSDT.sol";
import {vlSDT} from "src/vlSDT.sol";

contract MigrateVESDT is Script {
    address internal constant VE_SDT = Core.VESDT;

    function run() public returns (address veSDTProxy, address veSDTImplementation) {
        address vlsdt = vm.envAddress("VLSDT");

        veSDTProxy = VE_SDT;
        address proxyAdmin = IVeSDT(veSDTProxy).admin();

        vm.startBroadcast();
        require(msg.sender == proxyAdmin, "Only the admin of veSDT can migrate");

        // Migrate veSDT to the v2 implementation
        veSDTImplementation = deployCode("src/veSDT.json");
        ITransparentUpgradeableProxy(veSDTProxy)
            .upgradeToAndCall(veSDTImplementation, abi.encodeWithSelector(IVeSDT.initialize.selector, vlsdt));

        require(IVeSDT(veSDTProxy).vlSDT() == vlsdt, "veSDT not upgraded to vlSDT");
        vm.stopBroadcast();
    }
}
