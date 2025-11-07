// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Ownable, Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {IRewardVault} from "@strategies/src/interfaces/IRewardVault.sol";
import {CurveLendingMarketFactory} from "src/lending/factories/CurveLendingMarketFactory.sol";
import {IStrategyWrapper} from "src/lending/interfaces/IStrategyWrapper.sol";
import {IOracle} from "src/lending/interfaces/IOracle.sol";
import {MorphoStrategyWrapper} from "src/lending/wrappers/MorphoStrategyWrapper.sol";
import {MorphoMarketFactory} from "src/lending/factories/MorphoMarketFactory.sol";

interface IMonolithicCurveMorphoMarketFactory {
    function create(
        IRewardVault rewardVault,
        address quoteAsset,
        address quoteAssetFeed,
        uint256 quoteAssetFeedHeartbeat,
        address[] calldata token0ToUsdFeeds,
        uint256[] calldata token0ToUsdHeartbeats,
        address irm,
        uint256 lltv,
        uint256 initialSupply
    ) external returns (IStrategyWrapper collateral, IOracle oracle, bytes memory data);
}

contract MonolithicCurveMorphoMarketFactory is IMonolithicCurveMorphoMarketFactory, Ownable2Step {
    /// @dev Whether the factory is disabled
    bool public isFactoryDisabled;

    /// @dev The address of the Curve lending market factory
    CurveLendingMarketFactory public immutable CURVE_LENDING_MARKET_FACTORY;

    /// @dev The address of the Morpho market factory
    MorphoMarketFactory public immutable MORPHO_MARKET_FACTORY;

    /// @dev The address of the Morpho lending protocol
    address private immutable MORPHO_BLUE;

    /// @dev Thrown when the given address is zero.
    error AddressZero();

    /// @dev Thrown when the factory is disabled.
    error FactoryDisabled();

    /// @dev The address of the Morpho market factory
    constructor(address _curveLendingMarketFactory, address _morphoMarketFactory, address _admin) Ownable(_admin) {
        require(_curveLendingMarketFactory != address(0), AddressZero());
        require(_morphoMarketFactory != address(0), AddressZero());
        require(_admin != address(0), AddressZero());

        CURVE_LENDING_MARKET_FACTORY = CurveLendingMarketFactory(_curveLendingMarketFactory);
        MORPHO_MARKET_FACTORY = MorphoMarketFactory(_morphoMarketFactory);
        MORPHO_BLUE = MORPHO_MARKET_FACTORY.protocol();
    }

    ///////////////////////////////////////////////////////////////
    // --- MODIFIERS
    ///////////////////////////////////////////////////////////////

    modifier whenFactoryIsEnabled() {
        require(!isFactoryDisabled, FactoryDisabled());
        _;
    }

    ///////////////////////////////////////////////////////////////
    // --- MARKET CREATION
    ///////////////////////////////////////////////////////////////

    /// @notice Creates a Curve lending market for a given reward vault
    /// @param rewardVault The reward vault to use for the market
    /// @param quoteAsset The asset to use for the market
    /// @param quoteAssetFeed The feed to use for the market
    /// @param quoteAssetFeedHeartbeat The heartbeat to use for the market
    /// @param token0ToUsdFeeds The feeds to use for the market
    /// @param token0ToUsdHeartbeats The heartbeats to use for the market
    /// @param irm The IRM to use for the market
    /// @param lltv The LLTV to use for the market
    /// @param initialSupply The initial supply to use for the market. Can be 0.
    /// @return collateral The collateral token
    /// @return oracle The oracle
    /// @return data The data returned by the lending protocol after creating the market
    function create(
        IRewardVault rewardVault,
        address quoteAsset,
        address quoteAssetFeed,
        uint256 quoteAssetFeedHeartbeat,
        address[] calldata token0ToUsdFeeds,
        uint256[] calldata token0ToUsdHeartbeats,
        address irm,
        uint256 lltv,
        uint256 initialSupply
    ) external whenFactoryIsEnabled returns (IStrategyWrapper collateral, IOracle oracle, bytes memory data) {
        // 1. deploy the collateral
        collateral = new MorphoStrategyWrapper(rewardVault, MORPHO_BLUE, address(CURVE_LENDING_MARKET_FACTORY), "", "");

        CurveLendingMarketFactory.OracleParams memory oracleParams = CurveLendingMarketFactory.OracleParams(
            quoteAsset, quoteAssetFeed, quoteAssetFeedHeartbeat, token0ToUsdFeeds, token0ToUsdHeartbeats
        );

        CurveLendingMarketFactory.MarketParams memory marketParams =
            CurveLendingMarketFactory.MarketParams(irm, lltv, initialSupply);

        // 2. call the curve lending market factory to create the market
        (, oracle, data) = CURVE_LENDING_MARKET_FACTORY.deploy(
            collateral,
            CurveLendingMarketFactory.OracleType.STABLESWAP,
            oracleParams,
            marketParams,
            MORPHO_MARKET_FACTORY
        );

        return (collateral, oracle, data);
    }

    ///////////////////////////////////////////////////////////////
    // --- ADMIN FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Disables the factory
    function toggleFactory(bool value) external onlyOwner {
        isFactoryDisabled = value;
    }
}
