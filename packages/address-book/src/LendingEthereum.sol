// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

library Morpho {
    // Llamaland sREUSD/USDC market https://app.morpho.org/ethereum/market/0xdde45ad7e78bba0142b84c657963d42861d5bd6e667376fcc1239df14e7b1119/stakedao-llsreusd-usdc
    address internal constant LLSREUSD_USDC_ORACLE = 0xCc00d98162fEf57d6A1057a36C25D5326e3805c8;
    address internal constant LLSREUSD_USDC_COLLATERAL = 0x76589A6707a765f499BBF33C7be4db41C1Db7f58;
    bytes32 internal constant LLSREUSD_USDC_MARKET_ID =
        0xdde45ad7e78bba0142b84c657963d42861d5bd6e667376fcc1239df14e7b1119;
}
