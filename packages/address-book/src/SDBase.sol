// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

library Core {
    address internal constant TREASURY = 0x5DA07af8913A4EAf09E5F569c20138b658906c17;
    address internal constant GOVERNANCE = 0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765;
    address internal constant DEPLOYER = 0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62;
    address internal constant STRATEGY_FEES_RECIPIENT = 0x239Fe53F10Fe77E9C6ed896E3Ae4aB8E43EeD082;

    // Automation
    address internal constant ALL_MIGHT = 0x0000000a3Fc396B89e4c11841B39D9dff85a5D05;
    address internal constant AUTOMATION = 0x90569D8A1cF801709577B24dA526118f0C83Fc75;

    /// UNIVERSAL BOOST REGISTRY
    address internal constant UNIVERSAL_BOOST_REGISTRY = 0x647405FB7BBc2D9A3e5Df70Df3a1D65fcD6bDd3B;
}

library Router {
    address internal constant STAKEDAO_ROUTER = 0x0f542fA75c871EB1b93Ef881b73e46acF733392f;
}

library Votemarket {
    address internal constant CAMPAIGN_REMOTE_MANAGER = 0x53aD4Cd1F1e52DD02aa9FC4A8250A1b74F351CA2;
    address internal constant HOOKS_REFUND = 0x7a3830C1383312985cc2256F22ba6a0ce25c4304;
    address internal constant HOOKS_LIQUIDITY_MINING = 0x68654D460fDF3231B49B25817cBBD72d8d291Fcf;
}

library Zap {
    address internal constant ENSO_ROUTER = 0xF75584eF6673aD213a685a1B58Cc0330B8eA22Cf;
}
