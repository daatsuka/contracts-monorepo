// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

library BalancerProtocol {
    address internal constant BAL = 0x040d1EdC9569d4Bab2D15287Dc5A4F10F56a56B8;
    address internal constant CHILD_GAUGE_FACTORY = 0x6817149cb753BF529565B4D023d7507eD2ff4Bc0;
    address internal constant PSEUDO_MINTER = 0xc3ccacE87f6d3A81724075ADcb5ddd85a8A1bB68;
    address internal constant VE_BOOST = 0x6B5dA774890Db7B7b96C6f44e6a4b0F657399E2e;
}

library BalancerVotemarket {
    address internal constant BALANCER_STAKE_DAO_LOCKER_VM_RECIPIENT = 0xC55246A0eb6046c6917145d37a94DFAB490890e3;
    address internal constant PLATFORM = 0xDD2FaD5606cD8ec0c3b93Eb4F9849572b598F4c7;
    address internal constant BALANCER_AURA_LOCKER_VM_RECIPIENT = 0x0974b559631428391e6519E21B35c87c818cAC25;
    address internal constant ORACLE = 0x000000009f42db5807378c374da13c54C856c29c;
    address internal constant VERIFIER = 0x895936A83c8d992Ce94898f04Ad6a93ed0A33EfB;
}

library BalancerStrategy {
    address internal constant ACCOUNTANT = 0xC64dDf4bAB7fDEcA7086ec22d785472ABc29364a;
    address internal constant GATEWAY = 0x9690ED6301D89C51E159aBe8c81aF69d1E152e6A;

    address internal constant STRATEGY = 0xE1F55D0fF61e0437dc62ecC9c4B702f5Ff76b865;

    address internal constant AURA_SIDECAR_IMPLEMENTATION = 0xA20543BF26D8F85613767f20a4Ffb85f7dd2A6a7;
    address internal constant AURA_SIDECAR_FACTORY = 0x2A198E3c2064561f21fD82D815Bd9fe2d4AcC99D;

    address internal constant ALLOCATOR = 0x18e8A91764F07ecaBB904de3D41934748754B657;
    address internal constant FACTORY = 0xf61c1bDdFc0702d78267aDc17D35bB8B13ABd8cC;

    address internal constant BOOST_PROVIDER_ADAPTER = 0xE25217F8FD0e96A95F1cFd0130810C893a000E4f;

    address internal constant REWARD_VAULT_IMPLEMENTATION = 0xE83CEaf7e5dBC05b0cC4e5791e93809778E3A8CD;
    address internal constant REWARD_RECEIVER_IMPLEMENTATION = 0xE0e22de5d898Aeb29092Adc38Ac9050b81877cEa;
}
