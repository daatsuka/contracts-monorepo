// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {YieldBasisProtocol} from "@address-book/src/YieldbasisEthereum.sol";

import {IYbFeeDistributor} from "src/interfaces/IYbFeeDistributor.sol";

import {AccumulatorSafeMultiToken} from "src/AccumulatorSafeMultiToken.sol";
import {ILiquidityGauge} from "src/interfaces/ILiquidityGauge.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeTransferLib} from "solady/src/utils/SafeTransferLib.sol";
import {ERC20} from "solady/src/tokens/ERC20.sol";

/// @title YieldBasisAccumulator
/// @notice Claims rewards from YieldBasis FeeDistributor and charges fees
/// @dev Does NOT notify gauge in claimAndNotifyAll - operator (AllMight/Weiroll) handles swap + notify atomically
/// @dev SECURITY: Allowed operators (AllMight) have full withdrawal rights - treat as trusted as governance
/// @dev NOTE: feeReceiver/accountant from base are unused - fees charged via feeSplits in claimAndNotifyAll
/// @author StakeDAO
/// @custom:contact contact@stakedao.org
contract YieldBasisAccumulator is AccumulatorSafeMultiToken {
    ////////////////////////////////////////////////////////////////
    /// --- CONSTANTS
    ////////////////////////////////////////////////////////////////

    /// @notice Fee distributor address
    address public constant FEE_DISTRIBUTOR = YieldBasisProtocol.FEE_DISTRIBUTOR;

    ////////////////////////////////////////////////////////////////
    /// --- EVENTS
    ////////////////////////////////////////////////////////////////

    /// @notice Emitted when rewards are claimed from fee distributor
    event RewardsClaimed(address[] tokens, uint256[] amounts);

    ////////////////////////////////////////////////////////////////
    /// --- CONSTRUCTOR
    ////////////////////////////////////////////////////////////////

    /// @notice Constructor
    /// @param _gauge Address of the sdYB gauge contract
    /// @param _locker Address of the YB locker (Safe)
    /// @param _governance Address of the governance
    /// @param _rewardToken Primary reward token (WBTC)
    /// @param _extraRewardTokens Additional reward tokens (cbBTC, tBTC)
    constructor(
        address _gauge,
        address _locker,
        address _governance,
        address _rewardToken,
        address[] memory _extraRewardTokens
    ) AccumulatorSafeMultiToken(_gauge, _rewardToken, _locker, _governance, _extraRewardTokens) {}

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM LOGIC
    ////////////////////////////////////////////////////////////////

    /// @notice Claims rewards from FeeDistributor and charges fees
    /// @dev Does NOT notify gauge - operator handles swap + notify atomically
    function claimAndNotifyAll() external override {
        uint256 length = rewardTokens.length;

        // 1. Record balances before claim
        uint256[] memory balancesBefore = new uint256[](length);
        for (uint256 i; i < length;) {
            balancesBefore[i] = IERC20(rewardTokens[i]).balanceOf(locker);
            unchecked {
                ++i;
            }
        }

        // 2. Execute claim via Safe module
        _executeTransaction(FEE_DISTRIBUTOR, abi.encodeCall(IYbFeeDistributor.claim, (locker, 50, false))); // We will unlikely have more than 50 epochs missed

        // 3. Calculate claimed amounts, transfer & charge fees
        uint256[] memory claimed = new uint256[](length);
        for (uint256 i; i < length;) {
            uint256 balanceAfter = IERC20(rewardTokens[i]).balanceOf(locker);
            claimed[i] = balanceAfter - balancesBefore[i];

            if (claimed[i] > 0) {
                _transferFromLocker(rewardTokens[i], claimed[i]);
                _chargeFee(rewardTokens[i], claimed[i]);
            }

            unchecked {
                ++i;
            }
        }

        emit RewardsClaimed(rewardTokens, claimed);

        // NOTE: No notifyReward() here
        // Operator atomically: withdraws tokens → swaps → calls notifyReward()
    }

    ////////////////////////////////////////////////////////////////
    /// --- NOTIFY REWARD (NO FEES)
    ////////////////////////////////////////////////////////////////

    /// @notice Notify rewards to gauge - NO fee charging
    /// @dev Overrides base to skip fees (already charged in claimAndNotifyAll)
    /// @dev WARNING: Operator must use a 18-decimal token - using 8-decimal tokens causes precision loss
    /// @param _token Token to notify (should be a 18-decimal token)
    /// @param _amount Amount to notify
    function _notifyReward(address _token, uint256 _amount) internal override {
        if (_amount == 0) return;

        // Transfer tokens to locker, then locker calls deposit_reward_token
        // NO fee charging - fees already taken during claim
        SafeTransferLib.safeTransfer(_token, locker, _amount);
        _executeTransaction(gauge, abi.encodeCall(ILiquidityGauge.deposit_reward_token, (_token, _amount)));
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ////////////////////////////////////////////////////////////////

    /// @notice Returns the contract version
    function version() external pure override returns (string memory) {
        return "1.0.0";
    }

    /// @notice Returns the contract name
    function name() external pure override returns (string memory) {
        return "YieldBasis Accumulator";
    }
}
