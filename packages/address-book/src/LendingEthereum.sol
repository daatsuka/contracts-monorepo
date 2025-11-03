// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

library Morpho {
    address internal constant FACTORY_CURVE = 0xcd4F7F544fdCb65CAe10a6A05C1C93194Db9E514;
    address internal constant FACTORY_MORPHO = 0xD881A9820EbD5Ed8365aF26fb2C0f74720D448d9;

    // Llamaland sREUSD/USDC market https://app.morpho.org/ethereum/market/0xdde45ad7e78bba0142b84c657963d42861d5bd6e667376fcc1239df14e7b1119/stakedao-llsreusd-usdc
    address internal constant LLSREUSD_USDC_ORACLE = 0xCc00d98162fEf57d6A1057a36C25D5326e3805c8;
    address internal constant LLSREUSD_USDC_COLLATERAL = 0x76589A6707a765f499BBF33C7be4db41C1Db7f58;
    bytes32 internal constant LLSREUSD_USDC_MARKET_ID =
        0xdde45ad7e78bba0142b84c657963d42861d5bd6e667376fcc1239df14e7b1119;

    // Curve USDC/crvUSD market https://app.morpho.org/ethereum/market/0x9ba82a4b7009e362b88f8c4b428e46ef2eedf7c62fe63adbc2b851733a70b848
    address internal constant USDCCRVUSD_USDC_ORACLE = 0xAAd341b4Dc66DCC2C5d6E86e1d252c311C62f757;
    address internal constant USDCCRVUSD_USDC_COLLATERAL = 0xF169457F89bEeC726e0e9344a59C85328D285f2C;
    bytes32 internal constant USDCCRVUSD_USDC_MARKET_ID =
        0x9ba82a4b7009e362b88f8c4b428e46ef2eedf7c62fe63adbc2b851733a70b848;
}
