// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Core} from "@address-book/src/SDEthereum.sol";
import {YearnLocker} from "@address-book/src/YearnEthereum.sol";
import {DeployAccumulator} from "script/common/DeployAccumulator.sol";
import {YearnAccumulator} from "src/integrations/yearn/Accumulator.sol";

contract Deploy is DeployAccumulator {
    function run() public {
        vm.createSelectFork("mainnet");
        _run(Core.TREASURY, Core.LIQUIDITY_FEES_RECIPIENT, Core.GOVERNANCE);
    }

    function _deployAccumulator() internal override returns (address payable) {
        return
            payable(new YearnAccumulator(
                    address(YearnLocker.GAUGE), YearnLocker.LOCKER, msg.sender, YearnLocker.LOCKER
                ));
    }

    function _afterDeploy() internal virtual override {}

    function _beforeDeploy() internal virtual override {}
}
