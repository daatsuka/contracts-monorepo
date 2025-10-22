// SPDX-License-Identifier: MIT
pragma solidity >=0.8.0 <0.9.0;

import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";

interface IOracle {
    function ORACLE_BASE_EXPONENT() external view returns (uint256);
    function price() external view returns (uint256);
    function decimals() external view returns (uint8);
    function LOAN_ASSET() external view returns (IERC20Metadata);
    function LOAN_ASSET_FEED_DECIMALS() external view returns (uint8);
}
