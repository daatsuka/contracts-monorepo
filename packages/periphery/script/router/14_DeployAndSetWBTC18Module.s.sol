// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {RouterModuleWBTC18} from "src/router/modules/RouterModuleWBTC18.sol";
import {IRouter} from "src/router/interfaces/IRouter.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";

/// @title DeployAndSetWBTC18Module
/// @notice Deployment script for RouterModuleWBTC18
/// @dev Enables users to wrap WBTC → WBTC18 and unwrap WBTC18 → WBTC via the Router
contract DeployAndSetWBTC18Module is Script {
    address internal constant ROUTER = CurveStrategy.ROUTER;

    function _run(IRouter router) internal {
        router.setModule(RouterIdentifierMapping.WBTC18, address(new RouterModuleWBTC18()), true);
    }

    /// @notice Deploy the RouterModuleWBTC18 contract and set it in the Router
    function run() external {
        vm.startBroadcast();

        IRouter router = IRouter(ROUTER);
        _run(router);

        require(
            address(router.getModule(RouterIdentifierMapping.WBTC18)) != address(0),
            "Module not set"
        );

        vm.stopBroadcast();

        // ================================================================
        // POST-DEPLOYMENT NOTES
        // ================================================================
        //
        // The RouterModuleWBTC18 allows users to:
        // - wrap(account, amount): Wrap WBTC (8 decimals) → WBTC18 (18 decimals)
        // - unwrap(account, amount): Unwrap WBTC18 → WBTC
        //   - If amount == type(uint256).max, unwraps entire balance
        //
        // Use case: Users claiming WBTC18 rewards from YieldBasis gauge can
        // unwrap to WBTC in a single Router.execute() call.
        //
        // Example unwrap call via Router:
        //   bytes[] memory calls = new bytes[](1);
        //   calls[0] = bytes.concat(
        //       bytes1(RouterIdentifierMapping.WBTC18),
        //       abi.encodeWithSelector(RouterModuleWBTC18.unwrap.selector, recipient, type(uint256).max)
        //   );
        //   router.execute(calls);
        //
        // ================================================================
    }
}
