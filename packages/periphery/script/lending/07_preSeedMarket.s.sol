// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {IMorpho} from "@shared/src/interfaces/IMorpho.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {MarketParams, Id} from "@shared/src/interfaces/IMorpho.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IOracle} from "src/lending/interfaces/IOracle.sol";
import {IStrategyWrapper} from "src/lending/interfaces/IStrategyWrapper.sol";

/// @title Market Seeding Script for Morpho Blue
/// @notice This script seeds a Morpho Blue market to prevent zero utilization rate decay at deployment.
/// @dev It supplies liquidity to a dead address and borrows against collateral to artificially set utilization to ~90%.
///
/// @dev **PRE-REQUISITES FOR DEVELOPERS:**
/// Before running this script, ensure the deployer wallet (`msg.sender`) meets these criteria:
///
/// 1. **Environment Variables**:
///    - `MARKET_ID`: The unique identifier of the Morpho market (bytes32).
///    - `INITIAL_LOAN_SUPPLY`: The amount of loan token (in wei) to burn.
///      **RECOMMENDATION:** Set this to the equivalent of **~$1 USD**.
///      (e.g., if Loan Token is USDC, set `1000000`).
///
/// 2. **Token Holdings**: The deployer must hold:
///    - **Loan Token**: At least `INITIAL_LOAN_SUPPLY`.
///    - **Collateral Underlying (Vault Shares)**: Sufficient amount to wrap and use as collateral.
///      *The script calculates the required amount automatically based on Oracle price.*
///
/// 3. **Approvals**:
///    - The script performs `approve` calls automatically within `startBroadcast`.
///    - **Action**: You just need to have the tokens in your wallet.
///
/// Command to run the script:
/// ```
/// MARKET_ID=0x... INITIAL_LOAN_SUPPLY=... forge script PreSeedMorphoMarket \
/// --rpc-url $RPC_URL --account $ACCOUNT --broadcast -vvv
/// ```
contract PreSeedMorphoMarket is Script {
    IMorpho constant MORPHO = IMorpho(0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb);
    address constant DEAD_ADDRESS = 0x000000000000000000000000000000000000dEaD;

    function run() external {
        bytes32 marketId = vm.envBytes32("MARKET_ID");
        require(marketId != bytes32(0), "MARKET_ID is not set");
        uint256 initialLoanSupply = vm.envUint("INITIAL_LOAN_SUPPLY");

        MarketParams memory marketParams = MORPHO.idToMarketParams(Id.wrap(marketId));

        vm.startBroadcast();

        // ---------------------------------------------------------
        // 1. Supply Liquidity (Loan Token)
        // ---------------------------------------------------------
        // Approve Morpho to spend Loan Token
        IERC20Metadata(marketParams.loanToken).approve(address(MORPHO), initialLoanSupply);

        // Supply loan tokens to the dead address (Burned Liquidity)
        MORPHO.supply({
            marketParams: marketParams, assets: initialLoanSupply, shares: 0, onBehalf: DEAD_ADDRESS, data: hex""
        });

        // ---------------------------------------------------------
        // 2. Prepare Collateral Calculation
        // ---------------------------------------------------------
        // Calculate borrow amount (90% of supplied liquidity)
        uint256 borrowAmount = (initialLoanSupply * 9) / 10;

        // Calculate required collateral to maintain ~95% of LLTV safety margin
        // Formula: (BorrowAmount * OracleScale * OraclePrice) / (LLTV * 0.95)
        uint256 collateralToSupply = Math.mulDiv(
            Math.mulDiv(
                borrowAmount,
                10 ** IOracle(marketParams.oracle).ORACLE_SCALING_EXPONENT(),
                IOracle(marketParams.oracle).price(),
                Math.Rounding.Ceil
            ),
            1e18,
            Math.mulDiv(marketParams.lltv, 9_500, 10_000), // 95% of LLTV limit
            Math.Rounding.Ceil
        );

        // ---------------------------------------------------------
        // 3. Deposit & Supply Collateral (Strategy Wrapper)
        // ---------------------------------------------------------
        IERC20Metadata vault = IStrategyWrapper(marketParams.collateralToken).REWARD_VAULT();

        // A. Approve Wrapper to spend Vault Shares
        vault.approve(marketParams.collateralToken, collateralToSupply);

        // B. Deposit Vault Shares into Wrapper -> Mints Wrapper Token (Collateral)
        // Note: depositShares sends the Wrapper Token to address(this)
        IStrategyWrapper(marketParams.collateralToken).depositShares(collateralToSupply, address(this));

        // C. Approve Morpho to spend Wrapper Token (Collateral)
        IERC20Metadata(marketParams.collateralToken).approve(address(MORPHO), collateralToSupply);

        // D. Supply Wrapper Token as Collateral in Morpho
        MORPHO.supplyCollateral({
            marketParams: marketParams, assets: collateralToSupply, onBehalf: msg.sender, data: hex""
        });

        // ---------------------------------------------------------
        // 4. Borrow (Create Utilization)
        // ---------------------------------------------------------
        // Borrow 90% of the initial supply
        // The borrowed funds are sent to the dead address (Burned Debt)
        MORPHO.borrow({
            marketParams: marketParams, assets: borrowAmount, shares: 0, onBehalf: msg.sender, receiver: DEAD_ADDRESS
        });

        vm.stopBroadcast();
    }
}
