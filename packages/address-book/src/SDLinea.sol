// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

library Core {
    address internal constant TREASURY = 0x5DA07af8913A4EAf09E5F569c20138b658906c17;
    address internal constant GOVERNANCE = 0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765;
    address internal constant DEPLOYER = 0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62;
    address internal constant STRATEGY_FEES_RECIPIENT = 0x239Fe53F10Fe77E9C6ed896E3Ae4aB8E43EeD082;
}

library Router {
    address internal constant STAKEDAO_ROUTER = 0x0f542fA75c871EB1b93Ef881b73e46acF733392f;
}

library Zap {
    address internal constant ENSO_ROUTER = 0xA146d46823f3F594B785200102Be5385CAfCE9B5;
}
