// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

/// @notice External protocol addresses, not part of Stake DAO. Excluded from generated outputs.
library Protocol {
    address internal constant YB = 0x01791F726B4103694969820be083196cC7c045fF;
    address internal constant VE_YB = 0x8235c179E9e84688FBd8B12295EfC26834dAC211;
    address internal constant GAUGE_CONTROLLER = 0x1Be14811A3a06F6aF4fA64310a636e1Df04c1c21;
    address internal constant PLUGIN = 0x2be6670DE1cCEC715bDBBa2e3A6C1A05E496ec78;
    address internal constant FEE_DISTRIBUTOR = 0xD11b416573EbC59b6B2387DA0D2c0D1b3b1F7A90;

    // LP tokens (reward tokens from FeeDistributor)
    address internal constant YB_WBTC = 0xfBF3C16676055776Ab9B286492D8f13e30e2E763;
    address internal constant YB_CBBTC = 0xAC0cfa7742069a8af0c63e14FFD0fe6b3e1Bf8D2;
    address internal constant YB_TBTC = 0xaC0a340C1644321D0BBc6404946d828c1EBfAC92;
}

library Locker {
    address internal constant TOKEN = 0x01791F726B4103694969820be083196cC7c045fF;
    address internal constant SDTOKEN = 0x0c057598dcE1891688829581f890DD2a3685a43f;
    address internal constant LOCKER = 0x0070D9adC687a28FBAcC0a0Aab24B90c037AD24e;
    address internal constant DEPOSITOR = 0xFB9Aa699f1BaDb31A7C4B40F7Fa1f49469595785;
    address internal constant GAUGE = 0x28604Ff7B4aEAE28d4d9e54d14038c910844343a;
}
