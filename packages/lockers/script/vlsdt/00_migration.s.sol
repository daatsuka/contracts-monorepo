// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {ITransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {Script} from "forge-std/src/Script.sol";
import {IVeSDT} from "src/interfaces/IVeSDT.sol";
import {vlSDT} from "src/vlSDT/vlSDT.sol";

contract MigrateVESDTtoVLSDT is Script {
    address internal constant VE_SDT = DAO.VESDT;

    function run() public returns (vlSDT vlsdt, address veSDTImplementation, address veSDTProxy) {
        veSDTProxy = VE_SDT;
        address proxyAdmin = IVeSDT(veSDTProxy).admin();

        address boostRegistry = vm.envAddress("BOOST_REGISTRY");

        vm.startBroadcast();
        require(msg.sender == proxyAdmin, "Only the admin of veSDT can migrate");

        // 1. Deploy vlSDT contract and transfer governance to DAO
        vlsdt = new vlSDT(DAO.GOVERNANCE, boostRegistry);

        // 2. Deploy the version 2 of the veSDT implementation
        veSDTImplementation = deployCode("src/vlSDT/veSDT.json");

        // 3. Upgrade the veSDT proxy to the version 2 implementation
        ITransparentUpgradeableProxy(veSDTProxy)
            .upgradeToAndCall(veSDTImplementation, abi.encodeWithSelector(IVeSDT.initialize.selector, address(vlsdt)));

        require(IVeSDT(veSDTProxy).vlSDT() == address(vlsdt), "veSDT not upgraded to vlSDT");
        vm.stopBroadcast();
    }
}
