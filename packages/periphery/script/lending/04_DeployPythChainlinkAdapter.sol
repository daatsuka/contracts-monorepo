// SPDX-License-Identifier: Apache 2
pragma solidity ^0.8.0;

import {Script} from "forge-std/src/Script.sol";
import {PythChainlinkAdapter} from "src/lending/oracles/PythChainlinkAdapter.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";

contract PythAggregatorV3Deployment is Script {
    function run() external returns (PythChainlinkAdapter adapter) {
        bytes32 pythPriceFeed = vm.envBytes32("PYTH_PRICE_FEED_ID");
        require(pythPriceFeed != bytes32(0), "Pyth Price Feed ID not provided");

        address pyth = vm.envOr("PYTH", External.PYTH_CORE);

        vm.startBroadcast();
        adapter = new PythChainlinkAdapter(pyth, pythPriceFeed, 24 hours);
        vm.stopBroadcast();
    }
}
