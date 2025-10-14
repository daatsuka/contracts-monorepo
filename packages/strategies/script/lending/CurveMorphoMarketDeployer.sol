// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {console} from "forge-std/src/console.sol";
import {IRewardVault} from "src/interfaces/IRewardVault.sol";
import {MarketParams, Id, IMorphoBase} from "shared/src/morpho/IMorpho.sol";
import {IOracle} from "src/interfaces/IOracle.sol";
import {IStrategyWrapper} from "src/interfaces/IStrategyWrapper.sol";
import {IChainlinkFeed} from "src/interfaces/IChainlinkFeed.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/interfaces/IERC20Metadata.sol";
import {ICurvePool} from "src/interfaces/ICurvePool.sol";
import {ILendingFactory} from "src/interfaces/ILendingFactory.sol";
import {CurveLendingMarketFactory} from "src/integrations/curve/lending/CurveLendingMarketFactory.sol";
import {MorphoStrategyWrapper} from "src/wrappers/MorphoStrategyWrapper.sol";
import {Common} from "@address-book/src/CommonEthereum.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

abstract contract CurveMorphoMarketDeployer is Script {
    using Prompt for string;

    struct Inputs {
        address factory;
        address rewardVault;
        address curvePool;
        address irm;
        uint256 lltv;
        address loanAsset;
        address loanAssetFeed;
        uint256 loanAssetFeedHeartbeat;
        address[] priceFeeds;
        uint256[] priceFeedsHeartbeats;
        address lendingFactory;
        uint256 initialSupply;
        CurveLendingMarketFactory.OracleType oracleType;
    }

    function run() external virtual returns (bytes memory);

    function _run(Inputs memory inputs) internal returns (bytes memory) {
        // 1. Pre-validate the inputs
        _preValidateInput(inputs);
        _labelInputs(inputs);

        // 2. Build parameters
        CurveLendingMarketFactory.MarketParams
            memory marketParams = CurveLendingMarketFactory.MarketParams(
                inputs.irm,
                inputs.lltv,
                inputs.initialSupply
            );

        CurveLendingMarketFactory.OracleParams
            memory oracleParams = CurveLendingMarketFactory.OracleParams({
                loanAsset: inputs.loanAsset,
                loanAssetFeed: inputs.loanAssetFeed,
                loanAssetFeedHeartbeat: inputs.loanAssetFeedHeartbeat,
                priceFeeds: inputs.priceFeeds,
                priceFeedsHeartbeats: inputs.priceFeedsHeartbeats
            });

        // 3. Validate with the deployer the parameters before deploying
        _validatePrompt(
            IRewardVault(inputs.rewardVault),
            inputs.curvePool,
            marketParams,
            oracleParams,
            inputs.oracleType
        );

        vm.startBroadcast();
        // 4. Deploy the collateral token and set the owner to the the lending market factory (needed to initialize it)
        IStrategyWrapper collateral = new MorphoStrategyWrapper(
            IRewardVault(inputs.rewardVault),
            ILendingFactory(inputs.lendingFactory).protocol(),
            inputs.factory // the factory takes care of changing the owner afterwards
        );

        // 5. Deploy and configure the market
        (, IOracle oracle, bytes memory data) = CurveLendingMarketFactory(
            inputs.factory
        ).deploy(
                collateral,
                inputs.curvePool,
                inputs.oracleType,
                oracleParams,
                marketParams,
                ILendingFactory(inputs.lendingFactory)
            );
        vm.stopBroadcast();

        // 6. Confirm the deployed market
        _confirmationPrompt(
            inputs.loanAsset,
            inputs.curvePool,
            oracle,
            collateral,
            data
        );

        return data;
    }

    function _preValidateInput(Inputs memory inputs) internal view {
        require(
            inputs.factory != address(0),
            "Invalid CurveLendingMarketFactory"
        );
        require(inputs.rewardVault != address(0), "Invalid RewardVault");
        require(inputs.curvePool != address(0), "Invalid Curve Pool");
        require(inputs.loanAsset != address(0), "Invalid Loan Asset");
        require(inputs.loanAssetFeed != address(0), "Invalid Loan Asset Feed");
        require(
            inputs.loanAssetFeedHeartbeat > 0,
            "Invalid Loan Asset Heartbeat"
        );
        require(
            inputs.priceFeeds.length == inputs.priceFeedsHeartbeats.length,
            "Invalid Chainlink Feeds/Heartbeats length"
        );
        for (uint256 i; i < inputs.priceFeeds.length; i++) {
            require(inputs.priceFeeds[i] != address(0), "Invalid Price Feed");
            require(
                inputs.priceFeedsHeartbeats[i] != 0,
                "Invalid Price Feed Heartbeat"
            );
        }
        require(inputs.lendingFactory != address(0), "Invalid LendingFactory");
        require(block.chainid == 1, "Only mainnet is supported for the moment");
        (bool ok, bytes memory result) = Common.MORPHO_BLUE.staticcall(
            abi.encodeWithSelector(
                IMorphoBase.isLltvEnabled.selector,
                inputs.lltv
            )
        );
        require(ok == true && abi.decode(result, (bool)), "LLTV not enabled");
    }

    function _validatePrompt(
        IRewardVault rewardVault,
        address curvePool,
        CurveLendingMarketFactory.MarketParams memory marketParams,
        CurveLendingMarketFactory.OracleParams memory oracleParams,
        CurveLendingMarketFactory.OracleType oracleType
    ) internal {
        string memory prompt;
        prompt = prompt.append("\n\n\n--------------------------------\n");
        prompt = prompt.append(
            "You are about to deploy a lending market based on a Curve ",
            oracleType == CurveLendingMarketFactory.OracleType.STABLESWAP
                ? "**Stableswap**"
                : "**Cryptoswap**",
            " pool.\n\n"
        );
        prompt = prompt.append(
            "Here are the parameters of the market you are about to deploy:\n"
        );
        prompt = prompt.append(
            "- Reward Vault that will be wrapped: ",
            vm.toString(address(rewardVault)),
            rewardVault.name().surround(),
            "\n"
        );
        prompt = prompt.append(
            "- Curve Pool: ",
            vm.toString(curvePool),
            IERC20Metadata(rewardVault.asset()).name().surround(),
            "\n"
        );
        prompt = prompt.append(
            "- Coins0 of the pool: ",
            vm.toString(ICurvePool(curvePool).coins(0)),
            "\n"
        );
        prompt = prompt.append(
            "- Loan Asset: ",
            vm.toString(oracleParams.loanAsset),
            IERC20Metadata(oracleParams.loanAsset).name().surround(),
            "\n"
        );
        prompt = prompt.append(
            "- Oracle Type: ",
            oracleType == CurveLendingMarketFactory.OracleType.STABLESWAP
                ? "STABLESWAP"
                : "CRYPTOSWAP",
            "\n"
        );
        prompt = prompt.append("- IRM: ", vm.toString(marketParams.irm), "\n");
        prompt = prompt.append(
            "- LLTV: ",
            vm.toString(marketParams.lltv / 1e15),
            "/1000"
            "\n"
        );
        prompt = prompt.append("\n\n");
        prompt = prompt.append(
            "Feeds that is responsible for converting token0 to USD:\n"
        );
        for (uint256 i; i < oracleParams.priceFeeds.length; i++) {
            // Feeds convert token0 to USD step by step
            prompt = prompt.append(
                "- Hop ",
                vm.toString(i),
                ": ",
                IChainlinkFeed(oracleParams.priceFeeds[i]).description(),
                "\n"
            );
        }
        prompt = prompt.append("\n\n");
        prompt = prompt.append(
            "Please, double check the heartbeats and the feeds you provided here: ",
            "https://docs.chain.link/data-feeds/price-feeds/addresses\n",
            "Only Chainlink compliant oracles are supported\n"
        );
        prompt = prompt.append("--------------------------------\n\n");
        prompt = prompt.append(
            "---------> Are you sure you want to deploy this market? (y/n)"
        );
        string memory answer = vm.prompt(prompt);
        if (
            keccak256(bytes(answer)) != keccak256(bytes("y")) &&
            keccak256(bytes(answer)) != keccak256(bytes("yes"))
        ) {
            revert("Deployment cancelled by user");
        }
    }

    function _confirmationPrompt(
        address loanAsset,
        address curvePool,
        IOracle oracle,
        IStrategyWrapper wrapper,
        bytes memory data
    ) internal {
        uint256 price = oracle.price();
        uint256 unscaledPrice = price /
            (10 **
                (oracle.ORACLE_BASE_EXPONENT() -
                    wrapper.decimals() +
                    IERC20Metadata(oracle.LOAN_ASSET()).decimals()));

        string memory prompt = "\n\n\n--------------------------------\n";
        prompt = prompt.append("The LP token is priced ");
        prompt = prompt.append(
            vm.toString(unscaledPrice),
            " ",
            IERC20Metadata(loanAsset).symbol()
        );

        prompt = prompt.append("\n\n");
        prompt = prompt.append("Does it make sense to you? (y/n)");

        string memory answer = vm.prompt(prompt);
        if (
            keccak256(bytes(answer)) != keccak256(bytes("y")) &&
            keccak256(bytes(answer)) != keccak256(bytes("yes"))
        ) {
            revert("Deployment cancelled by user");
        }

        console.log("--------------------------------");
        console.log(
            "The market is deployed. You can now start borrowing from it."
        );
        console.log("Oracle: %s", address(oracle));
        console.log("Wrapper: %s", address(wrapper));
        console.log("Market ID: %s", vm.toString(abi.decode(data, (bytes32))));
        console.log("--------------------------------");
    }

    function _labelInputs(Inputs memory inputs) internal {
        vm.label(inputs.factory, "CurveLendingMarketFactory");
        vm.label(inputs.lendingFactory, "LendingFactory");
        vm.label(inputs.rewardVault, "RewardVault");
        vm.label(inputs.curvePool, "CurvePool");
        vm.label(inputs.irm, "IRM");
        vm.label(inputs.loanAsset, "LoanAsset");
        vm.label(inputs.loanAssetFeed, "LoanAssetFeed");
        for (uint256 i; i < inputs.priceFeeds.length; i++) {
            vm.label(
                inputs.priceFeeds[i],
                string("PriceFeed ").append(
                    IChainlinkFeed(inputs.priceFeeds[i])
                        .description()
                        .surround()
                )
            );
        }
    }
}

library Prompt {
    function append(
        string memory a,
        string memory b
    ) internal pure returns (string memory) {
        return string(abi.encodePacked(a, b));
    }
    function append(
        string memory a,
        string memory b,
        string memory c
    ) internal pure returns (string memory) {
        return string(abi.encodePacked(a, b, c));
    }
    function append(
        string memory a,
        string memory b,
        string memory c,
        string memory d
    ) internal pure returns (string memory) {
        return string(abi.encodePacked(a, b, c, d));
    }
    function append(
        string memory a,
        string memory b,
        string memory c,
        string memory d,
        string memory e
    ) internal pure returns (string memory) {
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
