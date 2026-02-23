// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Core} from "@address-book/src/SDBase.sol";
import {SpectraLocker, SpectraProtocol} from "@address-book/src/SpectraBase.sol";
import {AllowanceManager} from "@common/governance/AllowanceManager.sol";
import {FixedPointMathLib} from "solady/src/utils/FixedPointMathLib.sol";
import {ISpectraVoter} from "src/interfaces/ISpectraVoter.sol";
import {SafeModule} from "src/utils/SafeModule.sol";

interface ISpectraVotingReward {
    function earned(address ve, address token, uint256 tokenId) external view returns (uint256);
    function rewardsListLength() external view returns (uint256);
    function rewards(uint256 i) external view returns (address);
    function getReward(address ve, uint256 tokenId, address[] memory tokens) external;
}

interface ISpectraGovernance {
    function poolsData(uint160 poolId) external view returns (address, uint256, bool);
}

/// @title SpectraVotingClaimer
/// @notice This contract is used to claim all the rewards from the Spectra voting app
/// @author StakeDAO
contract SpectraVotingClaimer is AllowanceManager, SafeModule {
    using FixedPointMathLib for uint256;

    ////////////////////////////////////////////////////////////////
    /// --- CONSTANTS
    ///////////////////////////////////////////////////////////////

    address public immutable SPECTRA_VOTER = SpectraProtocol.VOTER;
    address public immutable SPECTRA_VE_NFT = SpectraProtocol.VESPECTRA;
    address public immutable SPECTRA_GOVERNANCE = SpectraProtocol.GOVERNANCE;
    address public immutable LOCKER = SpectraLocker.LOCKER;

    uint256 public immutable SD_SPECTRA_NFT_ID = 1263;
    uint256 public immutable FEE = 1_500;
    uint256 public immutable DENOMINATOR = 10_000;
    address public immutable SD_TREASURY = Core.TREASURY;

    ////////////////////////////////////////////////////////////////
    /// --- STATE
    ///////////////////////////////////////////////////////////////

    address public recipient;

    ////////////////////////////////////////////////////////////////
    /// --- ERRORS & EVENTS
    ///////////////////////////////////////////////////////////////

    error ZERO_ADDRESS();
    error TRANSFER_FAILED();

    event Claimed(
        address indexed tokenAddress,
        address poolAddress,
        uint160 poolId,
        uint256 chainId,
        uint256 amount,
        uint256 fees,
        uint256 timestamp
    );

    constructor(address _recipient, address _gateway) AllowanceManager(msg.sender) SafeModule(_gateway) {
        if (_recipient == address(0)) revert ZERO_ADDRESS();
        recipient = _recipient;
    }

    ////////////////////////////////////////////////////////////////
    /// --- ADMIN
    ///////////////////////////////////////////////////////////////

    function setRecipient(address _newRecipient) external onlyGovernance {
        if (_newRecipient == address(0)) revert ZERO_ADDRESS();
        recipient = _newRecipient;
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Get total number of pools
    function getPoolCount() external view returns (uint256) {
        return ISpectraVoter(SPECTRA_VOTER).length();
    }

    /// @notice Check if there are any claimable rewards
    function canClaim() external view returns (bool) {
        ISpectraVoter voter = ISpectraVoter(SPECTRA_VOTER);
        uint256 poolLength = voter.length();

        for (uint256 i; i < poolLength; i++) {
            uint160 poolId = voter.poolIds(i);
            if (_hasClaimable(voter.poolToBribe(poolId))) return true;
            if (_hasClaimable(voter.poolToFees(poolId))) return true;
        }
        return false;
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Claim rewards for a range of pool indices
    /// @param startIndex Start index (inclusive)
    /// @param endIndex End index (exclusive)
    /// @dev Use getPoolCount() to know the max index. Recommended batch: 50-65 pools per tx
    function claimRange(uint256 startIndex, uint256 endIndex) external onlyGovernance {
        if (recipient == address(0)) revert ZERO_ADDRESS();

        ISpectraVoter voter = ISpectraVoter(SPECTRA_VOTER);
        uint256 poolLength = voter.length();
        if (endIndex > poolLength) endIndex = poolLength;

        for (uint256 i = startIndex; i < endIndex; i++) {
            uint160 poolId = voter.poolIds(i);
            _claimFromRewardContract(voter.poolToBribe(poolId), poolId);
            _claimFromRewardContract(voter.poolToFees(poolId), poolId);
        }
    }

    ////////////////////////////////////////////////////////////////
    /// --- INTERNAL
    ///////////////////////////////////////////////////////////////

    function _claimFromRewardContract(address votingRewardAddress, uint160 poolId) internal {
        address[] memory tokens = _getClaimableTokens(votingRewardAddress);
        if (tokens.length == 0) return;

        // Snapshot balances before claim
        uint256[] memory balancesBefore = new uint256[](tokens.length);
        for (uint256 i; i < tokens.length; i++) {
            balancesBefore[i] = IERC20(tokens[i]).balanceOf(LOCKER);
        }

        // Claim all tokens in one call
        _executeTransaction(
            votingRewardAddress,
            abi.encodeWithSelector(ISpectraVotingReward.getReward.selector, SPECTRA_VE_NFT, SD_SPECTRA_NFT_ID, tokens)
        );

        // Distribute only the claimed amount (balance delta)
        for (uint256 i; i < tokens.length; i++) {
            uint256 balanceAfter = IERC20(tokens[i]).balanceOf(LOCKER);
            if (balanceAfter > balancesBefore[i]) {
                _distribute(tokens[i], balanceAfter - balancesBefore[i], poolId);
            }
        }
    }

    function _getClaimableTokens(address votingRewardAddress) internal view returns (address[] memory) {
        ISpectraVotingReward reward = ISpectraVotingReward(votingRewardAddress);
        uint256 length = reward.rewardsListLength();

        uint256 count;
        for (uint256 i; i < length; i++) {
            if (_earnedAmount(votingRewardAddress, reward.rewards(i)) > 0) count++;
        }
        if (count == 0) return new address[](0);

        address[] memory tokens = new address[](count);
        uint256 j;
        for (uint256 i; i < length; i++) {
            address token = reward.rewards(i);
            if (_earnedAmount(votingRewardAddress, token) > 0) {
                tokens[j++] = token;
            }
        }
        return tokens;
    }

    function _distribute(address token, uint256 amount, uint160 poolId) internal {
        uint256 fees = amount.mulDiv(FEE, DENOMINATOR);
        uint256 netAmount = amount - fees;

        _safeTransfer(token, recipient, netAmount);
        _safeTransfer(token, SD_TREASURY, fees);

        (address poolAddress, uint256 chainId,) = ISpectraGovernance(SPECTRA_GOVERNANCE).poolsData(poolId);
        emit Claimed(token, poolAddress, poolId, chainId, netAmount, fees, block.timestamp);
    }

    /// @notice Safely transfers tokens from the LOCKER via Safe module execution
    /// @dev Handles non-standard ERC20 tokens that don't return a boolean
    /// @param token The token address to transfer
    /// @param to The recipient address
    /// @param amount The amount to transfer
    function _safeTransfer(address token, address to, uint256 amount) internal {
        bytes memory returnData =
            _executeTransaction(token, abi.encodeWithSelector(IERC20.transfer.selector, to, amount));

        // Check return value: must be empty (non-standard) or decode to true
        if (returnData.length > 0 && !abi.decode(returnData, (bool))) {
            revert TRANSFER_FAILED();
        }
    }

    function _hasClaimable(address votingRewardAddress) internal view returns (bool) {
        ISpectraVotingReward reward = ISpectraVotingReward(votingRewardAddress);
        uint256 length = reward.rewardsListLength();
        for (uint256 i; i < length; i++) {
            if (_earnedAmount(votingRewardAddress, reward.rewards(i)) > 0) return true;
        }
        return false;
    }

    function _earnedAmount(address votingRewardAddress, address token) internal view returns (uint256) {
        return ISpectraVotingReward(votingRewardAddress).earned(SPECTRA_VE_NFT, token, SD_SPECTRA_NFT_ID);
    }

    function _getLocker() internal view override returns (address) {
        return LOCKER;
    }
}
