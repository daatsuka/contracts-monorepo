// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

import {ExternalUniversal} from "./ExternalUniversal.sol";

/// @notice Generic third-party addresses not tied to any supported protocol. Excluded from generated outputs.
library External {
    address internal constant WETH = 0x4200000000000000000000000000000000000006;
    address internal constant GHO = 0x6Bb7a212910682DCFdbd5BCBb3e28FB4E8da10Ee;

    // DEPLOYER
    address internal constant CREATE2_FACTORY = ExternalUniversal.CREATE2_FACTORY;
    address internal constant CREATE3_FACTORY = ExternalUniversal.CREATEX_FACTORY;

    // SAFE
    address internal constant SAFE_PROXY_FACTORY = ExternalUniversal.SAFE_PROXY_FACTORY;
    address internal constant SAFE_SINGLETON = ExternalUniversal.SAFE_SINGLETON;
    address internal constant SAFE_FALLBACK_HANDLER = ExternalUniversal.SAFE_FALLBACK_HANDLER;

    // LayerZero
    address internal constant LAYERZERO_ENDPOINT = ExternalUniversal.LAYERZERO_ENDPOINT;
}
