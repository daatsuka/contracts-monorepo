// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {console} from "forge-std/src/console.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/interfaces/IERC20Metadata.sol";
import {IMorpho, MarketParams, Id, MarketParamsLib} from "@shared/src/interfaces/IMorpho.sol";
import {IRewardVault} from "@strategies/src/interfaces/IRewardVault.sol";
import {ICurvePool} from "@strategies/src/interfaces/ICurvePool.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";
import {IOracle, OracleType} from "src/lending/interfaces/IOracle.sol";
import {IStrategyWrapper} from "src/lending/interfaces/IStrategyWrapper.sol";
import {IChainlinkFeed} from "src/lending/interfaces/IChainlinkFeed.sol";
import {MorphoStrategyWrapper} from "src/lending/wrappers/MorphoStrategyWrapper.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IProtocolController} from "@strategies/src/interfaces/IProtocolController.sol";
import {CurveStableswapOracle} from "src/lending/oracles/CurveStableswapOracle.sol";
import {CurveCryptoswapOracle} from "src/lending/oracles/CurveCryptoswapOracle.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";

library StringLibrary {
    function append(string memory a, string memory b) internal pure returns (string memory) {
        return string(abi.encodePacked(a, b));
    }

    function append(string memory a, string memory b, string memory c) internal pure returns (string memory) {
        return string(abi.encodePacked(a, b, c));
    }

    function append(string memory a, string memory b, string memory c, string memory d)
        internal
        pure
        returns (string memory)
    {
        return string(abi.encodePacked(a, b, c, d));
    }

    function append(string memory a, string memory b, string memory c, string memory d, string memory e)
        internal
        pure
        returns (string memory)
    {
        return string(abi.encodePacked(a, b, c, d, e));
    }

    function append(
        string memory a,
        string memory b,
        string memory c,
        string memory d,
        string memory e,
        string memory f
    ) internal pure returns (string memory) {
        return string(abi.encodePacked(a, b, c, d, e, f));
    }

    function surround(string memory a) internal pure returns (string memory) {
        return string(abi.encodePacked(" (", a, ") "));
    }
}

abstract contract CurveMorphoMarketDeployer is Script {
    using StringLibrary for string;
    using SafeERC20 for IERC20Metadata;
    using SafeERC20 for IRewardVault;
    using Math for uint256;

    uint256 internal constant PROTOCOL_SCALING_EXPONENT = 36; // Morpho Blue
    address internal constant DEAD_ADDRESS = 0x000000000000000000000000000000000000dEaD;
    IMorpho internal constant MORPHO_BLUE = IMorpho(Common.MORPHO_BLUE);
    IProtocolController internal constant PROTOCOL_CONTROLLER = IProtocolController(CurveStrategy.PROTOCOL_CONTROLLER);

    struct OracleInputs {
        address quoteAsset;
        address quoteAssetFeed;
        uint256 quoteAssetFeedHeartbeat;
        address[] token0ToUsdFeeds;
        uint256[] token0ToUsdHeartbeats;
        OracleType oracleType;
    }

    struct MarketInputs {
        address irm;
        uint256 lltv;
        uint256 initialSupply;
    }

    struct Inputs {
        address rewardVault;
        address curvePool;
        OracleInputs oracle;
        MarketInputs market;
    }

    function run() external virtual returns (address collateral, address oracle, bytes32 marketId);

    function _run(Inputs memory inputs) internal returns (address _collateral, address _oracle, bytes32 _marketId) {
        // 1. Validate the inputs
        _validateInputs(inputs);
        _labelInputs(inputs);

        // 2. Human validation of the inputs
        _promptValidationMessage(inputs);

        // 3. Deploy the collateral token
        IStrategyWrapper collateral = _deployCollateral(inputs.rewardVault);

        // 4. Deploy the oracle
        IOracle oracle = _deployOracle(inputs);

        // 5. Create the lending market
        MarketParams memory morphoMarketParams = MarketParams({
            loanToken: inputs.oracle.quoteAsset,
            collateralToken: address(collateral),
            oracle: address(oracle),
            irm: inputs.market.irm,
            lltv: inputs.market.lltv
        });
        Id marketId = _createMarket(morphoMarketParams);

        // 6. Configure the collateral by setting the approved market ID and renouncing ownership
        _configureAndRenounceCollateral(collateral, marketId);

        // 7. Pre-seed the market if needed
        if (inputs.market.initialSupply != 0) _preSeedMarket(morphoMarketParams, inputs.market.initialSupply);

        // 8. Human confirmation of the deployed architecture
        _promptConfirmationMessage(morphoMarketParams, marketId);

        return (address(collateral), address(oracle), Id.unwrap(marketId));
    }

    // Deploy the collateral token
    function _deployCollateral(address rewardVault) internal virtual returns (IStrategyWrapper collateral) {
        vm.startBroadcast();
        collateral = new MorphoStrategyWrapper(
            IRewardVault(rewardVault),
            address(MORPHO_BLUE),
            msg.sender,
            "Stake DAO ", // name prefix
            "stakedao-" // symbol prefix
        );
        vm.stopBroadcast();
    }

    function _deployOracle(Inputs memory inputs) internal virtual returns (IOracle oracle) {
        vm.startBroadcast();
        if (inputs.oracle.oracleType == OracleType.STABLESWAP) {
            oracle = new CurveStableswapOracle(
                inputs.curvePool,
                inputs.oracle.quoteAsset,
                inputs.oracle.quoteAssetFeed,
                inputs.oracle.quoteAssetFeedHeartbeat,
                inputs.oracle.token0ToUsdFeeds,
                inputs.oracle.token0ToUsdHeartbeats,
                PROTOCOL_SCALING_EXPONENT
            );
        } else if (inputs.oracle.oracleType == OracleType.CRYPTOSWAP) {
            oracle = new CurveCryptoswapOracle(
                inputs.curvePool,
                inputs.oracle.quoteAsset,
                inputs.oracle.quoteAssetFeed,
                inputs.oracle.quoteAssetFeedHeartbeat,
                inputs.oracle.token0ToUsdFeeds,
                inputs.oracle.token0ToUsdHeartbeats,
                PROTOCOL_SCALING_EXPONENT
            );
        } else {
            revert("Invalid Oracle Type");
        }

        vm.stopBroadcast();
    }

    function _createMarket(MarketParams memory morphoMarketParams) internal virtual returns (Id marketId) {
        marketId = MarketParamsLib.id(morphoMarketParams);

        vm.startBroadcast();
        if (MORPHO_BLUE.market(marketId).lastUpdate == 0) MORPHO_BLUE.createMarket(morphoMarketParams);
        vm.stopBroadcast();
    }

    function _configureAndRenounceCollateral(IStrategyWrapper collateral, Id marketId) internal virtual {
        vm.startBroadcast();
        collateral.initialize(Id.unwrap(marketId));

        (bool success,) = address(collateral).call(abi.encodeWithSignature("renounceOwnership()"));
        require(success, "Failed to renounce ownership of the collateral");
        vm.stopBroadcast();
    }

    function _preSeedMarket(MarketParams memory morphoMarketParams, uint256 initialSupply) internal virtual {
        vm.startBroadcast();

        // Provide initial loan token liquidity to the freshly created market
        uint256 approvedAmount =
            IERC20Metadata(morphoMarketParams.loanToken).allowance(msg.sender, address(MORPHO_BLUE));
        if (approvedAmount < initialSupply) {
            IERC20Metadata(morphoMarketParams.loanToken).approve(address(MORPHO_BLUE), initialSupply);
        }
        MORPHO_BLUE.supply({
            marketParams: morphoMarketParams, assets: initialSupply, shares: 0, onBehalf: DEAD_ADDRESS, data: hex""
        });

        // Provide initial collateral to the market
        uint256 borrowAmount = (initialSupply * 9) / 10; // 90% of supplied liquidity
        uint256 collateralToSupply = Math.mulDiv(
            Math.mulDiv(
                borrowAmount,
                10 ** IOracle(morphoMarketParams.oracle).ORACLE_SCALING_EXPONENT(),
                IOracle(morphoMarketParams.oracle).price(),
                Math.Rounding.Ceil
            ),
            1e18,
            Math.mulDiv(morphoMarketParams.lltv, 9_500, 10_000), // 95 % of LLTV
            Math.Rounding.Ceil
        );

        IRewardVault vault = IStrategyWrapper(morphoMarketParams.collateralToken).REWARD_VAULT();
        approvedAmount = vault.allowance(msg.sender, address(morphoMarketParams.collateralToken));
        if (approvedAmount < collateralToSupply) {
            vault.approve(morphoMarketParams.collateralToken, collateralToSupply);
        }

        // Bootstrap utilisation: post enough collateral to reach 95 % of LLTV
        IStrategyWrapper(morphoMarketParams.collateralToken).depositShares(collateralToSupply, msg.sender);

        // Bootstrap utilisation: borrow 90 % of that
        MORPHO_BLUE.borrow({
            marketParams: morphoMarketParams,
            assets: borrowAmount,
            shares: 0,
            onBehalf: msg.sender,
            receiver: msg.sender
        });
        vm.stopBroadcast();
    }

    ///////////////////////////////////////////////////////////////
    // --- UTILS
    ///////////////////////////////////////////////////////////////

    function _validateInputs(Inputs memory inputs) internal view {
        require(block.chainid == 1, "Only mainnet is supported for the moment");
        require(inputs.rewardVault != address(0), "Invalid RewardVault");
        require(inputs.curvePool == IRewardVault(inputs.rewardVault).asset(), "Invalid Curve Pool");
        require(inputs.oracle.quoteAsset != address(0), "Invalid Loan Asset");
        if (inputs.oracle.quoteAssetFeed == address(0)) {
            require(
                address(inputs.oracle.quoteAsset) == address(ICurvePool(inputs.curvePool).coins(0)),
                "Missing loan asset feed to convert coins0 to loan asset"
            );
        } else {
            require(inputs.oracle.quoteAssetFeed != address(0), "Invalid Loan Asset Feed");
            require(inputs.oracle.quoteAssetFeedHeartbeat > 0, "Invalid Loan Asset Heartbeat");
        }
        require(
            inputs.oracle.token0ToUsdFeeds.length == inputs.oracle.token0ToUsdHeartbeats.length,
            "Invalid Chainlink Feeds/Heartbeats length"
        );
        for (uint256 i; i < inputs.oracle.token0ToUsdFeeds.length; i++) {
            require(inputs.oracle.token0ToUsdFeeds[i] != address(0), "Invalid Price Feed Address");
            require(inputs.oracle.token0ToUsdHeartbeats[i] != 0, "Invalid Price Feed Heartbeat");
            try IChainlinkFeed(inputs.oracle.token0ToUsdFeeds[i]).latestRoundData() returns (
                uint80, int256 latestPrice, uint256, uint256 updatedAt, uint80
            ) {
                require(latestPrice > 0, "Invalid Price Returned");
                require(updatedAt > block.timestamp - inputs.oracle.token0ToUsdHeartbeats[i], "Stale Price");
            } catch {
                revert("Invalid Price Feed Contract or not compliant");
            }
        }
        require(MORPHO_BLUE.isLltvEnabled(inputs.market.lltv), "LLTV not enabled");
        require(MORPHO_BLUE.isIrmEnabled(inputs.market.irm), "IRM not enabled");
        require(
            PROTOCOL_CONTROLLER.vault(IRewardVault(inputs.rewardVault).gauge())
                == address(IRewardVault(inputs.rewardVault)),
            "Invalid RewardVault registered in the protocol controller"
        );
        require(IRewardVault(inputs.rewardVault).PROTOCOL_ID() == bytes4(keccak256("CURVE")), "Invalid Protocol ID");
    }

    function _promptValidationMessage(Inputs memory inputs) internal {
        string memory prompt;
        prompt = prompt.append("\n\n\n--------------------------------\n");
        prompt = prompt.append(
            "You are about to deploy a lending market based on a Curve ",
            inputs.oracle.oracleType == OracleType.STABLESWAP ? "**Stableswap**" : "**Cryptoswap**",
            " pool.\n\n"
        );
        prompt = prompt.append("Here are the parameters of the market you are about to deploy:\n");
        prompt = prompt.append(
            "- Reward Vault that will be wrapped: ",
            vm.toString(address(inputs.rewardVault)),
            IRewardVault(inputs.rewardVault).name().surround(),
            "\n"
        );
        prompt = prompt.append(
            "- Curve Pool: ",
            vm.toString(inputs.curvePool),
            IERC20Metadata(IRewardVault(inputs.rewardVault).asset()).name().surround(),
            "\n"
        );
        address coins0 = ICurvePool(inputs.curvePool).coins(0);
        prompt = prompt.append(
            "- Coins0 of the pool: ", vm.toString(coins0), IERC20Metadata(coins0).symbol().surround(), "\n"
        );
        prompt = prompt.append(
            "- Loan Asset: ",
            vm.toString(inputs.oracle.quoteAsset),
            IERC20Metadata(inputs.oracle.quoteAsset).symbol().surround(),
            "\n"
        );
        prompt = prompt.append(
            "- Oracle Type: ", inputs.oracle.oracleType == OracleType.STABLESWAP ? "STABLESWAP" : "CRYPTOSWAP", "\n"
        );
        prompt = prompt.append("- IRM: ", vm.toString(inputs.market.irm), "\n");
        prompt = prompt.append("- LLTV: ", vm.toString(inputs.market.lltv / 1e15), "/1000" "\n");
        prompt = prompt.append("\n\n");
        if (inputs.oracle.token0ToUsdFeeds.length > 0) {
            prompt = prompt.append("Feeds that is responsible for converting token0 to USD:\n");
            for (uint256 i; i < inputs.oracle.token0ToUsdFeeds.length; i++) {
                // Feeds convert token0 to USD step by step
                prompt = prompt.append(
                    "- Hop ",
                    vm.toString(i),
                    ": ",
                    IChainlinkFeed(inputs.oracle.token0ToUsdFeeds[i]).description(),
                    "\n"
                );
            }
            prompt = prompt.append("\n\n");
        } else {
            prompt = prompt.append("No feeds provided. Coins0 must be the loan asset!\n\n");
        }

        if (inputs.market.initialSupply > 0) {
            uint256 decimals = IERC20Metadata(inputs.oracle.quoteAsset).decimals();
            uint256 divisor = 10 ** decimals;
            uint256 whole = inputs.market.initialSupply / divisor;
            uint256 fractional = inputs.market.initialSupply % divisor;
            string memory fracStr = vm.toString(fractional);
            while (bytes(fracStr).length < decimals) {
                fracStr = string(abi.encodePacked("0", fracStr));
            }
            prompt = prompt.append(
                "You are about to pre-seed the market with ",
                vm.toString(whole),
                ".",
                fracStr,
                " "
            );
            prompt = prompt.append(
                IERC20Metadata(inputs.oracle.quoteAsset).symbol(),
                ".\n\n"
            );
        }

        prompt = prompt.append(
            "Please, double check the heartbeats and the feeds you provided here: ",
            "https://docs.chain.link/data-feeds/price-feeds/addresses\n",
            "Only Chainlink compliant oracles are supported\n"
        );
        prompt = prompt.append("--------------------------------\n\n");
        prompt = prompt.append("---------> Are you sure you want to deploy this market? (y/n)");
        string memory answer = vm.prompt(prompt);
        if (keccak256(bytes(answer)) != keccak256(bytes("y")) && keccak256(bytes(answer)) != keccak256(bytes("yes"))) {
            revert("Deployment cancelled by user");
        }
    }

    function _promptConfirmationMessage(MarketParams memory morphoMarketParams, Id marketId) internal {
        uint256 price = IOracle(morphoMarketParams.oracle).price();

        string memory prompt = "\n\n\n--------------------------------\n";
        prompt = prompt.append("The LP token is priced ");
        prompt = prompt.append(vm.toString(price), " ", IERC20Metadata(morphoMarketParams.loanToken).symbol());
        prompt = prompt.append(" and uses ", vm.toString(IOracle(morphoMarketParams.oracle).decimals()), " decimals");
        prompt = prompt.append("\n\n");
        prompt = prompt.append("Does it make sense to you? (y/n)");

        string memory answer = vm.prompt(prompt);
        if (keccak256(bytes(answer)) != keccak256(bytes("y")) && keccak256(bytes(answer)) != keccak256(bytes("yes"))) {
            revert("Deployment cancelled by user");
        }

        console.log("--------------------------------");
        console.log("The market is deployed. You can now start borrowing from it.");
        console.log("Oracle: %s", morphoMarketParams.oracle);
        console.log("Collateral: %s", morphoMarketParams.collateralToken);
        console.log("Market ID: %s", vm.toString(Id.unwrap(marketId)));
        console.log("--------------------------------");
    }

    function _labelInputs(Inputs memory inputs) internal {
        vm.label(msg.sender, "Sender");
        vm.label(address(MORPHO_BLUE), "MorphoBlue");
        vm.label(address(PROTOCOL_CONTROLLER), "ProtocolController");
        vm.label(address(DEAD_ADDRESS), "DeadAddress");
        vm.label(inputs.rewardVault, "RewardVault");
        vm.label(inputs.curvePool, "CurvePool");
        vm.label(inputs.market.irm, "IRM");
        vm.label(inputs.oracle.quoteAsset, "LoanAsset");
        vm.label(inputs.oracle.quoteAssetFeed, "LoanAssetFeed");
        for (uint256 i; i < inputs.oracle.token0ToUsdFeeds.length; i++) {
            vm.label(
                inputs.oracle.token0ToUsdFeeds[i],
                string("PriceFeed ").append(IChainlinkFeed(inputs.oracle.token0ToUsdFeeds[i]).description().surround())
            );
        }
    }
}

