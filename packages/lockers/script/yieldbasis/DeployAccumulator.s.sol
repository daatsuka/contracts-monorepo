// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";

import {DAO} from "@address-book/src/DaoEthereum.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";
import {YieldBasisLocker} from "@address-book/src/YieldbasisEthereum.sol";

import {YieldBasisAccumulator} from "src/integrations/yieldbasis/Accumulator.sol";

/// @title DeployYieldBasisAccumulator
/// @notice Deployment script for YieldBasis Accumulator
/// @dev Flow: FeeDistributor pays WBTC/CBBTC/TBTC → Accumulator charges fees → AllMight swaps to WBTC18 → notify gauge
contract DeployYieldBasisAccumulator is Script {
    address internal constant GAUGE = YieldBasisLocker.GAUGE;
    address internal constant LOCKER = YieldBasisLocker.LOCKER;
    address internal constant GOVERNANCE = DAO.GOVERNANCE;

    // Reward tokens claimed from FeeDistributor
    address internal constant WBTC = Common.WBTC;
    address internal constant CBBTC = Common.CBBTC;
    address internal constant TBTC = Common.TBTC;

    // WBTC18 = 18-decimal wrapper for gauge rewards (avoids precision loss with 8-decimal WBTC)
    address internal constant WBTC18 = Common.WBTC18;

    // AllMight (Weiroll VM) - operator for withdraw/swap/notify flow
    address internal constant ALLMIGHT = 0xDBd24b092f686b12650EC1450e3A7138F714506c;

    function run() public {
        vm.createSelectFork("mainnet");
        vm.startBroadcast();

        // Extra reward tokens (cbBTC, tBTC) - WBTC is primary
        address[] memory extraRewardTokens = new address[](2);
        extraRewardTokens[0] = CBBTC;
        extraRewardTokens[1] = TBTC;

        new YieldBasisAccumulator(GAUGE, LOCKER, GOVERNANCE, WBTC, extraRewardTokens);

        vm.stopBroadcast();

        // ================================================================
        // POST-DEPLOYMENT STEPS (governance multisig)
        // ================================================================
        //
        // 1. Enable accumulator as module on locker Safe
        //    locker.enableModule(accumulator)
        //
        // 2. Approve FeeDistributor to be called by locker (if not already)
        //    May need to whitelist the claim() call on the Safe
        //
        // 3. Set fee splits (15% total: 5% each)
        //    accumulator.setFeeSplit([
        //      {receiver: LIQUIDITY_FEE_RECIPIENT, fee: 5e16},
        //      {receiver: TREASURY_FEE_RECIPIENT, fee: 5e16},
        //      {receiver: VESDT_FEE_RECIPIENT, fee: 5e16}
        //    ])
        //
        // 4. Allow AllMight as operator
        //    accumulator.allowAddress(ALLMIGHT)
        //
        // 5. Set locker as distributor for WBTC18 on gauge
        //    gauge.add_reward(WBTC18, LOCKER)  // or set_reward_distributor if exists
        //
        // 6. Approve gauge to spend WBTC18 from locker
        //    accumulator.approveTokenOnLocker(WBTC18)
        //
        // ================================================================
        // NOTES
        // ================================================================
        //  
        // - WARNING: notifyReward() accepts any token - operator MUST use a 18-decimal token
        //   Using 8-decimal tokens (WBTC/CBBTC) causes precision loss
        //
        // - feeReceiver/accountant from base are unused - fees go via feeSplits
        //
        // - AllMight has full withdraw rights
        //
        // ================================================================
    }
}
