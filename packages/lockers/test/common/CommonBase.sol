// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {Core} from "@address-book/src/SDEthereum.sol";
import {ERC20} from "solady/src/tokens/ERC20.sol";
import {AccumulatorBase} from "src/AccumulatorBase.sol";
import {DepositorBase} from "src/DepositorBase.sol";
import {ILiquidityGauge} from "src/interfaces/ILiquidityGauge.sol";

import {SafeLibrary} from "test/common/SafeLibrary.sol";
import {IModuleManager} from "@interfaces/safe/IModuleManager.sol";

abstract contract CommonBase {
    address public locker;
    address public token;
    address public sdToken;
    address public veToken;

    address public accountant;

    ERC20 public rewardToken;
    ERC20 public strategyRewardToken;

    ILiquidityGauge public liquidityGauge;

    AccumulatorBase public accumulator;

    DepositorBase public depositor;

    address public treasuryRecipient = Core.TREASURY;
    address public liquidityFeeRecipient = Core.LIQUIDITY_FEES_RECIPIENT;

    constructor() {}

    /// @notice Enables a module in the gateway Safe.
    /// @param moduleAddress The module to enable.
    function _enableModule(address admin, address gateway, address moduleAddress) internal {
        /// Build signatures
        bytes memory signatures = abi.encodePacked(uint256(uint160(admin)), uint8(0), uint256(1));

        // Execute transaction
        SafeLibrary.simpleExec({
            _safe: payable(gateway),
            _target: address(gateway),
            _data: abi.encodeWithSelector(IModuleManager.enableModule.selector, moduleAddress),
            _signatures: signatures
        });
    }
}
