// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {SafeTransferLib} from "solady/src/utils/SafeTransferLib.sol";
import {ERC20} from "solady/src/tokens/ERC20.sol";

import {AccumulatorBase} from "src/AccumulatorBase.sol";
import {SafeModule} from "src/utils/SafeModule.sol";
import {ILiquidityGauge} from "src/interfaces/ILiquidityGauge.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title AccumulatorSafeMultiToken
/// @notice Base contract for multi-token accumulators with Safe module execution and operator authorization
/// @dev Designed for protocols that:
///      - Use Gnosis Safe as locker
///      - Have multiple reward tokens (passed via constructor)
///      - Don't have veBoost delegation
///      - Need authorized operators for withdrawals and notifications (e.g., AllMight/Weiroll)
/// @author StakeDAO
abstract contract AccumulatorSafeMultiToken is AccumulatorBase, SafeModule {
    ////////////////////////////////////////////////////////////////
    /// --- STATE
    ////////////////////////////////////////////////////////////////

    /// @notice Array of reward tokens that can be claimed and notified
    address[] public rewardTokens;

    /// @notice Mapping to check if a token is registered as a reward token
    mapping(address => bool) public isRewardToken;

    /// @notice Mapping of allowed operators (following AllowanceManager convention)
    mapping(address => bool) public allowed;

    ////////////////////////////////////////////////////////////////
    /// --- EVENTS
    ////////////////////////////////////////////////////////////////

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

    /// @notice Thrown when Safe module execution fails
    error EXEC_FROM_MODULE_FAILED();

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
    /// @param _gauge Address of the gauge contract
    /// @param _rewardToken Primary reward token (goes to gauge)
    /// @param _locker Address of the locker (Safe)
    /// @param _governance Address of the governance
    /// @param _extraRewardTokens Additional reward tokens to register
    constructor(
        address _gauge,
        address _rewardToken,
        address _locker,
        address _governance,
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
    /// --- OPERATOR MANAGEMENT (AllowanceManager pattern)
    ////////////////////////////////////////////////////////////////

    /// @notice Allow an address to call restricted functions
    /// @param _address Address to allow
    function allowAddress(address _address) external virtual onlyGovernance {
        allowed[_address] = true;
        emit AddressAllowed(_address);
    }

    /// @notice Disallow an address from calling restricted functions
    /// @param _address Address to disallow
    function disallowAddress(address _address) external virtual onlyGovernance {
        allowed[_address] = false;
        emit AddressDisallowed(_address);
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

        // Remove from array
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
    /// @param _token Token to add
    function _addRewardToken(address _token) internal {
        if (isRewardToken[_token]) revert TOKEN_ALREADY_REGISTERED();

        isRewardToken[_token] = true;
        rewardTokens.push(_token);

        emit RewardTokenAdded(_token);
    }

    /// @notice Approve gauge to spend token from locker
    /// @dev Must be called after accumulator is enabled as module on locker
    /// @param _token Token to approve
    function approveTokenOnLocker(address _token) external onlyGovernance {
        _executeTransaction(_token, abi.encodeCall(IERC20.approve, (gauge, type(uint256).max)));
    }

    ////////////////////////////////////////////////////////////////
    /// --- WITHDRAW (for operators to swap tokens)
    ////////////////////////////////////////////////////////////////

    /// @notice Withdraw tokens from accumulator (for swapping)
    /// @dev Only allowed addresses or governance can call
    /// @param _token Token to withdraw
    /// @param _amount Amount to withdraw
    /// @param _to Recipient address
    function withdraw(address _token, uint256 _amount, address _to) external onlyGovernanceOrAllowed {
        SafeTransferLib.safeTransfer(_token, _to, _amount);
        emit Withdrawn(_token, _to, _amount);
    }

    ////////////////////////////////////////////////////////////////
    /// --- NOTIFY REWARD (RESTRICTED)
    ////////////////////////////////////////////////////////////////

    /// @notice Notify reward tokens to gauge
    /// @dev Restricted to allowed addresses and governance
    /// @param _token Token to notify
    function notifyReward(address _token) public virtual override onlyGovernanceOrAllowed {
        uint256 amount = ERC20(_token).balanceOf(address(this));
        _notifyReward(_token, amount);
    }

    /// @notice Notify rewards to gauge via locker (Safe module execution)
    /// @dev Overrides base to execute deposit_reward_token from locker, not accumulator
    /// @param _token Token to notify
    /// @param _amount Amount to notify (before fees)
    function _notifyReward(address _token, uint256 _amount) internal virtual override {
        // Charge fees (sends to fee receivers from accumulator)
        _chargeFee(_token, _amount);

        // Get remaining balance after fees
        uint256 amount = ERC20(_token).balanceOf(address(this));
        if (amount == 0) return;

        // Transfer tokens to locker, then locker calls deposit_reward_token
        SafeTransferLib.safeTransfer(_token, locker, amount);
        _executeTransaction(gauge, abi.encodeCall(ILiquidityGauge.deposit_reward_token, (_token, amount)));
    }

    ////////////////////////////////////////////////////////////////
    /// --- FEE CHARGING (MULTI-TOKEN)
    ////////////////////////////////////////////////////////////////

    /// @notice Charge fees on any registered reward token
    /// @dev Override to allow fee charging on all reward tokens, not just primary
    /// @param _token Token to charge fee for
    /// @param _amount Amount to charge fee for
    function _chargeFee(address _token, uint256 _amount) internal virtual override returns (uint256 _charged) {
        if (_amount == 0 || !isRewardToken[_token]) return 0;

        // Send the fees to all the stored fee receivers based on their fee weight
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

        // If claimer fee is set, send the claimer fee to the caller
        uint256 _claimerFee = claimerFee;
        if (_claimerFee > 0) {
            fee = (_amount * _claimerFee) / DENOMINATOR;
            _charged += fee;

            SafeTransferLib.safeTransfer(_token, msg.sender, fee);
            emit FeeTransferred(msg.sender, fee, true);
        }
    }

    ////////////////////////////////////////////////////////////////
    /// --- SAFE MODULE HELPERS
    ////////////////////////////////////////////////////////////////

    /// @notice Transfer token from locker to accumulator via Safe module
    /// @param _token Token to transfer
    /// @param _amount Amount to transfer
    function _transferFromLocker(address _token, uint256 _amount) internal {
        _executeTransaction(_token, abi.encodeCall(IERC20.transfer, (address(this), _amount)));
    }

    /// @notice Returns the locker address for SafeModule
    function _getLocker() internal view override returns (address) {
        return locker;
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ////////////////////////////////////////////////////////////////

    /// @notice Get all registered reward tokens
    /// @return Array of reward token addresses
    function getRewardTokens() external view returns (address[] memory) {
        return rewardTokens;
    }

    /// @notice Get the number of registered reward tokens
    /// @return Number of reward tokens
    function rewardTokensLength() external view returns (uint256) {
        return rewardTokens.length;
    }

    /// @notice Get the version of the contract
    function version() external pure virtual override returns (string memory) {
        return "1.0.0";
    }

    /// @notice Get the name of the contract
    function name() external view virtual override returns (string memory) {
        return "AccumulatorSafeMultiToken";
    }
}
