// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

import {ExternalUniversal} from "./ExternalUniversal.sol";

/// @notice Generic third-party addresses not tied to any supported protocol. Excluded from generated outputs.
library External {
    address internal constant WETH = 0xe5D7C2a44FfDDf6b295A15c148167daaAf5Cf34f;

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
