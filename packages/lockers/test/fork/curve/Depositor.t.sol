// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {CurveLocker, CurveProtocol, CurveStrategy} from "@address-book/src/CurveEthereum.sol";
import {IStrategy} from "@interfaces/stake-dao/IStrategyV2.sol";
import {ERC20} from "solady/src/tokens/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {CurveDepositor} from "src/integrations/curve/Depositor.sol";
import {BaseDepositorTest} from "test/fork/BaseDepositorTest.sol";

contract CurveDepositorTest is BaseDepositorTest {
    constructor()
        BaseDepositorTest(
            23_440_052, // blockNumber
            "mainnet", // chain
            CurveLocker.LOCKER, // locker
            CurveLocker.TOKEN, // token
            CurveLocker.SDTOKEN, // sdToken
            CurveProtocol.VECRV, // veToken
            CurveLocker.GAUGE // liquidityGauge
        )
    {}

    function _deployDepositor() internal override returns (address depositor) {
        depositor =
            address(new CurveDepositor(address(token), address(locker), address(sdToken), CurveStrategy.GATEWAY));

        address governance = 0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765;

        /// Setup new Fee Distributor.
        vm.prank(governance);
        _enableModule(governance, CurveStrategy.GATEWAY, address(depositor));

        // Ensure locker has approved veToken to spend CRV tokens
        // This is required for veCRV.increase_amount() which calls transferFrom(locker, veToken, amount)
        vm.prank(locker);
        IERC20(token).approve(veToken, type(uint256).max);
    }
}
