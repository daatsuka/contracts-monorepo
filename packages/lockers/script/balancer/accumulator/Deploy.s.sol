// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {BalancerLocker, BalancerStrategy} from "@address-book/src/BalancerEthereum.sol";
import {Core} from "@address-book/src/SDEthereum.sol";
import {DeployAccumulator} from "script/common/DeployAccumulator.sol";
import {BalancerAccumulator} from "src/integrations/balancer/Accumulator.sol";

import {Enum} from "@safe/contracts/Safe.sol";
import {ISafe} from "src/interfaces/ISafe.sol";

contract Deploy is DeployAccumulator {
    function run() public {
        vm.createSelectFork("mainnet");
        _run(Core.TREASURY, Core.LIQUIDITY_FEES_RECIPIENT, Core.GOVERNANCE);
    }

    function _deployAccumulator() internal override returns (address payable) {
        return payable(new BalancerAccumulator(
            address(BalancerLocker.GAUGE),
            BalancerLocker.LOCKER,
            msg.sender,
            BalancerStrategy.GATEWAY
        ));
    }

    function _afterDeploy() internal virtual override {
        // Enable Accumulator as module on Gateway
        ISafe(BalancerStrategy.GATEWAY).execTransaction(
            BalancerStrategy.GATEWAY,
            0,
            abi.encodeWithSelector(ISafe.enableModule.selector, accumulator),
            Enum.Operation.Call,
            0, 0, 0, address(0), payable(0),
            abi.encodePacked(uint256(uint160(msg.sender)), uint8(0), uint256(1))
        );
    }

    function _beforeDeploy() internal virtual override {}
}
