// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {External} from "@address-book/src/ExternalEthereum.sol";
import {FXNLocker, FXNProtocol} from "@address-book/src/FXNEthereum.sol";
import {ILocker} from "src/interfaces/ILocker.sol";
import {FXNAccumulator} from "src/integrations/fx/Accumulator.sol";
import {BaseAccumulatorTest} from "test/fork/BaseAccumulatorTest.sol";

contract FXAccumulatorTest is BaseAccumulatorTest {
    address internal constant WSETH = External.WSTETH;

    constructor()
        BaseAccumulatorTest(
            20_187_797,
            "mainnet",
            FXNLocker.LOCKER,
            FXNLocker.SDTOKEN,
            FXNProtocol.VEFXN,
            FXNLocker.GAUGE,
            WSETH,
            FXNLocker.TOKEN
        )
    {}

    function _deployAccumulator() internal override returns (address payable accumulator) {
        accumulator = payable(new FXNAccumulator(address(liquidityGauge), locker, address(this)));

        /// Set up the accumulator in the locker.
        vm.prank(ILocker(locker).governance());
        ILocker(locker).setAccumulator(address(accumulator));
    }
}
