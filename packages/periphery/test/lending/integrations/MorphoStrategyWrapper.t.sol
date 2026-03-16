// SPDX-License-Identifier: UNLICENSED
pragma solidity >=0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {Lending} from "@address-book/src/SDEthereum.sol";
import {CurveProtocol} from "@address-book/src/CurveEthereum.sol";
import {IMorpho, Market, Position, MarketParamsLib, MarketParams, Id} from "@shared/src/interfaces/IMorpho.sol";
import {MorphoMath} from "@shared/src/morpho/MorphoMath.sol";
import {
    CurveMainnetIntegrationTest,
    RewardVault
} from "@strategies/test/integration/curve/mainnet/CurveMainnetIntegration.t.sol";
import {IProtocolController} from "@strategies/src/interfaces/IProtocolController.sol";
import {IRewardVault} from "@strategies/src/interfaces/IRewardVault.sol";
import {IStrategyWrapper} from "src/lending/interfaces/IStrategyWrapper.sol";
import {IOracle, OracleType} from "src/lending/interfaces/IOracle.sol";
import {MorphoStrategyWrapper} from "src/lending/wrappers/MorphoStrategyWrapper.sol";
import {CurveLendingMarketFactory} from "src/lending/factories/CurveLendingMarketFactory.sol";
import {MorphoMarketFactory} from "src/lending/factories/MorphoMarketFactory.sol";
import {MorphoLiquidationModule} from "src/lending/MorphoLiquidationModule.sol";
import {StrategyWrapper} from "src/lending/wrappers/StrategyWrapper.sol";
import {Test} from "forge-std/src/Test.sol";

contract MorphoStrategyWrapperIntegrationTest is CurveMainnetIntegrationTest {
    using MorphoMath for uint256;

    MorphoStrategyWrapper internal wrapper;
    IMorpho internal constant morpho = IMorpho(Lending.MORPHO_BLUE);
    CurveLendingMarketFactory internal curveLendingMarketFactory;
    MorphoMarketFactory internal morphoMarketFactory;
    FakeAMM internal fakeAMM;
    AccountPosition private fuzzedPosition;
    uint256 private fuzzedReward;
    bytes32 private lendingMarketId;

    constructor() CurveMainnetIntegrationTest() {}

    // @dev Only fuzz a single account position
    function MAX_ACCOUNT_POSITIONS() public virtual override returns (uint256) {
        return 1;
    }

    // @dev Only use one Curve pool for our test
    function poolIds() public pure override returns (uint256[] memory) {
        uint256[] memory _poolIds = new uint256[](1);
        _poolIds[0] = 425; // USDC/USDT (0x4f493b7de8aac7d55f71853688b1f7c8f0243c85)
        return _poolIds;
    }

    function setUp() public override {
        super.setUp();

        // 1. Fuzz new account positions and rewards
        (AccountPosition[] memory _positions, uint256[] memory _rewards) = _generateAccountPositionsAndRewards();
        fuzzedPosition = _positions[0];
        fuzzedReward = _rewards[0];

        // 2. Deploy new reward vaults
        (RewardVault[] memory vaults,) = deployRewardVaults();
        address rewardVault = address(vaults[0]);
        vm.label(rewardVault, "RewardVault");

        // 3. Deploy the lending market factory
        curveLendingMarketFactory = new CurveLendingMarketFactory(address(protocolController));
        vm.label(address(factory), "CurveLendingMarketFactory");

        // 4. Deploy the Morpho Market Factory
        morphoMarketFactory = new MorphoMarketFactory(address(morpho));
        vm.label(address(morphoMarketFactory), "MorphoMarketFactory");

        // 5. Deploy the collateral token and set the owner to the lending market factory (needed to initialize it)
        IStrategyWrapper _wrapper = new MorphoStrategyWrapper(
            IRewardVault(rewardVault), address(morpho), address(curveLendingMarketFactory), "", ""
        );
        // 5. Deploy the lending market
        CurveLendingMarketFactory.MarketParams memory marketParams = CurveLendingMarketFactory.MarketParams({
            irm: Lending.MORPHO_ADAPTIVE_CURVE_IRM,
            lltv: 945 * 1e15,
            initialSupply: 0 // 1 USDC to prevent zero utilization rate decay
        });
        CurveLendingMarketFactory.OracleParams memory oracleParams = CurveLendingMarketFactory.OracleParams({
            quoteAsset: External.USDC,
            quoteAssetFeed: address(0),
            quoteAssetFeedHeartbeat: 0,
            token0ToUsdFeeds: new address[](0),
            token0ToUsdHeartbeats: new uint256[](0)
        });
        (, IOracle _oracle, bytes memory data) = curveLendingMarketFactory.deploy(
            _wrapper, OracleType.STABLESWAP, oracleParams, marketParams, morphoMarketFactory
        );

        wrapper = MorphoStrategyWrapper(address(_wrapper));
        vm.label(address(_wrapper), "MorphoStrategyWrapper");
        vm.label(address(_oracle), "Oracle");
        vm.label(address(morpho), "Morpho");
        lendingMarketId = abi.decode(data, (bytes32));

        // 6. Deploy the fake AMM
        fakeAMM = new FakeAMM(_oracle);
        vm.label(address(fakeAMM), "FakeAMM");
        vm.label(address(morpho), "Morpho");
    }

    // @dev Test the complete protocol lifecycle with one account interacting directly with the protocol and one interacting with the morpho wrapper
    function test_complete_protocol_lifecycle() public override {
        AccountPosition memory position = fuzzedPosition;
        uint256 rewardAmount = fuzzedReward;
        address directUser = position.account;
        vm.label(directUser, "DirectUser");
        address wrapperUser = makeAddr("WrapperUser");
        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        // Add an extra reward token to the reward vault
        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(IProtocolController.isRegistrar.selector, address(this)),
            abi.encode(true)
        );
        rewardVault.addRewardToken(External.WETH, address(this));

        // 1. Both users deposit to the vault (wrapped tokens auto-supplied to Morpho)
        deposit(rewardVault, directUser, position.baseAmount);
        _depositIntoWrapper(rewardVault, wrapperUser, position.baseAmount);

        // Make sure the balances post-deposit are correct
        assertEq(rewardVault.balanceOf(directUser), position.baseAmount, "Direct user: vault balance after deposit");
        assertEq(rewardVault.balanceOf(wrapperUser), 0, "Wrapper user: vault balance after wrapping");
        assertEq(rewardVault.balanceOf(address(wrapper)), position.baseAmount, "Wrapper holds vault shares");
        assertEq(wrapper.balanceOf(wrapperUser), 0, "Wrapper user: wrapper balance after wrapping");
        assertEq(wrapper.balanceOf(address(morpho)), position.baseAmount, "Wrapper user: Morpho balance after wrapping");

        // 2. Deposit some extra reward token into the reward vault
        uint128 extraRewardAmount = 1e20;
        deal(External.WETH, address(this), extraRewardAmount);
        IERC20(External.WETH).approve(address(rewardVault), extraRewardAmount);
        rewardVault.depositRewards(External.WETH, extraRewardAmount);

        // 3. Simulate rewards and harvest
        simulateRewards(rewardVault, rewardAmount);
        deal(address(rewardToken), address(accountant), rewardAmount);
        skip(2 days);
        harvest();

        // 4. Both users claim rewards
        claim(rewardVault, directUser);
        _claimFromWrapper(wrapperUser);
        _claimFromWrapper(address(morpho)); // in case Morpho is malicious and tried to claim rewards

        // Make sure the claimed rewards are the same
        assertNotEq(_balanceOf(rewardToken, directUser), 0, "Direct user: should have claimed rewards");
        assertNotEq(_balanceOf(rewardToken, wrapperUser), 0, "Wrapper user: should have claimed rewards");
        assertEq(_balanceOf(rewardToken, address(morpho)), 0, "Morpho: should have no claimed rewards"); // morpho claimed nothing
        assertApproxEqRel(
            _balanceOf(rewardToken, directUser),
            _balanceOf(rewardToken, wrapperUser),
            1e16, // 1% (rounding)
            "Claimed rewards should match"
        );

        // 5. Both users deposit more
        deposit(rewardVault, directUser, position.additionalAmount);
        _depositIntoWrapper(rewardVault, wrapperUser, position.additionalAmount);

        uint256 expected = position.baseAmount + position.additionalAmount;
        assertEq(rewardVault.balanceOf(directUser), expected, "Direct user: vault balance after additional deposit");
        assertEq(rewardVault.balanceOf(wrapperUser), 0, "Wrapper user: vault balance after wrapping again");
        assertEq(wrapper.balanceOf(wrapperUser), 0, "Wrapper user: wrapper balance after wrapping");
        assertEq(wrapper.balanceOf(address(morpho)), expected, "Wrapper user: Morpho balance after wrapping");

        // 6. Both users withdraw partially
        withdraw(rewardVault, directUser, position.partialWithdrawAmount);
        _withdrawFromWrapper(wrapperUser, position.partialWithdrawAmount);

        expected = expected - position.partialWithdrawAmount;
        assertEq(rewardVault.balanceOf(directUser), expected, "Direct user: vault balance after partial withdraw");
        assertEq(wrapper.balanceOf(wrapperUser), 0, "Wrapper user: wrapper balance after partial withdraw");
        assertEq(wrapper.balanceOf(address(morpho)), expected, "Wrapper user: Morpho balance after partial withdraw");
        assertEq(rewardVault.balanceOf(address(wrapper)), expected, "Wrapper holds vault shares after partial withdraw");

        // 7. Simulate more rewards and harvest
        simulateRewards(rewardVault, rewardAmount / 2);
        deal(address(rewardToken), address(accountant), rewardAmount / 2);
        skip(1 days);
        harvest();

        // 8. Both users claim again
        claim(rewardVault, directUser);
        _claimFromWrapper(wrapperUser);

        assertApproxEqRel(
            _balanceOf(rewardToken, directUser),
            _balanceOf(rewardToken, wrapperUser),
            1e15, // 0.1% (rounding)
            "Claimed rewards after more rewards should match"
        );

        // 9. Both users withdraw all
        _withdrawFromWrapper(wrapperUser, rewardVault.balanceOf(directUser));
        withdraw(rewardVault, directUser, rewardVault.balanceOf(directUser));

        assertEq(rewardVault.balanceOf(directUser), 0, "Direct user: vault balance after final withdraw");
        assertEq(wrapper.balanceOf(wrapperUser), 0, "Wrapper user: wrapper balance after final withdraw");
        assertEq(wrapper.balanceOf(address(morpho)), 0, "Wrapper user: Morpho balance after final withdraw");
        assertEq(rewardVault.balanceOf(address(wrapper)), 0, "Wrapper holds no vault shares after final withdraw");
        assertEq(
            rewardVault.balanceOf(wrapperUser),
            expected + position.partialWithdrawAmount,
            "Wrapper user should have all vault shares after final withdraw"
        );
        assertEq(
            IERC20(rewardVault.asset()).balanceOf(directUser),
            position.baseAmount + position.additionalAmount,
            "Direct user: should get back of all deposited assets after final withdraw"
        );
        assertEq(
            IERC20(rewardVault.asset()).balanceOf(wrapperUser),
            0,
            "Wrapper user: should not get back of any deposited assets after final withdraw as still in the vault"
        );
        assertApproxEqRel(
            _balanceOf(rewardToken, directUser),
            _balanceOf(rewardToken, wrapperUser),
            1e15, // 0.1%
            "Final claimed rewards should match between direct and wrapper user"
        );

        // 10. Wrapped user withdraws from the vault
        withdraw(rewardVault, wrapperUser, rewardVault.balanceOf(wrapperUser));
        assertEq(
            IERC20(rewardVault.asset()).balanceOf(wrapperUser),
            position.baseAmount + position.additionalAmount,
            "Wrapper user: should get back of all deposited assets after final withdraw"
        );
        assertEq(
            IERC20(rewardVault.asset()).balanceOf(wrapperUser),
            IERC20(rewardVault.asset()).balanceOf(directUser),
            "Both users should have the same final balance of asset token"
        );

        // 11. Claim the extra reward tokens with the direct user
        address[] memory tokens = new address[](1);
        tokens[0] = External.WETH;
        vm.prank(directUser);
        rewardVault.claim(tokens, directUser);

        // 12. Make sure both users received the same amount of extra rewards
        uint256 wrapperUserRealExtraRewardBalance = IERC20(External.WETH).balanceOf(wrapperUser);
        uint256 directUserRealExtraRewardBalance = IERC20(External.WETH).balanceOf(directUser);
        assertApproxEqRel(
            wrapperUserRealExtraRewardBalance,
            directUserRealExtraRewardBalance,
            1e16, // 0.1% tolerance
            "Direct user: should have the expected extra reward token balance"
        );

        // 13. Make sure the wrapper user cannot claim extra rewards unlocked after he left the wrapper contract
        skip(10 days);
        _claimExtraRewardsFromWrapper(wrapperUser);
        assertEq(IERC20(External.WETH).balanceOf(wrapperUser), wrapperUserRealExtraRewardBalance);
    }

    /// @notice Test that re-depositing into the wrapper automatically claims pending rewards to prevent loss
    function test_reDepositAutoClaimsRewards() external {
        ///////////////////////////////////////////////////////////////
        // --- SETUP
        ///////////////////////////////////////////////////////////////

        AccountPosition memory position = fuzzedPosition;
        address user = position.account;
        uint256 initialDeposit = position.baseAmount;
        uint256 additionalDeposit = position.additionalAmount;
        vm.label(user, "User");
        uint256 rewardAmount = fuzzedReward;

        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        // Add extra reward token
        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(IProtocolController.isRegistrar.selector, address(this)),
            abi.encode(true)
        );
        rewardVault.addRewardToken(External.WETH, address(this));
        uint256 initialMorphoBalance = wrapper.balanceOf(address(morpho));

        ///////////////////////////////////////////////////////////////
        // --- TEST EXECUTION
        ///////////////////////////////////////////////////////////////

        // 1. User makes initial deposit into wrapper
        _depositIntoWrapper(rewardVault, user, initialDeposit);
        assertEq(wrapper.balanceOf(user), 0, "Initial deposit should succeed");
        assertEq(
            wrapper.balanceOf(address(morpho)), initialDeposit + initialMorphoBalance, "Initial deposit should succeed"
        );

        // 2. Simulate rewards accumulation
        uint128 extraRewardAmount = 1e20;
        deal(External.WETH, address(this), extraRewardAmount);
        IERC20(External.WETH).approve(address(rewardVault), extraRewardAmount);
        rewardVault.depositRewards(External.WETH, extraRewardAmount);

        simulateRewards(rewardVault, rewardAmount);
        deal(address(rewardToken), address(accountant), rewardAmount);
        skip(2 days);
        harvest();

        // 3. Record balances before re-deposit
        uint256 mainTokenBalanceBefore = _balanceOf(rewardToken, user);
        uint256 extraTokenBalanceBefore = IERC20(External.WETH).balanceOf(user);

        // 4. User makes additional deposit (this should auto-claim pending rewards)
        _depositIntoWrapper(rewardVault, user, additionalDeposit);

        // 5. Verify rewards were automatically claimed during re-deposit
        uint256 mainTokenBalanceAfter = _balanceOf(rewardToken, user);
        uint256 extraTokenBalanceAfter = IERC20(External.WETH).balanceOf(user);

        // 6. Verify substantial amounts were claimed (not just dust)
        assertGt(mainTokenBalanceAfter, mainTokenBalanceBefore, "Main rewards should be auto-claimed");
        assertGt(extraTokenBalanceAfter, extraTokenBalanceBefore, "Extra rewards should be auto-claimed");
        assertGt(mainTokenBalanceAfter - mainTokenBalanceBefore, 1e18, "Significant main rewards claimed");
        assertGt(extraTokenBalanceAfter - extraTokenBalanceBefore, 1e16, "Significant extra rewards claimed");
    }

    /// @notice Test that deposit on behalf of another account works as expected
    function test_DepositOnBehalfOf(address caller) external {
        vm.assume(caller != address(0));

        ///////////////////////////////////////////////////////////////
        // --- SETUP
        ///////////////////////////////////////////////////////////////

        AccountPosition memory position = fuzzedPosition;
        address account = position.account;
        vm.label(account, "Receiver");
        vm.assume(caller != account);
        vm.label(caller, "Caller");

        uint256 initialDeposit = position.baseAmount;
        uint256 additionalDeposit = position.additionalAmount;
        uint256 rewardAmount = fuzzedReward;

        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        // Add extra reward token
        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(IProtocolController.isRegistrar.selector, address(this)),
            abi.encode(true)
        );
        rewardVault.addRewardToken(External.WETH, address(this));
        uint256 initialMorphoBalance = wrapper.balanceOf(address(morpho));

        ///////////////////////////////////////////////////////////////
        // --- TEST EXECUTION
        ///////////////////////////////////////////////////////////////

        // 1. Mint the shares token by depositing into the reward vault
        deposit(rewardVault, caller, initialDeposit);

        // 2. Approve the shares token to be spent by the wrapper
        vm.startPrank(caller);
        rewardVault.approve(address(wrapper), initialDeposit);

        // 3. Deposit the shares token into the wrapper
        //    Fails because the caller is not the operator of the account
        vm.expectRevert(StrategyWrapper.Unauthorized.selector);
        wrapper.depositShares(initialDeposit, account);
        vm.stopPrank();

        // 4. Set the operator for the account
        vm.prank(account);
        wrapper.setOperator(caller);

        // 5. Deposit the shares token into the wrapper
        vm.prank(caller);
        wrapper.depositShares(initialDeposit, account);

        assertEq(wrapper.balanceOf(account), 0, "Initial deposit should succeed");
        assertEq(
            wrapper.balanceOf(address(morpho)), initialDeposit + initialMorphoBalance, "Initial deposit should succeed"
        );
        assertEq(
            morpho.position(Id.wrap(wrapper.lendingMarketId()), account).collateral,
            initialDeposit,
            "Account should have the correct collateral balance"
        );
        assertEq(
            morpho.position(Id.wrap(wrapper.lendingMarketId()), caller).collateral,
            0,
            "Caller should have no collateral balance"
        );
        assertEq(
            morpho.position(Id.wrap(wrapper.lendingMarketId()), address(wrapper)).collateral,
            0,
            "Wrapper should have no collateral balance"
        );
    }

    /// @notice Test that re-depositing into the wrapper automatically claims pending rewards to prevent loss
    function test_RouterDepositOnBehalfOf() external {
        ///////////////////////////////////////////////////////////////
        // --- SETUP
        ///////////////////////////////////////////////////////////////

        AccountPosition memory position = fuzzedPosition;
        address account = position.account;
        vm.label(account, "Receiver");

        uint256 initialDeposit = position.baseAmount;
        uint256 additionalDeposit = position.additionalAmount;
        uint256 rewardAmount = fuzzedReward;

        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        // Add extra reward token
        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(IProtocolController.isRegistrar.selector, address(this)),
            abi.encode(true)
        );
        rewardVault.addRewardToken(External.WETH, address(this));
        uint256 initialMorphoBalance = wrapper.balanceOf(address(morpho));

        address router = makeAddr("router");
        vm.label(router, "Router");

        ///////////////////////////////////////////////////////////////
        // --- TEST EXECUTION
        ///////////////////////////////////////////////////////////////

        // 1. Mint the shares token by depositing into the reward vault
        deposit(rewardVault, router, initialDeposit);

        // 2. Approve the shares token to be spent by the wrapper
        vm.prank(router);
        rewardVault.approve(address(wrapper), initialDeposit);

        // 3. Deposit the shares token into the wrapper
        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(
                IProtocolController.allowed.selector,
                address(rewardVault),
                router,
                bytes4(keccak256("claim(address,address[],address)"))
            ),
            abi.encode(true)
        );
        vm.prank(router);
        wrapper.depositShares(initialDeposit, account);

        assertEq(wrapper.balanceOf(account), 0, "Initial deposit should succeed");
        assertEq(
            wrapper.balanceOf(address(morpho)), initialDeposit + initialMorphoBalance, "Initial deposit should succeed"
        );
        assertEq(
            morpho.position(Id.wrap(wrapper.lendingMarketId()), account).collateral,
            initialDeposit,
            "Account should have the correct collateral balance"
        );
        assertEq(
            morpho.position(Id.wrap(wrapper.lendingMarketId()), router).collateral,
            0,
            "Caller should have no collateral balance"
        );
        assertEq(
            morpho.position(Id.wrap(wrapper.lendingMarketId()), address(wrapper)).collateral,
            0,
            "Wrapper should have no collateral balance"
        );
    }

    // // @dev Test the extra rewards distribution is fair between users (second user gets 0)
    function test_extraRewardsFairDistribution() public {
        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));
        address firstUser = makeAddr("firstUser");
        address secondUser = makeAddr("secondUser");
        uint256 initialMorphoBalance = wrapper.balanceOf(address(morpho));

        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(IProtocolController.isRegistrar.selector, address(this)),
            abi.encode(true)
        );
        rewardVault.addRewardToken(External.WETH, address(this));

        // 1. First user deposits to the vault
        _depositIntoWrapper(rewardVault, firstUser, 1e18);

        // 2. Deposit some extra reward token into the reward vault
        uint128 extraRewardAmount = 1e20;
        deal(External.WETH, address(this), extraRewardAmount);
        IERC20(External.WETH).approve(address(rewardVault), extraRewardAmount);
        rewardVault.depositRewards(External.WETH, extraRewardAmount);

        // 3. Second user deposits to the vault after 1 week
        skip(7 days);
        _depositIntoWrapper(rewardVault, secondUser, 100_000e18);

        // 4. Second user withdraws immediately after depositing
        _withdrawFromWrapper(secondUser, 100_000e18);

        // 5. First user claims extra rewards
        _claimExtraRewardsFromWrapper(firstUser);

        // 6. Ensure the second user received nothing. The first user received all the extra rewards
        assertApproxEqRel(
            IERC20(External.WETH).balanceOf(firstUser),
            extraRewardAmount,
            1e15, // 0.1% (rounding)
            "First user: should have the expected extra reward token balance"
        );
        assertApproxEqRel(
            IERC20(External.WETH).balanceOf(secondUser),
            0,
            1e15, // 0.1% (rounding)
            "Second user: should have no extra reward token balance"
        );
    }

    function test_liquidation() external {
        AccountPosition memory position = fuzzedPosition;
        uint256 rewardAmount = fuzzedReward;
        address user = position.account;
        vm.label(user, "User");
        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        // Add an extra reward token to the reward vault
        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(IProtocolController.isRegistrar.selector, address(this)),
            abi.encode(true)
        );
        rewardVault.addRewardToken(External.WETH, address(this));

        // 1. Add liquidity to the market
        MarketParams memory marketParams = morpho.idToMarketParams(Id.wrap(wrapper.lendingMarketId()));

        // 2. User deposits
        _depositIntoWrapper(rewardVault, user, position.baseAmount);

        // 3. Calculate how much the user can borrow
        uint256 borrowAmount;
        Position memory _position = morpho.position(Id.wrap(wrapper.lendingMarketId()), user);
        {
            uint256 collateralPrice = IOracle(marketParams.oracle).price();
            // Morpho expects oracle prices scaled by 1e36 (ORACLE_PRICE_SCALE in core).
            uint256 maxBorrow =
                uint256(_position.collateral).mulDivDown(collateralPrice, 1e36).wMulDown(marketParams.lltv);
            uint256 buffer = maxBorrow / 1e6; // 0.0001% slack
            if (buffer == 0) buffer = 1;
            borrowAmount = maxBorrow - buffer;
        }

        // 4. Supply the loan token to the market
        {
            uint256 supplyAmount = vm.randomUint(borrowAmount, borrowAmount * 10);
            deal(marketParams.loanToken, address(this), supplyAmount);
            IERC20(marketParams.loanToken).approve(address(morpho), supplyAmount);
            morpho.supply({
                marketParams: marketParams, assets: supplyAmount, shares: 0, onBehalf: address(this), data: hex""
            });
        }

        // 5. User borrows the maximum amount possible
        vm.prank(user);
        morpho.borrow(marketParams, borrowAmount, 0, user, user);

        _position = morpho.position(Id.wrap(wrapper.lendingMarketId()), user);
        assertEq(IERC20(marketParams.loanToken).balanceOf(user), borrowAmount);

        // 3. Inject some extra rewards
        uint128 extraRewardAmount = 1e20;
        {
            deal(External.WETH, address(this), extraRewardAmount);
            IERC20(External.WETH).approve(address(rewardVault), extraRewardAmount);
            rewardVault.depositRewards(External.WETH, extraRewardAmount);
            simulateRewards(rewardVault, rewardAmount);
            deal(address(rewardToken), address(accountant), rewardAmount);
        }

        //  4. Wait a week and harvest
        skip(7 days);
        harvest(); // ??

        address liquidator = makeAddr("liquidator");
        address liquidatorModule = address(new MorphoLiquidationModule(liquidator));
        {
            // Check balance states
            assertEq(IERC20(marketParams.collateralToken).balanceOf(address(morpho)), position.baseAmount);
            assertEq(IERC20(marketParams.collateralToken).balanceOf(address(user)), 0);
            assertEq(IERC20(marketParams.collateralToken).balanceOf(address(liquidatorModule)), 0);
            assertEq(IERC20(marketParams.collateralToken).totalSupply(), position.baseAmount);
            assertEq(IERC20(marketParams.loanToken).balanceOf(user), borrowAmount);
            assertEq(IERC20(marketParams.loanToken).balanceOf(liquidatorModule), 0);
            assertEq(IERC20(wrapper.REWARD_VAULT()).totalSupply(), IERC20(marketParams.collateralToken).totalSupply());

            address[] memory rewardTokens = rewardVault.getRewardTokens();
            for (uint256 i; i < rewardTokens.length; i++) {
                assertEq(IERC20(rewardTokens[i]).balanceOf(user), 0);
                assertEq(IERC20(rewardTokens[i]).balanceOf(liquidatorModule), 0);
            }

            assertEq(IERC20(CurveProtocol.CRV).balanceOf(user), 0);
            assertEq(IERC20(CurveProtocol.CRV).balanceOf(liquidatorModule), 0);
        }

        uint256 userMainRewards = wrapper.getPendingRewards(user);
        uint256 userExtraReward = wrapper.getPendingExtraRewards(user, External.WETH);
        {
            assertGt(userMainRewards, 0, "User: should have some main rewards");
            assertGt(userExtraReward, 0, "User: should have some extra rewards");
        }

        // 5. Liquidate the user using the module
        _simulatePriceDecrease(marketParams.oracle, 200, 8000); // 2% to 80% price decrease
        bytes memory swapData;
        {
            bytes[] memory actions = new bytes[](2);
            actions[0] = abi.encode(
                address(rewardVault),
                abi.encodeWithSelector(IERC20.approve.selector, address(fakeAMM), uint256(_position.collateral))
            );
            actions[1] = abi.encode(
                address(fakeAMM),
                abi.encodeWithSelector(
                    FakeAMM.swap.selector, address(rewardVault), marketParams.loanToken, uint256(_position.collateral)
                )
            );
            swapData = abi.encode(actions);
        }

        vm.prank(liquidator);
        MorphoLiquidationModule(liquidatorModule)
            .liquidate(marketParams, user, uint256(_position.collateral), uint256(0), swapData);

        // 7. Check final state
        assertEq(
            IERC20(CurveProtocol.CRV).balanceOf(fuzzedPosition.account),
            userMainRewards,
            "User: should have the correct main rewards balance"
        );
        assertEq(
            IERC20(CurveProtocol.CRV).balanceOf(liquidatorModule),
            0,
            "Liquidator module: should have no main rewards balance"
        );
        assertEq(
            IERC20(External.WETH).balanceOf(fuzzedPosition.account),
            userExtraReward,
            "User: should have the correct extra rewards balance"
        );
        assertEq(
            IERC20(External.WETH).balanceOf(liquidatorModule),
            0,
            "Liquidator module: should have no extra rewards balance"
        );
        assertEq(
            IERC20(marketParams.collateralToken).balanceOf(address(morpho)),
            0,
            "Morpho: should have no collateral balance"
        );
        assertEq(
            IERC20(marketParams.collateralToken).balanceOf(address(fuzzedPosition.account)),
            0,
            "User: should have no collateral balance"
        );
        assertEq(
            IERC20(marketParams.collateralToken).balanceOf(address(liquidatorModule)),
            0,
            "Liquidator module: should have no collateral balance"
        );
        assertEq(IERC20(marketParams.collateralToken).totalSupply(), 0, "Collateral token: should have no total supply");
        assertEq(
            IERC20(marketParams.loanToken).balanceOf(fuzzedPosition.account),
            borrowAmount,
            "User: should have the correct loan token balance"
        );
        assertEq(
            IERC20(marketParams.collateralToken).balanceOf(liquidatorModule),
            0,
            "Liquidator module: should have no collateral balance"
        );
        assertEq(
            IERC20(address(rewardVault)).balanceOf(liquidatorModule),
            0,
            "Liquidator module: should have no reward vault balance"
        );
    }

    function test_withdrawCollateral() external {
        AccountPosition memory position = fuzzedPosition;
        uint256 rewardAmount = fuzzedReward;

        address user = position.account;
        vm.label(user, "user");

        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        // 1. User deposits
        deposit(rewardVault, user, position.baseAmount);
        assertEq(rewardVault.balanceOf(user), position.baseAmount, "User: should have the correct reward vault balance");
        vm.startPrank(user);
        rewardVault.approve(address(wrapper), position.baseAmount);
        wrapper.depositShares(position.baseAmount, user);
        assertEq(rewardVault.balanceOf(user), 0, "User: should have no reward vault balance");
        assertEq(
            rewardVault.balanceOf(address(wrapper)),
            position.baseAmount,
            "Wrapper: should have the correct reward vault balance"
        );
        assertEq(
            wrapper.balanceOf(address(morpho)), position.baseAmount, "Morpho: should have the correct wrapper balance"
        );
        vm.stopPrank();

        // 2. User withdraws collateral
        vm.startPrank(user);
        morpho.setAuthorization(address(wrapper), true);
        wrapper.withdrawCollateral(position.baseAmount);
        vm.stopPrank();

        assertEq(rewardVault.balanceOf(user), position.baseAmount, "User: should have no reward vault balance");
        assertEq(rewardVault.balanceOf(address(wrapper)), 0, "Wrapper: should have the correct reward vault balance");
        assertEq(wrapper.balanceOf(address(morpho)), 0, "Morpho: should have the correct wrapper balance");
    }

    function test_withdrawToReceiver(address receiver) external {
        vm.assume(receiver != address(0) && receiver != address(morpho));
        AccountPosition memory position = fuzzedPosition;
        uint256 rewardAmount = fuzzedReward;

        address user = position.account;
        vm.label(user, "user");

        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        uint256 initialMorphoBalance = wrapper.balanceOf(address(morpho));

        // 1. User deposits
        _depositIntoWrapper(rewardVault, user, position.baseAmount);

        // 2. We deploy another lending market that uses the same collateral token
        MarketParams memory marketParams = morpho.idToMarketParams(Id.wrap(wrapper.lendingMarketId()));
        uint256 oldlltv = marketParams.lltv; // store the old LLTV to quickly get back to the legit market
        uint256 maliciouslltv = 965 * 1e15;
        marketParams.lltv = maliciouslltv; // we change the LLTV to have a different hash
        morpho.createMarket(marketParams);
        Id maliciousLendingMarketId = MarketParamsLib.id(marketParams);

        // 3. Receiver withdraws from Morpho
        marketParams.lltv = oldlltv; // get back to the legit market
        vm.prank(user);
        morpho.withdrawCollateral(marketParams, position.baseAmount, user, receiver);

        // 4. Receiver tries to deposit to the malicious market -- prohibited
        marketParams.lltv = maliciouslltv;
        vm.prank(receiver);
        vm.expectRevert();
        morpho.supplyCollateral(marketParams, position.baseAmount, receiver, "");

        // 5. Receiver tries to deposit back to the legit market -- impossible
        marketParams.lltv = oldlltv;
        vm.prank(receiver);
        vm.expectRevert();
        morpho.supplyCollateral(marketParams, position.baseAmount, receiver, "");

        // 6. Receiver tries to transfer the collateral -- prohibited
        vm.prank(receiver);
        vm.expectRevert();
        IERC20(marketParams.collateralToken).transfer(makeAddr("toto"), position.baseAmount);

        // 7. Receiver tries to withdraw from the wrapper contract -- impossible
        vm.prank(receiver);
        vm.expectRevert();
        wrapper.withdraw(position.baseAmount);

        // 8. Receiver exit the contract by "liquidating" the original holder
        vm.prank(receiver);
        wrapper.claimLiquidation(receiver, user, position.baseAmount);
        assertEq(wrapper.balanceOf(user), 0, "User: should have no wrapper balance");
        assertEq(wrapper.balanceOf(receiver), 0, "Receiver: should have no wrapper balance");
        assertEq(wrapper.balanceOf(address(morpho)) - initialMorphoBalance, 0, "Morpho: should have no extra balance");
        assertEq(wrapper.REWARD_VAULT().balanceOf(user), 0, "User: should have no reward vault balance");
        assertEq(
            wrapper.REWARD_VAULT().balanceOf(receiver),
            position.baseAmount,
            "Receiver: should have the correct reward vault balance"
        );
    }

    function test_depositRestrictions(address _to) external {
        vm.assume(_to != address(0) && _to != address(morpho));

        AccountPosition memory position = fuzzedPosition;
        uint256 rewardAmount = fuzzedReward;

        address user = position.account;
        vm.label(user, "user");

        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));
        uint256 initialMorphoBalance = wrapper.balanceOf(address(morpho));

        // 1. User deposits
        _depositIntoWrapper(rewardVault, user, position.baseAmount);

        // 2. We deploy another lending market that uses the same collateral token
        MarketParams memory marketParams = morpho.idToMarketParams(Id.wrap(wrapper.lendingMarketId()));
        uint256 oldlltv = marketParams.lltv; // store the old LLTV to quickly get back to the legit market
        uint256 maliciouslltv = 965 * 1e15;
        marketParams.lltv = maliciouslltv; // we change the LLTV to have a different hash
        morpho.createMarket(marketParams);
        Id maliciousLendingMarketId = MarketParamsLib.id(marketParams);

        // 3. User withdraws from Morpho -- He now has the custody of the collateral tokens directly
        marketParams.lltv = oldlltv; // get back to the legit market
        vm.prank(user);
        morpho.withdrawCollateral(marketParams, position.baseAmount, user, user);

        // 4. User tries to deposit to the malicious market -- prohibited
        marketParams.lltv = maliciouslltv;
        vm.prank(user);
        vm.expectRevert();
        morpho.supplyCollateral(marketParams, position.baseAmount, user, "");

        // 5. User tries to deposit back to the legit market by using Morpo directly
        //    (not using the wrapper contract) -- impossible
        marketParams.lltv = oldlltv;
        vm.prank(user);
        vm.expectRevert();
        morpho.supplyCollateral(marketParams, position.baseAmount, user, "");

        // 6. User tries to transfer the collateral -- prohibited
        vm.prank(user);
        vm.expectRevert();
        IERC20(marketParams.collateralToken).transfer(_to, position.baseAmount);

        // 7. User can withdraw from the collateral tokens using the wrapper contract
        vm.prank(user);
        wrapper.withdraw(position.baseAmount);
        assertEq(wrapper.balanceOf(user), 0, "User: should have no wrapper balance");
        assertEq(
            wrapper.REWARD_VAULT().balanceOf(user),
            position.baseAmount,
            "User: should have the correct reward vault balance"
        );
        assertEq(wrapper.balanceOf(address(morpho)) - initialMorphoBalance, 0, "Morpho: should have no extra balance");
    }

    ///////////////////////////////////////////////////////////////
    // --- TRANSFER FAILURE MODE TESTS
    ///////////////////////////////////////////////////////////////

    /// @notice Liquidation must succeed even when an extra reward token reverts on transfer (e.g. blacklisted victim)
    function test_liquidation_succeedsWhenExtraRewardReverts() external {
        AccountPosition memory position = fuzzedPosition;
        uint256 rewardAmount = fuzzedReward;
        address user = position.account;
        vm.label(user, "User");
        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        // Add an extra reward token that will revert on transfer
        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(IProtocolController.isRegistrar.selector, address(this)),
            abi.encode(true)
        );
        rewardVault.addRewardToken(External.WETH, address(this));

        // 1. User deposits and borrows
        MarketParams memory marketParams = morpho.idToMarketParams(Id.wrap(wrapper.lendingMarketId()));
        _depositIntoWrapper(rewardVault, user, position.baseAmount);

        uint256 borrowAmount;
        Position memory _position = morpho.position(Id.wrap(wrapper.lendingMarketId()), user);
        {
            uint256 collateralPrice = IOracle(marketParams.oracle).price();
            uint256 maxBorrow =
                uint256(_position.collateral).mulDivDown(collateralPrice, 1e36).wMulDown(marketParams.lltv);
            uint256 buffer = maxBorrow / 1e6;
            if (buffer == 0) buffer = 1;
            borrowAmount = maxBorrow - buffer;
        }
        {
            uint256 supplyAmount = vm.randomUint(borrowAmount, borrowAmount * 10);
            deal(marketParams.loanToken, address(this), supplyAmount);
            IERC20(marketParams.loanToken).approve(address(morpho), supplyAmount);
            morpho.supply({
                marketParams: marketParams, assets: supplyAmount, shares: 0, onBehalf: address(this), data: hex""
            });
        }
        vm.prank(user);
        morpho.borrow(marketParams, borrowAmount, 0, user, user);
        _position = morpho.position(Id.wrap(wrapper.lendingMarketId()), user);

        // 2. Inject extra rewards and wait
        uint128 extraRewardAmount = 1e20;
        deal(External.WETH, address(this), extraRewardAmount);
        IERC20(External.WETH).approve(address(rewardVault), extraRewardAmount);
        rewardVault.depositRewards(External.WETH, extraRewardAmount);
        simulateRewards(rewardVault, rewardAmount);
        deal(address(rewardToken), address(accountant), rewardAmount);
        skip(7 days);
        harvest();

        // Verify user has pending extra rewards
        assertGt(wrapper.getPendingExtraRewards(user, External.WETH), 0, "Should have pending extra rewards");

        // 3. Mock WETH to revert on any transfer to the user (simulates blacklisted recipient)
        vm.mockCallRevert(
            External.WETH, abi.encodeWithSelector(IERC20.transfer.selector, user), "BLACKLISTED"
        );

        // 4. Liquidate: must succeed despite the reverting extra reward token
        address liquidator = makeAddr("liquidator");
        address liquidatorModule = address(new MorphoLiquidationModule(liquidator));
        _simulatePriceDecrease(marketParams.oracle, 200, 8000);

        bytes memory swapData;
        {
            bytes[] memory actions = new bytes[](2);
            actions[0] = abi.encode(
                address(rewardVault),
                abi.encodeWithSelector(IERC20.approve.selector, address(fakeAMM), uint256(_position.collateral))
            );
            actions[1] = abi.encode(
                address(fakeAMM),
                abi.encodeWithSelector(
                    FakeAMM.swap.selector, address(rewardVault), marketParams.loanToken, uint256(_position.collateral)
                )
            );
            swapData = abi.encode(actions);
        }

        vm.prank(liquidator);
        MorphoLiquidationModule(liquidatorModule)
            .liquidate(marketParams, user, uint256(_position.collateral), uint256(0), swapData);

        // 5. Verify liquidation completed: collateral fully seized, module holds nothing
        assertEq(IERC20(marketParams.collateralToken).totalSupply(), 0, "All collateral should be seized");
        assertEq(
            IERC20(address(rewardVault)).balanceOf(liquidatorModule), 0, "Module should hold no vault shares"
        );

        // 6. Main CRV rewards should still have been sent to the user (CRV does not revert)
        assertGt(IERC20(CurveProtocol.CRV).balanceOf(user), 0, "Main rewards should still be claimed");

        // 7. Extra reward (WETH) was skipped due to the mock revert, user received nothing
        assertEq(IERC20(External.WETH).balanceOf(user), 0, "Extra rewards should be skipped on revert");
    }

    /// @notice Liquidation must succeed even when an extra reward token returns false on transfer
    function test_liquidation_succeedsWhenExtraRewardReturnsFalse() external {
        AccountPosition memory position = fuzzedPosition;
        uint256 rewardAmount = fuzzedReward;
        address user = position.account;
        vm.label(user, "User");
        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(IProtocolController.isRegistrar.selector, address(this)),
            abi.encode(true)
        );
        rewardVault.addRewardToken(External.WETH, address(this));

        MarketParams memory marketParams = morpho.idToMarketParams(Id.wrap(wrapper.lendingMarketId()));
        _depositIntoWrapper(rewardVault, user, position.baseAmount);

        uint256 borrowAmount;
        Position memory _position = morpho.position(Id.wrap(wrapper.lendingMarketId()), user);
        {
            uint256 collateralPrice = IOracle(marketParams.oracle).price();
            uint256 maxBorrow =
                uint256(_position.collateral).mulDivDown(collateralPrice, 1e36).wMulDown(marketParams.lltv);
            uint256 buffer = maxBorrow / 1e6;
            if (buffer == 0) buffer = 1;
            borrowAmount = maxBorrow - buffer;
        }
        {
            uint256 supplyAmount = vm.randomUint(borrowAmount, borrowAmount * 10);
            deal(marketParams.loanToken, address(this), supplyAmount);
            IERC20(marketParams.loanToken).approve(address(morpho), supplyAmount);
            morpho.supply({
                marketParams: marketParams, assets: supplyAmount, shares: 0, onBehalf: address(this), data: hex""
            });
        }
        vm.prank(user);
        morpho.borrow(marketParams, borrowAmount, 0, user, user);
        _position = morpho.position(Id.wrap(wrapper.lendingMarketId()), user);

        uint128 extraRewardAmount = 1e20;
        deal(External.WETH, address(this), extraRewardAmount);
        IERC20(External.WETH).approve(address(rewardVault), extraRewardAmount);
        rewardVault.depositRewards(External.WETH, extraRewardAmount);
        simulateRewards(rewardVault, rewardAmount);
        deal(address(rewardToken), address(accountant), rewardAmount);
        skip(7 days);
        harvest();

        assertGt(wrapper.getPendingExtraRewards(user, External.WETH), 0, "Should have pending extra rewards");

        // Mock WETH transfer to return false (simulates a token that signals failure without reverting)
        vm.mockCall(
            External.WETH, abi.encodeWithSelector(IERC20.transfer.selector, user), abi.encode(false)
        );

        // Liquidate: must succeed despite the false-returning extra reward token
        address liquidator = makeAddr("liquidator");
        address liquidatorModule = address(new MorphoLiquidationModule(liquidator));
        _simulatePriceDecrease(marketParams.oracle, 200, 8000);

        bytes memory swapData;
        {
            bytes[] memory actions = new bytes[](2);
            actions[0] = abi.encode(
                address(rewardVault),
                abi.encodeWithSelector(IERC20.approve.selector, address(fakeAMM), uint256(_position.collateral))
            );
            actions[1] = abi.encode(
                address(fakeAMM),
                abi.encodeWithSelector(
                    FakeAMM.swap.selector, address(rewardVault), marketParams.loanToken, uint256(_position.collateral)
                )
            );
            swapData = abi.encode(actions);
        }

        vm.prank(liquidator);
        MorphoLiquidationModule(liquidatorModule)
            .liquidate(marketParams, user, uint256(_position.collateral), uint256(0), swapData);

        assertEq(IERC20(marketParams.collateralToken).totalSupply(), 0, "All collateral should be seized");
    }

    /// @notice User-initiated extra reward claim must revert when a token reverts on transfer
    function test_claimExtraRewards_revertsWhenTokenReverts() external {
        AccountPosition memory position = fuzzedPosition;
        uint256 rewardAmount = fuzzedReward;
        address user = position.account;
        vm.label(user, "User");
        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(IProtocolController.isRegistrar.selector, address(this)),
            abi.encode(true)
        );
        rewardVault.addRewardToken(External.WETH, address(this));

        _depositIntoWrapper(rewardVault, user, position.baseAmount);

        uint128 extraRewardAmount = 1e20;
        deal(External.WETH, address(this), extraRewardAmount);
        IERC20(External.WETH).approve(address(rewardVault), extraRewardAmount);
        rewardVault.depositRewards(External.WETH, extraRewardAmount);
        simulateRewards(rewardVault, rewardAmount);
        deal(address(rewardToken), address(accountant), rewardAmount);
        skip(7 days);
        harvest();

        assertGt(wrapper.getPendingExtraRewards(user, External.WETH), 0, "Should have pending extra rewards");

        // Mock WETH to revert on transfer to the user
        vm.mockCallRevert(
            External.WETH, abi.encodeWithSelector(IERC20.transfer.selector, user), "BLACKLISTED"
        );

        // User-initiated claim must revert (Revert mode protects user from silent reward loss)
        address[] memory tokens = new address[](1);
        tokens[0] = External.WETH;
        vm.prank(user);
        vm.expectRevert(StrategyWrapper.TransferFailed.selector);
        wrapper.claimExtraRewards(user, tokens);
    }

    /// @notice User-initiated extra reward claim must revert when a token returns false
    function test_claimExtraRewards_revertsWhenTokenReturnsFalse() external {
        AccountPosition memory position = fuzzedPosition;
        uint256 rewardAmount = fuzzedReward;
        address user = position.account;
        vm.label(user, "User");
        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        vm.mockCall(
            address(protocolController),
            abi.encodeWithSelector(IProtocolController.isRegistrar.selector, address(this)),
            abi.encode(true)
        );
        rewardVault.addRewardToken(External.WETH, address(this));

        _depositIntoWrapper(rewardVault, user, position.baseAmount);

        uint128 extraRewardAmount = 1e20;
        deal(External.WETH, address(this), extraRewardAmount);
        IERC20(External.WETH).approve(address(rewardVault), extraRewardAmount);
        rewardVault.depositRewards(External.WETH, extraRewardAmount);
        simulateRewards(rewardVault, rewardAmount);
        deal(address(rewardToken), address(accountant), rewardAmount);
        skip(7 days);
        harvest();

        assertGt(wrapper.getPendingExtraRewards(user, External.WETH), 0, "Should have pending extra rewards");

        // Mock WETH transfer to return false
        vm.mockCall(
            External.WETH, abi.encodeWithSelector(IERC20.transfer.selector, user), abi.encode(false)
        );

        // User-initiated claim must revert (Revert mode catches false return value)
        address[] memory tokens = new address[](1);
        tokens[0] = External.WETH;
        vm.prank(user);
        vm.expectRevert(StrategyWrapper.TransferFailed.selector);
        wrapper.claimExtraRewards(user, tokens);
    }

    /// @notice Claiming extra rewards with an empty token array must not revert and must return an empty array
    function test_claimExtraRewards_noRevertWhenEmptyTokenArray() external {
        AccountPosition memory position = fuzzedPosition;
        address user = position.account;
        vm.label(user, "User");
        RewardVault rewardVault = RewardVault(address(wrapper.REWARD_VAULT()));

        _depositIntoWrapper(rewardVault, user, position.baseAmount);

        // Claim with an empty token array: must not revert, must return empty array
        vm.prank(user);
        uint256[] memory amounts = wrapper.claimExtraRewards(user, new address[](0));
        assertEq(amounts.length, 0, "Should return empty array when no tokens requested");
    }

    ///////////////////////////////////////////////////////////////
    // --- INTERNAL UTILS FUNCTIONS
    ///////////////////////////////////////////////////////////////

    function _depositIntoWrapper(RewardVault rewardVault, address account, uint256 amount) internal {
        // 1. Mint the shares token by depositing into the reward vault
        deposit(rewardVault, account, amount);

        // 2. Approve the shares token to be spent by the wrapper
        vm.startPrank(account);
        rewardVault.approve(address(wrapper), amount);

        // 3. Deposit the shares token into the wrapper
        wrapper.depositShares(rewardVault.balanceOf(account), account);
        vm.stopPrank();
    }

    function _withdrawFromWrapper(address account, uint256 amount) internal {
        vm.startPrank(account);
        MarketParams memory marketParams = morpho.idToMarketParams(Id.wrap(lendingMarketId));
        morpho.withdrawCollateral(marketParams, amount, account, account);
        wrapper.withdraw(amount);
        vm.stopPrank();
    }

    function _claimFromWrapper(address user) internal {
        vm.prank(user);
        wrapper.claim(user);
    }

    function _claimExtraRewardsFromWrapper(address user) internal {
        address[] memory tokens = new address[](1);
        tokens[0] = External.WETH;
        vm.prank(user);
        wrapper.claimExtraRewards(user, tokens);
    }

    function _simulatePriceDecrease(address oracle, uint256 minBps, uint256 maxBps) internal {
        uint256 currentPrice = IOracle(oracle).price();
        uint256 randomPriceDecreaseBps = vm.randomUint(minBps, maxBps);
        uint256 newPrice = currentPrice.mulDivDown(10_000 - randomPriceDecreaseBps, 10_000);
        vm.mockCall(oracle, abi.encodeWithSelector(IOracle.price.selector), abi.encode(newPrice));

        emit log_named_uint("BPSPriceDecrease", randomPriceDecreaseBps);
    }
}

contract FakeAMM is Test {
    using MorphoMath for uint256;

    IOracle private immutable oracle;

    constructor(IOracle _oracle) {
        oracle = _oracle;
    }

    function swap(address tokenIn, address tokenOut, uint256 amountIn) external returns (uint256, uint256, uint256) {
        // 1. Transfer the token in from the user
        IERC20(tokenIn).transferFrom(msg.sender, address(this), amountIn);

        uint256 price = oracle.price(); // price of 1 tokenIn in tokenOut, scaled by oracle.decimals()
        uint256 amountOut = amountIn.mulDivDown(price, 10 ** uint256(oracle.decimals()));

        // Apply a random slippage between 0.1% and 2%.
        uint256 slippageBps = vm.randomUint(10, 201);
        amountOut = amountOut.mulDivDown(10_000 - slippageBps, 10_000);

        // 3. Transfer the token out to the user
        deal(tokenOut, address(this), amountOut);
        IERC20(tokenOut).transfer(msg.sender, amountOut);

        return (amountIn, amountOut, slippageBps);
    }
}
