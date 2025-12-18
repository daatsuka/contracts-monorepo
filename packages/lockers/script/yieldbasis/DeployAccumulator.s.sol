// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";
import {YieldBasisLocker, YieldBasisProtocol} from "@address-book/src/YieldbasisEthereum.sol";

import {YieldBasisAccumulator} from "src/integrations/yieldbasis/Accumulator.sol";

/// @title DeployYieldBasisAccumulator
/// @notice Deployment script for YieldBasis Accumulator
/// @dev Flow: FeeDistributor pays YB LP tokens → Accumulator charges fees → AllMight swaps to WBTC18 → notify gauge
contract DeployYieldBasisAccumulator is Script {
    address internal constant GAUGE = YieldBasisLocker.GAUGE;
    address internal constant LOCKER = YieldBasisLocker.LOCKER;
    address internal constant GOVERNANCE = DAO.GOVERNANCE;

    // YB LP tokens (reward tokens from FeeDistributor)
    address internal constant YB_WBTC = YieldBasisProtocol.YB_WBTC;
    address internal constant YB_CBBTC = YieldBasisProtocol.YB_CBBTC;
    address internal constant YB_TBTC = YieldBasisProtocol.YB_TBTC;

    // Additional reward tokens (native BTC tokens)
    address internal constant CBBTC = Common.CBBTC;
    address internal constant TBTC = Common.TBTC;
    address internal constant WBTC = Common.WBTC;

    // WBTC18 = 18-decimal wrapper for gauge rewards (avoids precision loss)
    address internal constant WBTC18 = Common.WBTC18;

    // AllMight (Weiroll VM) - operator for withdraw/swap/notify flow
    address internal constant ALLMIGHT = 0xDBd24b092f686b12650EC1450e3A7138F714506c;

    function run() public {
        vm.createSelectFork("mainnet");
        vm.startBroadcast();

        // Extra reward tokens (yb-cbBTC, yb-tBTC, cbBTC, tBTC, WBTC) - yb-WBTC is primary
        address[] memory extraRewardTokens = new address[](5);
        extraRewardTokens[0] = YB_CBBTC;
        extraRewardTokens[1] = YB_TBTC;
        extraRewardTokens[2] = CBBTC;
        extraRewardTokens[3] = TBTC;
        extraRewardTokens[4] = WBTC;

        new YieldBasisAccumulator(GAUGE, LOCKER, GOVERNANCE, YB_WBTC, extraRewardTokens);

        vm.stopBroadcast();

        // ================================================================
        // POST-DEPLOYMENT STEPS (governance multisig)
        // ================================================================
        //
        // 1. Enable accumulator as module on locker Safe
        //    locker.enableModule(accumulator)
        //
        // 2. Set fee splits (15% total: 5% each)
        //    accumulator.setFeeSplit([
        //      {receiver: LIQUIDITY_FEE_RECIPIENT, fee: 5e16},
        //      {receiver: TREASURY_FEE_RECIPIENT, fee: 5e16},
        //      {receiver: VESDT_FEE_RECIPIENT, fee: 5e16}
        //    ])
        //
        // 3. Allow AllMight as operator
        //    accumulator.allowAddress(ALLMIGHT)
        //
        // 4. Set locker as distributor for WBTC18 on gauge
        //    gauge.add_reward(WBTC18, LOCKER)  // or set_reward_distributor if exists
        //
        // 5. Approve gauge to spend WBTC18 from locker
        //    accumulator.approveTokenOnLocker(WBTC18)
        //
        // ================================================================
        // NOTES
        // ================================================================
        //
        // - WARNING: notifyReward() accepts any token - operator MUST use a 18-decimal token
        //   Using 8-decimal tokens causes precision loss in gauge
        //
        // - feeReceiver/accountant from base are unused - fees go via feeSplits
        //
        // - AllMight has full withdraw rights - treat as trusted as governance
        //
        // ================================================================
    }
}
