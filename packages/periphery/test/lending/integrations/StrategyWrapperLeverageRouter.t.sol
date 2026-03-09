// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {console2} from "forge-std/src/console2.sol";
import {StrategyWrapperLeverageRouter} from "src/lending/StrategyWrapperLeverageRouter.sol";
import {IMorpho, MarketParams, Id, Position} from "@shared/src/interfaces/IMorpho.sol";
import {IStrategyWrapper} from "src/lending/interfaces/IStrategyWrapper.sol";
import {IRewardVault} from "@strategies/src/interfaces/IRewardVault.sol";
import {IMorphoOracle} from "@shared/src/interfaces/IMorphoOracle.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title MockEnsoRouter
/// @notice Simulates Enso swap for testing leverage/deleverage flows
contract MockEnsoRouter is Test {
    using SafeERC20 for IERC20;

    IMorphoOracle public oracle;
    IRewardVault public rewardVault;
    address public loanToken;
    address public lpToken;
    uint256 public slippageBps = 50; // Default 0.5% slippage

    constructor(address _oracle, address _rewardVault, address _loanToken) {
        oracle = IMorphoOracle(_oracle);
        rewardVault = IRewardVault(_rewardVault);
        loanToken = _loanToken;
        lpToken = rewardVault.asset();
        // Pre-approve LP token to RewardVault for deposits
        IERC20(lpToken).approve(_rewardVault, type(uint256).max);
    }

    function setSlippage(uint256 _slippageBps) external {
        slippageBps = _slippageBps;
    }

    /// @notice Swap loan token (USDC) → RewardVault shares
    function swapLoanToCollateral(uint256 amountIn) external returns (uint256 amountOut) {
        IERC20(loanToken).safeTransferFrom(msg.sender, address(this), amountIn);
        uint256 price = oracle.price();
        amountOut = amountIn * 1e36 / price;
        amountOut = amountOut * (10_000 - slippageBps) / 10_000;

        // Mint LP tokens and deposit into RewardVault to get shares
        deal(lpToken, address(this), amountOut);
        rewardVault.deposit(amountOut, msg.sender, address(0));
    }

    /// @notice Swap RewardVault shares → loan token (USDC)
    function swapCollateralToLoan(uint256 amountIn) external returns (uint256 amountOut) {
        IERC20(address(rewardVault)).safeTransferFrom(msg.sender, address(this), amountIn);

        // Withdraw from RewardVault to get LP tokens (burns shares)
        rewardVault.withdraw(amountIn, address(this), address(this));

        uint256 price = oracle.price();
        amountOut = amountIn * price / 1e36;
        amountOut = amountOut * (10_000 - slippageBps) / 10_000;

        // Mint USDC to caller
        deal(loanToken, msg.sender, IERC20(loanToken).balanceOf(msg.sender) + amountOut);
    }

    /// @notice Swap arbitrary token → RewardVault shares (uses a fixed rate for simplicity)
    /// @param tokenIn The input token address
    /// @param amountIn Amount of input token
    /// @param rateE18 Exchange rate: 1 tokenIn = rateE18 / 1e18 RewardVault shares
    function swapTokenToCollateral(address tokenIn, uint256 amountIn, uint256 rateE18) external returns (uint256 amountOut) {
        IERC20(tokenIn).safeTransferFrom(msg.sender, address(this), amountIn);
        amountOut = amountIn * rateE18 / 1e18;
        amountOut = amountOut * (10_000 - slippageBps) / 10_000;

        // Mint LP tokens and deposit into RewardVault to get shares
        deal(lpToken, address(this), amountOut);
        rewardVault.deposit(amountOut, msg.sender, address(0));
    }

    fallback(bytes calldata data) external returns (bytes memory) {
        bytes4 selector = bytes4(data[:4]);
        if (selector == this.swapLoanToCollateral.selector) {
            return abi.encode(this.swapLoanToCollateral(abi.decode(data[4:], (uint256))));
        } else if (selector == this.swapCollateralToLoan.selector) {
            return abi.encode(this.swapCollateralToLoan(abi.decode(data[4:], (uint256))));
        } else if (selector == this.swapTokenToCollateral.selector) {
            (address tokenIn, uint256 amountIn, uint256 rateE18) = abi.decode(data[4:], (address, uint256, uint256));
            return abi.encode(this.swapTokenToCollateral(tokenIn, amountIn, rateE18));
        }
        revert("MockEnsoRouter: unknown selector");
    }
}

/// @title StrategyWrapperLeverageRouterIntegrationTest
contract StrategyWrapperLeverageRouterIntegrationTest is Test {
    using SafeERC20 for IERC20;

    IMorpho constant MORPHO = IMorpho(0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb);
    bytes32 constant MARKET_ID = 0xa67cfcdf2a2637c78fd6e1879e27448be7abe90c6ef1be4a1ca4337db886c8e3;
    address constant COLLATERAL = 0xF7dAf52958690F1dc89CD377d638e9Fc94E76ACF;
    address constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;

    StrategyWrapperLeverageRouter public router;
    MockEnsoRouter public mockEnso;
    IStrategyWrapper public wrapper;
    IRewardVault public rewardVault;
    MarketParams public marketParams;

    address public user;

    uint256 constant FORK_BLOCK = 24_097_556;

    function setUp() public {
        vm.createSelectFork("mainnet", FORK_BLOCK);
        marketParams = MORPHO.idToMarketParams(Id.wrap(MARKET_ID));
        wrapper = IStrategyWrapper(COLLATERAL);
        rewardVault = wrapper.REWARD_VAULT();
        mockEnso = new MockEnsoRouter(marketParams.oracle, address(rewardVault), marketParams.loanToken);
        router = new StrategyWrapperLeverageRouter(address(MORPHO), address(mockEnso));
        user = makeAddr("user");
        _fundMarketWithLiquidity(10_000_000e6);
    }

    /*//////////////////////////////////////////////////////////////
                            LEVERAGE TESTS
    //////////////////////////////////////////////////////////////*/

    function test_leverage_happyPath() public {
        uint256 initialShares = 1000e18;
        _mintRewardVaultShares(user, initialShares);

        vm.startPrank(user);
        wrapper.setOperator(address(router));
        IERC20(address(rewardVault)).approve(address(router), initialShares);
        MORPHO.setAuthorization(address(router), true);

        bytes memory swapData = abi.encodeWithSelector(MockEnsoRouter.swapLoanToCollateral.selector, 5000e6);

        router.leverage(wrapper, marketParams, initialShares, 5000e6, 4900e18, 5000e6, swapData);

        MORPHO.setAuthorization(address(router), false);
        vm.stopPrank();

        Position memory position = MORPHO.position(Id.wrap(MARKET_ID), user);
        assertGt(position.collateral, initialShares, "Collateral should be greater than initial shares");
        assertGt(position.borrowShares, 0, "User should have borrowed");
        assertFalse(MORPHO.isAuthorized(user, address(router)), "Router authorization should be revoked");
    }

    function test_leverage_withoutInitialShares() public {
        // Pure flashloan leverage requires user to fund the gap between flashloan and max borrow
        // Flashloan 10k USDC → swap to ~9,918 shares (0.5% slippage)
        // LLTV is 94.5%, so max borrow = 9,918 * 0.945 ≈ 9,372 USDC
        // Gap = 10,000 - 9,300 = 700 USDC (user must provide this)
        uint256 flashLoanAmount = 10_000e6;
        uint256 borrowAmount = 9_300e6;
        uint256 shortfall = flashLoanAmount - borrowAmount;

        // Fund user with USDC to cover the shortfall
        deal(USDC, user, shortfall);

        vm.startPrank(user);
        wrapper.setOperator(address(router));
        // User sends shortfall to router before the call
        IERC20(USDC).safeTransfer(address(router), shortfall);
        MORPHO.setAuthorization(address(router), true);

        bytes memory swapData = abi.encodeWithSelector(MockEnsoRouter.swapLoanToCollateral.selector, flashLoanAmount);

        router.leverage(wrapper, marketParams, 0, flashLoanAmount, 9800e18, borrowAmount, swapData);

        MORPHO.setAuthorization(address(router), false);
        vm.stopPrank();

        Position memory position = MORPHO.position(Id.wrap(MARKET_ID), user);
        assertGt(position.collateral, 0, "Should have collateral");
        assertGt(position.borrowShares, 0, "Should have debt");
    }

    function test_leverage_revertsOnSlippageExceeded() public {
        vm.startPrank(user);
        wrapper.setOperator(address(router));
        MORPHO.setAuthorization(address(router), true);

        bytes memory swapData = abi.encodeWithSelector(MockEnsoRouter.swapLoanToCollateral.selector, 5000e6);

        vm.expectRevert(StrategyWrapperLeverageRouter.SlippageExceeded.selector);
        router.leverage(wrapper, marketParams, 0, 5000e6, 10_000e18, 5000e6, swapData);
        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                          DELEVERAGE TESTS
    //////////////////////////////////////////////////////////////*/

    function test_deleverage_partial() public {
        _createLeveragedPosition(user, 1000e18, 5000e6);

        Position memory posBefore = MORPHO.position(Id.wrap(MARKET_ID), user);
        uint256 collToWithdraw = posBefore.collateral / 2;
        uint256 userUsdcBefore = IERC20(USDC).balanceOf(user);

        vm.startPrank(user);
        MORPHO.setAuthorization(address(router), true);

        bytes memory swapData = abi.encodeWithSelector(MockEnsoRouter.swapCollateralToLoan.selector, collToWithdraw);

        router.deleverage(wrapper, marketParams, 2500e6, 2500e6, collToWithdraw, 2400e6, swapData);

        MORPHO.setAuthorization(address(router), false);
        vm.stopPrank();

        Position memory posAfter = MORPHO.position(Id.wrap(MARKET_ID), user);
        assertLt(posAfter.collateral, posBefore.collateral, "Collateral should decrease");
        assertLt(posAfter.borrowShares, posBefore.borrowShares, "Debt should decrease");
        assertGt(posAfter.collateral, 0, "Should still have collateral");
        assertGe(IERC20(USDC).balanceOf(user), userUsdcBefore, "User should receive excess USDC");
    }

    function test_deleverage_full() public {
        _createLeveragedPosition(user, 1000e18, 5000e6);

        Position memory posBefore = MORPHO.position(Id.wrap(MARKET_ID), user);
        // Calculate debt with round-up to ensure full repayment
        // Note: this may repay slightly more than needed, but Morpho caps at actual debt
        uint256 debtAssets = _calculateDebtAssetsRoundUp(posBefore.borrowShares);
        uint256 collToWithdraw = posBefore.collateral;
        // Flashloan slightly more than debt to cover rounding
        uint256 flashLoanAmount = debtAssets + 1e6;

        vm.startPrank(user);
        MORPHO.setAuthorization(address(router), true);

        bytes memory swapData = abi.encodeWithSelector(MockEnsoRouter.swapCollateralToLoan.selector, collToWithdraw);

        // Use type(uint256).max for debtToRepay to signal "repay all" which Morpho handles gracefully
        router.deleverage(wrapper, marketParams, flashLoanAmount, type(uint256).max, collToWithdraw, 4800e6, swapData);

        MORPHO.setAuthorization(address(router), false);
        vm.stopPrank();

        Position memory posAfter = MORPHO.position(Id.wrap(MARKET_ID), user);
        assertEq(posAfter.collateral, 0, "Collateral should be zero");
        assertEq(posAfter.borrowShares, 0, "Debt should be zero");
        assertGt(IERC20(USDC).balanceOf(user), 0, "User should receive excess USDC");
    }

    function test_deleverage_revertsOnSlippageExceeded() public {
        _createLeveragedPosition(user, 1000e18, 5000e6);

        Position memory pos = MORPHO.position(Id.wrap(MARKET_ID), user);
        uint256 collToWithdraw = pos.collateral / 2;

        vm.startPrank(user);
        MORPHO.setAuthorization(address(router), true);

        bytes memory swapData = abi.encodeWithSelector(MockEnsoRouter.swapCollateralToLoan.selector, collToWithdraw);

        vm.expectRevert(StrategyWrapperLeverageRouter.SlippageExceeded.selector);
        router.deleverage(wrapper, marketParams, 2500e6, 2500e6, collToWithdraw, 100_000e6, swapData);
        vm.stopPrank();
    }

    function test_deleverage_withZeroDebtRepayment() public {
        _createLeveragedPosition(user, 1000e18, 5000e6);

        Position memory posBefore = MORPHO.position(Id.wrap(MARKET_ID), user);
        uint256 collToWithdraw = posBefore.collateral / 10;

        vm.startPrank(user);
        MORPHO.setAuthorization(address(router), true);

        bytes memory swapData = abi.encodeWithSelector(MockEnsoRouter.swapCollateralToLoan.selector, collToWithdraw);

        router.deleverage(wrapper, marketParams, 100e6, 0, collToWithdraw, 90e6, swapData);

        MORPHO.setAuthorization(address(router), false);
        vm.stopPrank();

        Position memory posAfter = MORPHO.position(Id.wrap(MARKET_ID), user);
        assertEq(posAfter.borrowShares, posBefore.borrowShares, "Debt should be unchanged");
        assertLt(posAfter.collateral, posBefore.collateral, "Collateral should decrease");
    }

    /*//////////////////////////////////////////////////////////////
                      LEVERAGE WITH TOKEN TESTS
    //////////////////////////////////////////////////////////////*/

    function test_leverageWithToken_loanToken() public {
        // User enters with 1000 USDC as equity, 5x leverage
        uint256 inputAmount = 1000e6;
        uint256 flashLoanAmount = 4000e6;
        uint256 totalSwapAmount = inputAmount + flashLoanAmount; // 5000 USDC
        uint256 borrowAmount = flashLoanAmount; // Borrow only enough to repay flashloan

        deal(USDC, user, inputAmount);

        vm.startPrank(user);
        wrapper.setOperator(address(router));
        IERC20(USDC).approve(address(router), inputAmount);
        MORPHO.setAuthorization(address(router), true);

        // inputSwapData is empty since inputToken == loanToken
        // leverageSwapData swaps the combined amount (inputAmount + flashLoanAmount)
        bytes memory leverageSwapData =
            abi.encodeWithSelector(MockEnsoRouter.swapLoanToCollateral.selector, totalSwapAmount);

        router.leverageWithToken(
            wrapper, marketParams, USDC, inputAmount, flashLoanAmount, 4900e18, borrowAmount, "", leverageSwapData
        );

        MORPHO.setAuthorization(address(router), false);
        vm.stopPrank();

        Position memory position = MORPHO.position(Id.wrap(MARKET_ID), user);
        assertGt(position.collateral, 0, "Should have collateral");
        assertGt(position.borrowShares, 0, "Should have debt");
        assertEq(IERC20(USDC).balanceOf(user), 0, "User USDC should be fully spent");
    }

    function test_leverageWithToken_nonLoanToken() public {
        // User enters with WETH as equity
        address WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
        uint256 inputAmount = 1e18; // 1 WETH
        uint256 flashLoanAmount = 5000e6;
        uint256 borrowAmount = flashLoanAmount;

        deal(WETH, user, inputAmount);

        vm.startPrank(user);
        wrapper.setOperator(address(router));
        IERC20(WETH).approve(address(router), inputAmount);
        MORPHO.setAuthorization(address(router), true);

        // Swap 1: WETH → RewardVault shares (1 WETH ≈ 2000 shares at rate 2000e18)
        bytes memory inputSwapData =
            abi.encodeWithSelector(MockEnsoRouter.swapTokenToCollateral.selector, WETH, inputAmount, 2000e18);
        // Swap 2: flashloaned USDC → RewardVault shares
        bytes memory leverageSwapData =
            abi.encodeWithSelector(MockEnsoRouter.swapLoanToCollateral.selector, flashLoanAmount);

        router.leverageWithToken(
            wrapper, marketParams, WETH, inputAmount, flashLoanAmount, 0, borrowAmount, inputSwapData, leverageSwapData
        );

        MORPHO.setAuthorization(address(router), false);
        vm.stopPrank();

        Position memory position = MORPHO.position(Id.wrap(MARKET_ID), user);
        assertGt(position.collateral, 0, "Should have collateral");
        assertGt(position.borrowShares, 0, "Should have debt");
        assertEq(IERC20(WETH).balanceOf(user), 0, "User WETH should be fully spent");
    }

    function test_leverageWithToken_loanToken_noFlashloan() public {
        // User enters with USDC only, no leverage (1x) — flashloan 0 won't work,
        // so use minimal flashloan and borrow to match
        uint256 inputAmount = 1000e6;
        // Minimal leverage: flashloan small amount, borrow same to repay
        uint256 flashLoanAmount = 100e6;
        uint256 totalSwapAmount = inputAmount + flashLoanAmount;
        uint256 borrowAmount = flashLoanAmount;

        deal(USDC, user, inputAmount);

        vm.startPrank(user);
        wrapper.setOperator(address(router));
        IERC20(USDC).approve(address(router), inputAmount);
        MORPHO.setAuthorization(address(router), true);

        bytes memory leverageSwapData =
            abi.encodeWithSelector(MockEnsoRouter.swapLoanToCollateral.selector, totalSwapAmount);

        router.leverageWithToken(
            wrapper, marketParams, USDC, inputAmount, flashLoanAmount, 0, borrowAmount, "", leverageSwapData
        );

        MORPHO.setAuthorization(address(router), false);
        vm.stopPrank();

        Position memory position = MORPHO.position(Id.wrap(MARKET_ID), user);
        assertGt(position.collateral, 0, "Should have collateral");
        assertGt(position.borrowShares, 0, "Should have minimal debt");
    }

    function test_leverageWithToken_revertsOnSlippage() public {
        uint256 inputAmount = 1000e6;
        uint256 flashLoanAmount = 4000e6;
        uint256 totalSwapAmount = inputAmount + flashLoanAmount;

        deal(USDC, user, inputAmount);

        vm.startPrank(user);
        wrapper.setOperator(address(router));
        IERC20(USDC).approve(address(router), inputAmount);
        MORPHO.setAuthorization(address(router), true);

        bytes memory leverageSwapData =
            abi.encodeWithSelector(MockEnsoRouter.swapLoanToCollateral.selector, totalSwapAmount);

        // Require unrealistically high minSharesOut
        vm.expectRevert(StrategyWrapperLeverageRouter.SlippageExceeded.selector);
        router.leverageWithToken(
            wrapper, marketParams, USDC, inputAmount, flashLoanAmount, 100_000e18, flashLoanAmount, "", leverageSwapData
        );

        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                          HELPER FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function _fundMarketWithLiquidity(uint256 amount) internal {
        address supplier = makeAddr("supplier");
        deal(USDC, supplier, amount);
        vm.startPrank(supplier);
        IERC20(USDC).approve(address(MORPHO), amount);
        MORPHO.supply(marketParams, amount, 0, supplier, "");
        vm.stopPrank();
    }

    function _mintRewardVaultShares(address to, uint256 amount) internal {
        address lpToken = rewardVault.asset();
        deal(lpToken, address(this), amount);
        IERC20(lpToken).approve(address(rewardVault), amount);
        rewardVault.deposit(amount, to, address(0));
    }

    function _calculateDebtAssetsRoundUp(uint128 borrowShares) internal view returns (uint256) {
        uint128 totalBorrowAssets = MORPHO.market(Id.wrap(MARKET_ID)).totalBorrowAssets;
        uint128 totalBorrowShares = MORPHO.market(Id.wrap(MARKET_ID)).totalBorrowShares;
        // Round up: (a * b + c - 1) / c
        return (uint256(borrowShares) * totalBorrowAssets + totalBorrowShares - 1) / totalBorrowShares;
    }

    function _createLeveragedPosition(address _user, uint256 initialShares, uint256 borrowAmount) internal {
        _mintRewardVaultShares(_user, initialShares);

        vm.startPrank(_user);
        // Set router as operator on wrapper to allow deposits on behalf of user
        wrapper.setOperator(address(router));
        IERC20(address(rewardVault)).approve(address(router), initialShares);
        MORPHO.setAuthorization(address(router), true);

        bytes memory swapData = abi.encodeWithSelector(MockEnsoRouter.swapLoanToCollateral.selector, borrowAmount);

        router.leverage(wrapper, marketParams, initialShares, borrowAmount, 0, borrowAmount, swapData);

        MORPHO.setAuthorization(address(router), false);
        vm.stopPrank();
    }
}
