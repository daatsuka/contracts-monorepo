// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

library Votemarket {
    address internal constant CAMPAIGN_REMOTE_MANAGER = 0x53aD4Cd1F1e52DD02aa9FC4A8250A1b74F351CA2;
    address internal constant HOOKS_REFUND = 0x7a3830C1383312985cc2256F22ba6a0ce25c4304;
    address internal constant HOOKS_LIQUIDITY_MINING = 0x68654D460fDF3231B49B25817cBBD72d8d291Fcf;
    address internal constant DEPLOYER = 0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62;
}

library Zap {
    address internal constant ENSO_ROUTER = 0xF75584eF6673aD213a685a1B58Cc0330B8eA22Cf;
}
