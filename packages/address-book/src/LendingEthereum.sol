// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

library Morpho {
    address internal constant STAKEDAO_VAULT = 0x8EDCC305E633d29BFB383872e79401c506cE9E6f;
    address internal constant FACTORY_CURVE = 0x4A43f1157D66213A946d833AF9Bb09F2Ff6Ce6cc;
    address internal constant FACTORY_MORPHO = 0xBEa04221fA0f56D7f1e4b04C659bf1eF6a144A96;
    address internal constant PUBLIC_FACTORY_MONOLITHIC = 0x63ae9CFF25092f630d816ED4d75F5e9A9AAED004;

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

    // Curve USDT/crvUSD market https://app.morpho.org/ethereum/market/0xf5247777a8d248b82a25ca32a29e47c06ca955cd314b69db07fc8f332e374702
    address internal constant USDTCRVUSD_USDC_ORACLE = 0xae5D2566e8145fe1D33cA7Cac7317c37204c83d9;
    address internal constant USDTCRVUSD_USDC_COLLATERAL = 0x2343f786fc8366f0fA7C9A80B43CDA5731D9d1B4;
    bytes32 internal constant USDTCRVUSD_USDC_MARKET_ID =
        0xf5247777a8d248b82a25ca32a29e47c06ca955cd314b69db07fc8f332e374702;

    // Curve frxUSD/crvUSD market https://app.morpho.org/ethereum/market/0x933cab0a47e50028d999e0b3c0fb9b81ef41f6ebcb02865dad98395d961cb2f4
    address internal constant FRXUSDCRVUSD_USDC_ORACLE = 0x1aD89B0ce49a1ED2A3D5e269971c3efadbF085c6;
    address internal constant FRXUSDCRVUSD_USDC_COLLATERAL = 0xeBc3554f3659e8425e1Fb30E6f99ae08A03EE932;
    bytes32 internal constant FRXUSDCRVUSD_USDC_MARKET_ID =
        0x933cab0a47e50028d999e0b3c0fb9b81ef41f6ebcb02865dad98395d961cb2f4;

    // Curve pyUSD/crvUSD market https://app.morpho.org/ethereum/market/0x3b2e7f3b7e5c7392110542b754ba8523c358f25a2b88c586f2f1cd97d54196cc
    address internal constant PYUSDCRVUSD_USDC_ORACLE = 0x3C7929733bc13BFCb76C301f68b6e44D590514E3;
    address internal constant PYUSDCRVUSD_USDC_COLLATERAL = 0xd7A7992989C5B20eF48452C96aC4C6B71A17D61e;
    bytes32 internal constant PYUSDCRVUSD_USDC_MARKET_ID =
        0x3b2e7f3b7e5c7392110542b754ba8523c358f25a2b88c586f2f1cd97d54196cc;
}
