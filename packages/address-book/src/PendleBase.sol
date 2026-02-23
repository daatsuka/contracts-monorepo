// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

/// @notice External protocol addresses, not part of Stake DAO. Excluded from generated outputs.
library PendleProtocol {
    address internal constant PENDLE = 0xA99F6e6785Da0F5d6fB42495Fe424BCE029Eeb3E;
    address internal constant VEPENDLE = 0x051dcd6a80f11fE68F77Fb0EBdE03853FA96B1fD;
    address internal constant GAUGE_CONTROLLER = 0x17F100fB4bE2707675c6439468d38249DD993d58;
}

library PendleLocker {
    address internal constant TOKEN = 0xA99F6e6785Da0F5d6fB42495Fe424BCE029Eeb3E;
}

library PendleVotemarket {
    address internal constant PENDLE_STAKE_DAO_LOCKER_VM_RECIPIENT = 0x0000000095310137125f82f37FBe5D2F99279947;
    address internal constant PLATFORM = 0x105694FC5204787eD571842671d1262A54a8135B;
}
