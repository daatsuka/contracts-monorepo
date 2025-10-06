// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

// import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {IRouterModule} from "src/interfaces/IRouterModule.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IPermit2, ISignatureTransfer} from "@interfaces/IPermit2.sol";
import {CommonUniversal} from "@address-book/src/CommonUniversal.sol";

/// @title RouterModuleSDToken
contract RouterModuleSDToken is IRouterModule {
    using SafeERC20 for IERC20;

    string public constant name = type(RouterModuleSDToken).name;
    string public constant version = "1.0.0";

    ////////////////////////////////////////////////////////////////
    /// --- DEPOSIT (token -> sdToken)
    ///////////////////////////////////////////////////////////////

    /// @notice Mint sdToken to the caller by depositing the caller's tokens
    /// @param depositor Address of the depositor
    /// @param amount Amount of tokens to deposit
    function deposit(address depositor, uint256 amount) public {
        IERC20 token = IERC20(IDepositor(depositor).token());
        token.safeTransferFrom(msg.sender, address(this), amount);

        _deposit(token, depositor, amount);
    }

    /// @notice Mint sdToken to the caller by depositing the caller's tokens. Use Permit2
    /// @dev Call this function to benefit from Permit2
    /// @param depositor Address of the depositor
    /// @param amount Amount of tokens to deposit
    /// @param nonce The nonce of the permit message
    /// @param deadline The deadline of the permit message
    /// @param signature The signature to verify
    function deposit(
        address depositor,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) public {
        IERC20 token = IERC20(IDepositor(depositor).token());
        IPermit2(CommonUniversal.PERMIT2).permitTransferFrom(
            ISignatureTransfer.PermitTransferFrom({
                permitted: ISignatureTransfer.TokenPermissions({
                    token: address(token),
                    amount: amount
                }),
                nonce: nonce,
                deadline: deadline
            }),
            ISignatureTransfer.SignatureTransferDetails({
                to: address(this),
                requestedAmount: amount
            }),
            msg.sender,
            signature
        );

        _deposit(token, depositor, amount);
    }

    function _deposit(
        IERC20 token,
        address depositor,
        uint256 amount
    ) internal {
        token.approve(depositor, amount);
        IDepositor(depositor).deposit(amount, msg.sender);
    }

    ////////////////////////////////////////////////////////////////
    /// --- STAKE (sdToken ->  sdToken-gauge)
    ///////////////////////////////////////////////////////////////

    /// @notice Stake the caller's sdToken into the liquidity gauge
    /// @param gauge Address of the liquidity gauge
    /// @param amount Amount of sdToken to stake
    function stake(address gauge, uint256 amount) external {
        IERC20 sdToken = IERC20(ILiquidityGauge(gauge).staking_token());
        sdToken.safeTransferFrom(msg.sender, address(this), amount);

        _stake(sdToken, gauge, amount);
    }

    /// @notice Stake the caller's sdToken into the liquidity gauge. Use Permit2
    /// @dev Call this function to benefit from Permit2
    /// @param gauge Address of the liquidity gauge
    /// @param amount Amount of sdToken to stake
    /// @param nonce The nonce of the permit message
    /// @param deadline The deadline of the permit message
    /// @param signature The signature to verify
    function stake(
        address gauge,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) external {
        IERC20 sdToken = IERC20(ILiquidityGauge(gauge).staking_token());
        IPermit2(CommonUniversal.PERMIT2).permitTransferFrom(
            ISignatureTransfer.PermitTransferFrom({
                permitted: ISignatureTransfer.TokenPermissions({
                    token: address(sdToken),
                    amount: amount
                }),
                nonce: nonce,
                deadline: deadline
            }),
            ISignatureTransfer.SignatureTransferDetails({
                to: address(this),
                requestedAmount: amount
            }),
            msg.sender,
            signature
        );

        _stake(sdToken, gauge, amount);
    }

    function _stake(IERC20 sdToken, address gauge, uint256 amount) internal {
        sdToken.approve(gauge, amount);
        ILiquidityGauge(gauge).deposit(amount, msg.sender);
    }

    ////////////////////////////////////////////////////////////////
    /// --- DEPOSIT & STAKE (token -> sdToken-gauge)
    ///////////////////////////////////////////////////////////////

    /// @notice Deposit and stake the caller's tokens into the liquidity gauge
    /// @param depositor Address of the depositor
    /// @param gauge Address of the liquidity gauge
    /// @param amount Amount of tokens to deposit
    function depositAndStake(
        address depositor,
        address gauge,
        uint256 amount
    ) public {
        IERC20 token = IERC20(IDepositor(depositor).token());
        token.safeTransferFrom(msg.sender, address(this), amount);

        _depositAndStake(token, depositor, gauge, amount);
    }

    /// @notice Deposit and stake the caller's tokens into the liquidity gauge. Use Permit2
    /// @dev Call this function to benefit from Permit2
    /// @param depositor Address of the depositor
    /// @param gauge Address of the liquidity gauge
    /// @param amount Amount of tokens to deposit
    /// @param nonce The nonce of the permit message
    /// @param deadline The deadline of the permit message
    /// @param signature The signature to verify
    function depositAndStake(
        address depositor,
        address gauge,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) public {
        IERC20 token = IERC20(IDepositor(depositor).token());
        IPermit2(CommonUniversal.PERMIT2).permitTransferFrom(
            ISignatureTransfer.PermitTransferFrom({
                permitted: ISignatureTransfer.TokenPermissions({
                    token: address(token),
                    amount: amount
                }),
                nonce: nonce,
                deadline: deadline
            }),
            ISignatureTransfer.SignatureTransferDetails({
                to: address(this),
                requestedAmount: amount
            }),
            msg.sender,
            signature
        );

        _depositAndStake(token, depositor, gauge, amount);
    }

    function _depositAndStake(
        IERC20 token,
        address depositor,
        address gauge,
        uint256 amount
    ) internal {
        // 1. Mint sdToken using Token
        token.approve(depositor, amount);
        IDepositor(depositor).deposit(amount, address(this));

        // 2. Stake sdToken into the liquidity gauge for the caller
        address sdToken = ILiquidityGauge(gauge).staking_token();
        IERC20(sdToken).approve(gauge, amount);
        ILiquidityGauge(gauge).deposit(amount, msg.sender);
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM REWARDS
    ///////////////////////////////////////////////////////////////

    /// @notice Claim rewards from the liquidity gauge
    /// @param gauge Address of the liquidity gauge
    function claim(address gauge) public {
        ILiquidityGauge(gauge).claim_rewards(msg.sender);
    }

    ////////////////////////////////////////////////////////////////
    /// --- WITHDRAW (sdToken-gauge -> sdToken)
    ///////////////////////////////////////////////////////////////

    /// @notice Withdraw the caller's sdToken from the liquidity gauge
    /// @param gauge Address of the liquidity gauge
    /// @param amount Amount of sdToken to withdraw
    function withdraw(address gauge, uint256 amount) public {
        IERC20 sdToken = IERC20(ILiquidityGauge(gauge).staking_token());
        sdToken.safeTransferFrom(msg.sender, address(this), amount);

        _withdraw(sdToken, gauge, amount);
    }

    /// @notice Withdraw the caller's sdToken from the liquidity gauge. Use Permit2
    /// @dev Call this function to benefit from Permit2
    /// @param gauge Address of the liquidity gauge
    /// @param amount Amount of sdToken to withdraw
    /// @param nonce The nonce of the permit message
    /// @param deadline The deadline of the permit message
    /// @param signature The signature to verify
    function withdraw(
        address gauge,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) public {
        IERC20 sdToken = IERC20(ILiquidityGauge(gauge).staking_token());
        IPermit2(CommonUniversal.PERMIT2).permitTransferFrom(
            ISignatureTransfer.PermitTransferFrom({
                permitted: ISignatureTransfer.TokenPermissions({
                    token: address(sdToken),
                    amount: amount
                }),
                nonce: nonce,
                deadline: deadline
            }),
            ISignatureTransfer.SignatureTransferDetails({
                to: address(this),
                requestedAmount: amount
            }),
            msg.sender,
            signature
        );

        _withdraw(sdToken, gauge, amount);
    }

    function _withdraw(IERC20 sdToken, address gauge, uint256 amount) internal {
        uint256 balance = sdToken.balanceOf(address(this));
        ILiquidityGauge(gauge).withdraw(amount);
        sdToken.transfer(
            msg.sender,
            sdToken.balanceOf(address(this)) - balance
        );
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM & WITHDRAW (sdToken-gauge -> sdToken)
    ///////////////////////////////////////////////////////////////

    /// @notice Claim rewards and withdraw the caller's sdToken from the liquidity gauge
    /// @param gauge Address of the liquidity gauge
    /// @param amount Amount of sdToken to withdraw
    function claimAndWithdraw(address gauge, uint256 amount) external {
        claim(gauge);
        withdraw(gauge, amount);
    }

    /// @notice Claim rewards and withdraw the caller's sdToken from the liquidity gauge. Use Permit2
    /// @dev Call this function to benefit from Permit2
    /// @param gauge Address of the liquidity gauge
    /// @param amount Amount of sdToken to withdraw
    /// @param nonce The nonce of the permit message
    /// @param deadline The deadline of the permit message
    /// @param signature The signature to verify
    function claimAndWithdraw(
        address gauge,
        uint256 amount,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) external {
        claim(gauge);
        withdraw(gauge, amount, nonce, deadline, signature);
    }
}

interface IDepositor {
    function deposit(uint256 _amount, address _user) external;
    function token() external view returns (address);
}

interface ILiquidityGauge {
    function staking_token() external view returns (address);
    function deposit(uint256 amount, address receiver) external;
    function withdraw(uint256 amount) external;
    function claim_rewards(address user) external;
}
