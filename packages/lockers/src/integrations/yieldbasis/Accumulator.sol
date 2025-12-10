// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {YieldBasisProtocol} from "@address-book/src/YieldbasisEthereum.sol";

import {IYbFeeDistributor} from "src/interfaces/IYbFeeDistributor.sol";
import {ILiquidityGauge} from "src/interfaces/ILiquidityGauge.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {AccumulatorBase} from "src/AccumulatorBase.sol";
import {SafeModule} from "src/utils/SafeModule.sol";
import {SafeTransferLib} from "solady/src/utils/SafeTransferLib.sol";
import {ERC20} from "solady/src/tokens/ERC20.sol";

/// @title YieldBasisAccumulator
/// @notice Claims rewards from YieldBasis FeeDistributor, charges fees, and notifies gauge
/// @dev Inherits AccumulatorBase for fee logic and SafeModule for Safe execution
/// @dev SECURITY: Allowed operators (AllMight) have full withdrawal rights - treat as trusted as governance
/// @dev NOTE: feeReceiver/accountant from base are unused - fees charged via feeSplits
/// @author StakeDAO
/// @custom:contact contact@stakedao.org
contract YieldBasisAccumulator is AccumulatorBase, SafeModule {
    ////////////////////////////////////////////////////////////////
    /// --- CONSTANTS
    ////////////////////////////////////////////////////////////////

    /// @notice Fee distributor address
    address public constant FEE_DISTRIBUTOR = YieldBasisProtocol.FEE_DISTRIBUTOR;

    ////////////////////////////////////////////////////////////////
    /// --- STATE
    ////////////////////////////////////////////////////////////////

    /// @notice Array of reward tokens that can be claimed and have fees charged
    address[] public rewardTokens;

    /// @notice Mapping to check if a token is registered as a reward token
    mapping(address => bool) public isRewardToken;

    /// @notice Mapping of allowed operators (for withdraw/notify)
    mapping(address => bool) public allowed;

    ////////////////////////////////////////////////////////////////
    /// --- EVENTS
    ////////////////////////////////////////////////////////////////

    /// @notice Emitted when rewards are claimed from fee distributor
    event RewardsClaimed(address[] tokens, uint256[] amounts);

    /// @notice Emitted when a reward token is added
    event RewardTokenAdded(address indexed token);

    /// @notice Emitted when a reward token is removed
    event RewardTokenRemoved(address indexed token);

    /// @notice Emitted when an address is allowed
    event AddressAllowed(address indexed allowedAddress);

    /// @notice Emitted when an address is disallowed
    event AddressDisallowed(address indexed disallowedAddress);

    /// @notice Emitted when tokens are withdrawn
    event Withdrawn(address indexed token, address indexed to, uint256 amount);

    ////////////////////////////////////////////////////////////////
    /// --- ERRORS
    ////////////////////////////////////////////////////////////////

    /// @notice Thrown when caller is not authorized
    error NotAuthorized();

    /// @notice Thrown when trying to add an already registered reward token
    error TOKEN_ALREADY_REGISTERED();

    /// @notice Thrown when trying to remove a non-registered reward token
    error TOKEN_NOT_REGISTERED();

    ////////////////////////////////////////////////////////////////
    /// --- MODIFIERS
    ////////////////////////////////////////////////////////////////

    /// @notice Restricts function to allowed addresses or governance
    modifier onlyGovernanceOrAllowed() {
        if (msg.sender != governance && !allowed[msg.sender]) {
            revert NotAuthorized();
        }
        _;
    }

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
    ) AccumulatorBase(_gauge, _rewardToken, _locker, _governance) SafeModule(_locker) {
        // Register primary reward token
        _addRewardToken(_rewardToken);

        // Register extra reward tokens
        uint256 length = _extraRewardTokens.length;
        for (uint256 i; i < length;) {
            _addRewardToken(_extraRewardTokens[i]);
            unchecked {
                ++i;
            }
        }
    }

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
        _executeTransaction(FEE_DISTRIBUTOR, abi.encodeCall(IYbFeeDistributor.claim, (locker, 50, false)));

        // 3. Calculate claimed amounts, transfer & charge fees
        uint256[] memory claimed = new uint256[](length);
        for (uint256 i; i < length;) {
            uint256 balanceAfter = IERC20(rewardTokens[i]).balanceOf(locker);
            claimed[i] = balanceAfter - balancesBefore[i];

            if (claimed[i] > 0) {
                _executeTransaction(rewardTokens[i], abi.encodeCall(IERC20.transfer, (address(this), claimed[i])));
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
    /// --- NOTIFY REWARD
    ////////////////////////////////////////////////////////////////

    /// @notice Notify reward tokens to gauge
    /// @dev Restricted to allowed addresses and governance
    /// @param _token Token to notify
    function notifyReward(address _token) public override onlyGovernanceOrAllowed {
        uint256 amount = ERC20(_token).balanceOf(address(this));
        _notifyReward(_token, amount);
    }

    /// @notice Notify rewards to gauge via locker (Safe module execution)
    /// @dev No fee charging - fees already taken during claim
    /// @dev WARNING: Operator must use a 18-decimal token - 8-decimal tokens cause precision loss
    /// @param _token Token to notify (should be WBTC18)
    /// @param _amount Amount to notify
    function _notifyReward(address _token, uint256 _amount) internal override {
        if (_amount == 0) return;

        // Transfer tokens to locker, then locker calls deposit_reward_token
        SafeTransferLib.safeTransfer(_token, locker, _amount);
        _executeTransaction(gauge, abi.encodeCall(ILiquidityGauge.deposit_reward_token, (_token, _amount)));
    }

    ////////////////////////////////////////////////////////////////
    /// --- FEE CHARGING (MULTI-TOKEN)
    ////////////////////////////////////////////////////////////////

    /// @notice Charge fees on any registered reward token
    /// @param _token Token to charge fee for
    /// @param _amount Amount to charge fee for
    function _chargeFee(address _token, uint256 _amount) internal override returns (uint256 _charged) {
        if (_amount == 0 || !isRewardToken[_token]) return 0;

        Split[] memory _feeSplit = getFeeSplit();

        uint256 _length = _feeSplit.length;
        uint256 fee;
        for (uint256 i; i < _length;) {
            fee = (_amount * _feeSplit[i].fee) / DENOMINATOR;
            SafeTransferLib.safeTransfer(_token, _feeSplit[i].receiver, fee);
            emit FeeTransferred(_feeSplit[i].receiver, fee, false);

            _charged += fee;

            unchecked {
                ++i;
            }
        }

        // Claimer fee
        uint256 _claimerFee = claimerFee;
        if (_claimerFee > 0) {
            fee = (_amount * _claimerFee) / DENOMINATOR;
            _charged += fee;

            SafeTransferLib.safeTransfer(_token, msg.sender, fee);
            emit FeeTransferred(msg.sender, fee, true);
        }
    }

    ////////////////////////////////////////////////////////////////
    /// --- OPERATOR MANAGEMENT
    ////////////////////////////////////////////////////////////////

    /// @notice Allow an address to call restricted functions
    /// @param _address Address to allow
    function allowAddress(address _address) external onlyGovernance {
        allowed[_address] = true;
        emit AddressAllowed(_address);
    }

    /// @notice Disallow an address from calling restricted functions
    /// @param _address Address to disallow
    function disallowAddress(address _address) external onlyGovernance {
        allowed[_address] = false;
        emit AddressDisallowed(_address);
    }

    ////////////////////////////////////////////////////////////////
    /// --- WITHDRAW (for operators to swap tokens)
    ////////////////////////////////////////////////////////////////

    /// @notice Withdraw tokens from accumulator (for swapping)
    /// @param _token Token to withdraw
    /// @param _amount Amount to withdraw
    /// @param _to Recipient address
    function withdraw(address _token, uint256 _amount, address _to) external onlyGovernanceOrAllowed {
        SafeTransferLib.safeTransfer(_token, _to, _amount);
        emit Withdrawn(_token, _to, _amount);
    }

    ////////////////////////////////////////////////////////////////
    /// --- REWARD TOKEN MANAGEMENT
    ////////////////////////////////////////////////////////////////

    /// @notice Add a new reward token
    /// @param _token Token to add
    function addRewardToken(address _token) external onlyGovernance {
        _addRewardToken(_token);
    }

    /// @notice Remove a reward token
    /// @param _token Token to remove
    function removeRewardToken(address _token) external onlyGovernance {
        if (!isRewardToken[_token]) revert TOKEN_NOT_REGISTERED();

        isRewardToken[_token] = false;

        uint256 length = rewardTokens.length;
        for (uint256 i; i < length;) {
            if (rewardTokens[i] == _token) {
                rewardTokens[i] = rewardTokens[length - 1];
                rewardTokens.pop();
                break;
            }
            unchecked {
                ++i;
            }
        }

        emit RewardTokenRemoved(_token);
    }

    /// @notice Internal function to add a reward token
    function _addRewardToken(address _token) internal {
        if (isRewardToken[_token]) revert TOKEN_ALREADY_REGISTERED();

        isRewardToken[_token] = true;
        rewardTokens.push(_token);

        emit RewardTokenAdded(_token);
    }

    ////////////////////////////////////////////////////////////////
    /// --- SAFE MODULE HELPERS
    ////////////////////////////////////////////////////////////////

    /// @notice Approve gauge to spend token from locker
    /// @dev Must be called after accumulator is enabled as module on locker
    /// @param _token Token to approve
    function approveTokenOnLocker(address _token) external onlyGovernance {
        _executeTransaction(_token, abi.encodeCall(IERC20.approve, (gauge, type(uint256).max)));
    }

    /// @notice Returns the locker address for SafeModule
    function _getLocker() internal view override returns (address) {
        return locker;
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ////////////////////////////////////////////////////////////////

    /// @notice Get all registered reward tokens
    function getRewardTokens() external view returns (address[] memory) {
        return rewardTokens;
    }

    /// @notice Get the number of registered reward tokens
    function rewardTokensLength() external view returns (uint256) {
        return rewardTokens.length;
    }

    /// @notice Returns the contract version
    function version() external pure override returns (string memory) {
        return "1.0.0";
    }

    /// @notice Returns the contract name
    function name() external pure override returns (string memory) {
        return "YieldBasisAccumulator";
    }
}
