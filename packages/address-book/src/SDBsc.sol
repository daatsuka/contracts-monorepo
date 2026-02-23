// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

library Core {
    address internal constant GOVERNANCE = 0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765;
    address internal constant TREASURY_MANAGER = 0xabd75fceC454573cDb89EB7904734B296657c61D;
    address internal constant DEPLOYER = 0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62;
    address internal constant STRATEGY_FEES_RECIPIENT = 0x239Fe53F10Fe77E9C6ed896E3Ae4aB8E43EeD082;

    // Automation
    address internal constant ALL_MIGHT = 0x0000000a3Fc396B89e4c11841B39D9dff85a5D05;
    address internal constant BOTMARKET = 0x1F18E2A3fB75D5f8d2a879fe11D7c30730236B8d;
}

library Zap {
    address internal constant ENSO_ROUTER = 0xF75584eF6673aD213a685a1B58Cc0330B8eA22Cf;
}
