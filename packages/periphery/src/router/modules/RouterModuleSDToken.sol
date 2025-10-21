// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IRouterModule} from "src/interfaces/IRouterModule.sol";
import {IFeeDistributor} from "@interfaces/curve/IFeeDistributor.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Permit2} from "@shared/src/permit2/Permit2.sol";

/// @title RouterModuleSDToken
contract RouterModuleSDToken is IRouterModule {
    using SafeERC20 for IERC20;
    using Permit2 for IERC20;

    string public constant name = type(RouterModuleSDToken).name;
    string public constant version = "1.0.0";

    /// @notice Thrown when the caller is not the router owner
    error NotAuthorized();

    /// @notice Modifier to restrict functions to the router owner
    /// @dev Modules are called in the context of a delegatecall
    modifier onlyRouterOwner() {
        require(Ownable(address(this)).owner() == msg.sender, NotAuthorized());
        _;
    }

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
    function deposit(address depositor, uint256 amount, uint256 nonce, uint256 deadline, bytes calldata signature)
        public
    {
        IERC20 token = IERC20(IDepositor(depositor).token());

        token.permitTransferFrom(msg.sender, address(this), amount, nonce, deadline, signature);

        _deposit(token, depositor, amount);
    }

    function _deposit(IERC20 token, address depositor, uint256 amount) internal {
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
    function stake(address gauge, uint256 amount, uint256 nonce, uint256 deadline, bytes calldata signature) external {
        IERC20 sdToken = IERC20(ILiquidityGauge(gauge).staking_token());

        sdToken.permitTransferFrom(msg.sender, address(this), amount, nonce, deadline, signature);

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
    function depositAndStake(address depositor, address gauge, uint256 amount) public {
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

        token.permitTransferFrom(msg.sender, address(this), amount, nonce, deadline, signature);

        _depositAndStake(token, depositor, gauge, amount);
    }

    function _depositAndStake(IERC20 token, address depositor, address gauge, uint256 amount) internal {
        // 1. Mint sdToken using Token
        token.approve(depositor, amount);
        IDepositor(depositor).deposit(amount, address(this));

        // 2. Stake sdToken into the liquidity gauge for the caller
        address sdToken = ILiquidityGauge(gauge).staking_token();
        IERC20(sdToken).approve(gauge, amount);
        ILiquidityGauge(gauge).deposit(amount, msg.sender);
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM GAUGE REWARDS
    ///////////////////////////////////////////////////////////////

    /// @notice Claim rewards from the liquidity gauge
    /// @param gauge Address of the liquidity gauge
    function claim(address gauge) external {
        ILiquidityGauge(gauge).claim_rewards(msg.sender);
    }

    /// @notice Claim rewards from the liquidity gauges
    /// @param gauges Addresses of the liquidity gauges
    function claims(address[] calldata gauges) external {
        for (uint256 i; i < gauges.length; i++) {
            ILiquidityGauge(gauges[i]).claim_rewards(msg.sender);
        }
    }

    /// @notice Claim account's reward tokens to the router for composition
    /// @param gauge Address of the liquidity gauge
    /// @param account Address to claim for
    /// @dev This function is expected to be chain with another module's function in order to
    ///      put the claimed rewards on work
    /// @custom:throws NotAuthorized if the caller is not the admin of the liquidity gauge
    function claimFor(address gauge, address account) external onlyRouterOwner {
        ILiquidityGauge(gauge).claim_rewards_for(account, address(this));
    }

    /// @notice Claim account's reward tokens to the router for composition
    /// @param gauges Addresses of the liquidity gauges
    /// @param account Address to claim for
    /// @dev This function is expected to be chain with another module's function in order to
    ///      put the claimed rewards on work
    /// @custom:throws NotAuthorized if the caller is not the router owner
    function claimsFor(address[] calldata gauges, address account) external onlyRouterOwner {
        for (uint256 i; i < gauges.length; i++) {
            ILiquidityGauge(gauges[i]).claim_rewards_for(account, address(this));
        }
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM veSDT REWARDS
    ///////////////////////////////////////////////////////////////

    /// @notice Claim rewards from the veSDTFeeDistributor
    /// @param veSDTFeeDistributor Address of the veSDTFeeDistributor
    function claimVeSDT(address veSDTFeeDistributor) external {
        IFeeDistributor(veSDTFeeDistributor).claim(msg.sender);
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
    function claim_rewards_for(address user, address recipient) external;
    function admin() external view returns (address);
    function set_claimer(address) external;
}

