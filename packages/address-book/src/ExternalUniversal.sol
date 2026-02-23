// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

/// @notice Generic third-party addresses not tied to any supported protocol. Excluded from generated outputs.
library ExternalUniversal {
    // FACTORY
    address internal constant CREATE2_FACTORY = 0x0000000000FFe8B47B3e2130213B802212439497;
    address internal constant CREATEX_FACTORY = 0xba5Ed099633D3B313e4D5F7bdc1305d3c28ba5Ed;

    // SAFE
    address internal constant SAFE_PROXY_FACTORY = 0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67;
    address internal constant SAFE_SINGLETON = 0x41675C099F32341bf84BFc5382aF534df5C7461a;
    address internal constant SAFE_L2_SINGLETON = 0xfb1bffC9d739B8D520DaF37dF666da4C687191EA;
    address internal constant SAFE_FALLBACK_HANDLER = 0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99;

    // LayerZero
    address internal constant LAYERZERO_ENDPOINT = 0x1a44076050125825900e736c501f859c50fE728c;

    // Permit2
    address internal constant PERMIT2 = 0x000000000022D473030F116dDEE9F6B43aC78BA3;

    // Succinct
    address internal constant SP1_VERIFIER_GATEWAY = 0x3B6041173B80E77f038f3F2C0f9744f04837185e;
}
