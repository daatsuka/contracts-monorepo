// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IChainlinkFeed} from "src/interfaces/IChainlinkFeed.sol";

/// @title CurveOracleChainlinkAdapter
/// @notice Wraps a Curve oracle so it can be consumed through the Chainlink price feed interface.
/// @author Stake DAO
/// @custom:github @stake-dao
/// @custom:contact contact@stakedao.org
contract CurveOracleChainlinkAdapter is IChainlinkFeed {
    /// @notice Immutable reference to the underlying Curve oracle.
    ICurveOracle internal immutable CURVE_ORACLE;

    /// @param curveOracle The Curve oracle to expose through the Chainlink interface.
    constructor(address curveOracle) {
        CURVE_ORACLE = ICurveOracle(curveOracle);
    }

    /// @notice Get the price from the Curve oracle.
    /// @dev This function calls the `price()` function of the Curve oracle.
    /// @return roundId Synthetic round id equal to the current block number.
    /// @return answer Latest price reported by the Curve oracle, scaled to 18 decimals.
    /// @return startedAt Timestamp for when the observation is considered valid (current block timestamp).
    /// @return updatedAt Timestamp indicating when the oracle was last updated (current block timestamp).
    /// @return answeredInRound Round id that produced the answer; mirrors `roundId` for Chainlink compatibility.
    function latestRoundData()
        external
        view
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        )
    {
        roundId = uint80(block.number);
        answer = int256(CURVE_ORACLE.price());
        startedAt = block.timestamp;
        updatedAt = startedAt;
        answeredInRound = roundId; // deprecated by Chainlink
    }

    function description() external pure returns (string memory) {
        return "Wrapped Curve Oracle Price Feed";
    }

    /// @return decimals The number of decimals of the price.
    function decimals() external pure returns (uint8) {
        return 18;
    }

    ///////////////////////////////////////////////////////////////
    // --- EXTRA FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @return the address of the Curve oracle wrapped by this adapter.
    function curvePriceOracle() external view returns (address) {
        return address(CURVE_ORACLE);
    }

    /// @notice This function exposes the main function from the curve oracle interface
    /// @return price The price from the Curve oracle.
    function price() external view returns (uint256) {
        return CURVE_ORACLE.price();
    }
}

/// @notice Minimal interface required to consume Curve oracle pricing data.
interface ICurveOracle {
    function price() external view returns (uint256);
}
