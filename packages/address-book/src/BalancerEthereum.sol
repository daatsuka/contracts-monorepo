// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

/// @notice External protocol addresses, not part of Stake DAO. Excluded from generated outputs.
library BalancerProtocol {
    address internal constant HELPER = 0x5aDDCCa35b7A0D07C74063c48700C8590E87864E;
    address internal constant VEBAL = 0xC128a9954e6c874eA3d62ce62B468bA073093F25;
    address internal constant BAL = 0xba100000625a3754423978a60c9317c58a424e3D;

    address internal constant VE_BOOST = 0x2cf8e145Bdfe7c52b49AD9bB3c294a31B2736c59;
    address internal constant FEE_DISTRIBUTOR = 0xD3cf852898b21fc233251427c2DC93d3d604F3BB;
    address internal constant GAUGE_CONTROLLER = 0xC128468b7Ce63eA702C1f104D55A2566b13D3ABD;
    address internal constant MINTER = 0x239e55F427D44C3cc793f49bFB507ebe76638a2b;

    address internal constant AURA_PROXY = 0xaF52695E1bB01A16D33D7194C28C42b10e0Dbec2;
}

library BalancerLocker {
    address internal constant TOKEN = 0x5c6Ee304399DBdB9C8Ef030aB642B10820DB8F56;
    address internal constant SDTOKEN = 0xF24d8651578a55b0C119B9910759a351A3458895;
    address internal constant LOCKER = 0xea79d1A83Da6DB43a85942767C389fE0ACf336A5;
    address internal constant DEPOSITOR = 0x3e0d44542972859de3CAdaF856B1a4FD351B4D2E;
    address internal constant GAUGE = 0x3E8C72655e48591d93e6dfdA16823dB0fF23d859;
    address internal constant ACCUMULATOR = 0x8966893fE9c019B3697CD196bad1b21337c27776;

    address internal constant VOTER = 0xff09A9b50A4E9b9AB95D2DCb552E8469f9c891Ff;

    address internal constant STRATEGY = 0x873b031Ea6E4236E44d933Aae5a66AF6d4DA419d;
    address internal constant FACTORY = 0x6e37f0f744377936205610591Eb8787d7bE7946f;
}

library BalancerVotemarket {
    address internal constant PLATFORM = 0x0000000446b28e4c90DbF08Ead10F3904EB27606;
    address internal constant BALANCER_STAKE_DAO_LOCKER_VM_RECIPIENT = 0xC55246A0eb6046c6917145d37a94DFAB490890e3;
}

library BalancerStrategy {
    address internal constant ACCOUNTANT = 0xC64dDf4bAB7fDEcA7086ec22d785472ABc29364a;
    address internal constant GATEWAY = 0x9690ED6301D89C51E159aBe8c81aF69d1E152e6A;

    address internal constant STRATEGY = 0x168A0F1C14615B088cE0aab410DBCc09d94214c2;

    address internal constant AURA_SIDECAR_IMPLEMENTATION = 0x6aad2a6274843546c585Cc22270fB02f26c87896;
    address internal constant AURA_SIDECAR_FACTORY = 0x5db4c1A284bf14946CAd63236C98B249D0942505;

    address internal constant ALLOCATOR = 0xa1B3d61156d45F3FD293040604dFcB1b0776350a;
    address internal constant FACTORY = 0x1A77424eB212a9C9580653C019Cda7441850D81D;

    address internal constant VE_BOOST_DELEGATION = 0xFdA13d04E56Ffcc7D2Aa4Ee93FB59b49afeB1688;

    /// @notice Balancer-specific RewardVault implementation with PROTOCOL_ID = BALANCER
    /// @dev Deployed via CREATE3 with salt: keccak256("STAKEDAO.STRATEGIES.BALANCER.RewardVault.V1.0.0")
    address internal constant REWARD_VAULT_IMPLEMENTATION = 0xE83CEaf7e5dBC05b0cC4e5791e93809778E3A8CD;
}
