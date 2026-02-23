// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {External} from "@address-book/src/ExternalEthereum.sol";
import {Lending} from "@address-book/src/SDEthereum.sol";
import {CurveProtocol} from "@address-book/src/CurveEthereum.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/interfaces/IERC20Metadata.sol";
import {IRewardVault} from "@strategies/src/interfaces/IRewardVault.sol";
import {MorphoStrategyWrapper} from "src/lending/wrappers/MorphoStrategyWrapper.sol";
import {
    IMorphoChainlinkOracleV2Factory,
    IERC4626,
    AggregatorV3Interface
} from "@shared/src/interfaces/IMorphoChainlinkOracleV2Factory.sol";
import {IMorpho, MarketParamsLib, MarketParams, Id} from "@shared/src/interfaces/IMorpho.sol";

//// @notice Deploy the lending market for the Stake DAO wrapper of LlamaLand sreUSD/cvcrvUSD pool on Morpho Blue
/// @custom:links https://www.curve.finance/lend/ethereum/markets/0x4F79Fe450a2BAF833E8f50340BD230f5A3eCaFe9/create
///               https://www.stakedao.org/yield?search=Llamalend+cvcrvUSD
contract DeployCurveMorpho_Llamaland_sreUSDcvcrvUSDScript is Script {
    address internal constant LOAN_ASSET = External.USDC;
    address internal constant LENDING_PROTOCOL = Lending.MORPHO_BLUE;
    address internal constant REWARD_VAULT = 0x0DB9f8572abEb2e982782D869e764C9Fa162F2Bb;
    address internal constant CVCRVUSD_VAULT = 0xC32B0Cf36e06c790A568667A17DE80cba95A5Aad;
    uint256 internal constant MARKET_LLTV = 945000000000000000; // 94.5%

    function _deployOracle() internal returns (address oracle) {
        IERC4626 baseVault = IERC4626(CVCRVUSD_VAULT); // cvcrvUSD vault
        uint256 baseVaultConversionSample = 1e18;
        uint256 baseTokenDecimals = IERC20Metadata(baseVault.asset()).decimals(); // 18 (crvUSD decimals)
        AggregatorV3Interface baseFeed1 = AggregatorV3Interface(0xEEf0C605546958c1f899b6fB336C20671f9cD49F); // crvUSD/USD feed
        AggregatorV3Interface quoteFeed1 = AggregatorV3Interface(0x8fFfFfd4AfB6115b954Bd326cbe7B4BA576818f6); // USDC/USD feed
        uint256 quoteTokenDecimals = IERC20Metadata(LOAN_ASSET).decimals(); // 6 (USDC decimals)

        IMorphoChainlinkOracleV2Factory factory =
            IMorphoChainlinkOracleV2Factory(Lending.MORPHO_CHAINLINK_ORACLE_FACTORY);

        vm.startBroadcast();
        oracle = address(
            factory.createMorphoChainlinkOracleV2({
                baseVault: baseVault,
                baseVaultConversionSample: baseVaultConversionSample,
                baseFeed1: baseFeed1,
                baseFeed2: AggregatorV3Interface(address(0)),
                baseTokenDecimals: baseTokenDecimals,
                quoteVault: IERC4626(address(0)),
                quoteVaultConversionSample: uint256(1),
                quoteFeed1: quoteFeed1,
                quoteFeed2: AggregatorV3Interface(address(0)),
                quoteTokenDecimals: quoteTokenDecimals,
                salt: bytes32(0)
            })
        );
        vm.stopBroadcast();
    }

    function _deployCollateral(address lendingProtocol) internal returns (address collateral) {
        IRewardVault rewardVault = IRewardVault(REWARD_VAULT);
        address owner = address(msg.sender);

        vm.startBroadcast();
        collateral = address(new MorphoStrategyWrapper(rewardVault, lendingProtocol, owner, "", ""));
        vm.stopBroadcast();
    }

    function _createMarket(address lendingProtocol, address collateral, address loanAsset, address oracle)
        internal
        returns (bytes32 marketId)
    {
        IMorpho morpho = IMorpho(lendingProtocol);
        address irm = Lending.MORPHO_ADAPTIVE_CURVE_IRM;

        MarketParams memory marketParams = MarketParams({
            loanToken: loanAsset, collateralToken: address(collateral), oracle: oracle, irm: irm, lltv: MARKET_LLTV
        });
        vm.startBroadcast();
        morpho.createMarket(marketParams);
        vm.stopBroadcast();

        marketId = Id.unwrap(MarketParamsLib.id(marketParams));
    }

    function _setupCollateral(address collateral, bytes32 marketId) internal {
        vm.startBroadcast();
        MorphoStrategyWrapper(collateral).initialize(marketId);
        MorphoStrategyWrapper(collateral).renounceOwnership(); // we don't need the ownership anymore
        vm.stopBroadcast();
    }

    function _safetyCheck(
        address oracle,
        address lendingProtocol,
        address collateral,
        address loanAsset,
        bytes32 marketId
    ) internal view {
        IMorpho morpho = IMorpho(lendingProtocol);

        // Check the market parameters
        MarketParams memory marketParams = morpho.idToMarketParams(Id.wrap(marketId));
        require(marketParams.oracle == oracle, "Oracle mismatch");
        require(marketParams.collateralToken == collateral, "Collateral mismatch");
        require(marketParams.loanToken == loanAsset, "Loan asset mismatch");
        require(marketParams.irm == Lending.MORPHO_ADAPTIVE_CURVE_IRM, "IRM mismatch");
        require(marketParams.lltv == MARKET_LLTV, "LLTV mismatch");

        // Check the configuration of the collateral
        MorphoStrategyWrapper wrapper = MorphoStrategyWrapper(collateral);
        require(wrapper.LENDING_PROTOCOL() == lendingProtocol, "Lending protocol mismatch");
        require(address(wrapper.REWARD_VAULT()) == REWARD_VAULT, "Reward vault mismatch");
        require(address(wrapper.MAIN_REWARD_TOKEN()) == CurveProtocol.CRV, "Main reward token mismatch");
        require(wrapper.lendingMarketId() == marketId, "Market ID mismatch");
        require(wrapper.owner() == address(0), "Owner mismatch");
    }

    function run() external returns (address oracle, address collateral, bytes32 marketId) {
        oracle = 0xCc00d98162fEf57d6A1057a36C25D5326e3805c8; // Llamaland sREUSD/USDC oracle
        // oracle = _deployOracle();
        collateral = _deployCollateral(LENDING_PROTOCOL);
        marketId = _createMarket(LENDING_PROTOCOL, collateral, LOAN_ASSET, oracle);

        _setupCollateral(collateral, marketId);
        _safetyCheck(oracle, LENDING_PROTOCOL, collateral, LOAN_ASSET, marketId);
    }
}

