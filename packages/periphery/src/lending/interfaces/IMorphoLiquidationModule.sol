// SPDX-License-Identifier: MIT
pragma solidity >=0.8.28;

import {MarketParams} from "@shared/src/interfaces/IMorpho.sol";

interface IMorphoLiquidationModule {
    error InvalidAddress();
    error OnlyMorphoBlue();

    function onMorphoLiquidate(uint256 repaidAssets, bytes calldata data) external;
    function sweepToken(address token, address to, uint256 amount) external;
    function liquidate(
        MarketParams calldata marketParams,
        address borrower,
        uint256 seizedAssets,
        uint256 repaidShares,
        bytes calldata swapData
    ) external returns (uint256, uint256);
}
