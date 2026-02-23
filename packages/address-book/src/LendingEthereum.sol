// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

library Morpho {
    address internal constant STAKEDAO_VAULT = 0x8EDCC305E633d29BFB383872e79401c506cE9E6f;
    address internal constant PUBLIC_FACTORY_MONOLITHIC = 0xf863337EE1a65Ec8c95392c8Aaa8eDEd86b7B80f;
    address internal constant LIQUIDATION_MODULE = 0x2e8328b978558FA01715F2220D07801DD0882621;

    // Llamaland sREUSD/USDC market https://app.morpho.org/ethereum/market/0x9c1f0e3cb1c0b7ecbecf983e8ebe7c81599b3fb4c3a60b6a39fa03fc1ba5dc8e
    address internal constant LLSREUSD_USDC_ORACLE = 0xCc00d98162fEf57d6A1057a36C25D5326e3805c8;
    address internal constant LLSREUSD_USDC_COLLATERAL = 0x6aEe69A11D5fB0e71c813Fe8419D84b12FB11FdA;
    bytes32 internal constant LLSREUSD_USDC_MARKET_ID =
        0x9c1f0e3cb1c0b7ecbecf983e8ebe7c81599b3fb4c3a60b6a39fa03fc1ba5dc8e;

    // Curve USDC/crvUSD market https://app.morpho.org/ethereum/market/0x7e66ce6d3e2a27db0dab1d9c16dd313a4658eb6317a75d3bf8de8fe8a5880f96
    address internal constant USDCCRVUSD_USDC_ORACLE = 0x3bb43EF3EBF21E84c38e958fbF85af482d594C77;
    address internal constant USDCCRVUSD_USDC_COLLATERAL = 0x393C0cf85E5a60b730e705396f3bea71648FA3A0;
    bytes32 internal constant USDCCRVUSD_USDC_MARKET_ID =
        0x7e66ce6d3e2a27db0dab1d9c16dd313a4658eb6317a75d3bf8de8fe8a5880f96;

    // Curve USDT/crvUSD market https://app.morpho.org/ethereum/market/0x68d35b050f930a801087aa0aca91da1bc32f84783277813b619e3e1d0bf00a2f
    address internal constant USDTCRVUSD_USDC_ORACLE = 0x0833501FC146846D651D8F073e79a23bfB8193Ae;
    address internal constant USDTCRVUSD_USDC_COLLATERAL = 0x92abCF6813150a9F78540cAa4feE6115a713F505;
    bytes32 internal constant USDTCRVUSD_USDC_MARKET_ID =
        0x68d35b050f930a801087aa0aca91da1bc32f84783277813b619e3e1d0bf00a2f;

    // Curve frxUSD/crvUSD market https://app.morpho.org/ethereum/market/0xa67cfcdf2a2637c78fd6e1879e27448be7abe90c6ef1be4a1ca4337db886c8e3
    address internal constant FRXUSDCRVUSD_USDC_ORACLE = 0x70979F4Ad0Cd9d894d73bc747Cc8DD7a269B5551;
    address internal constant FRXUSDCRVUSD_USDC_COLLATERAL = 0xF7dAf52958690F1dc89CD377d638e9Fc94E76ACF;
    bytes32 internal constant FRXUSDCRVUSD_USDC_MARKET_ID =
        0xa67cfcdf2a2637c78fd6e1879e27448be7abe90c6ef1be4a1ca4337db886c8e3;

    // Curve pyUSD/crvUSD market https://app.morpho.org/ethereum/market/0x9ff17ee333e340b4f833ba0ba36899a44ea6808ea2d739928f80fec89cf7ba2e
    address internal constant PYUSDCRVUSD_USDC_ORACLE = 0x22ec58046c98933bE51c1DF5C165Ae8cb2fc3B36;
    address internal constant PYUSDCRVUSD_USDC_COLLATERAL = 0xC3361F107c0b82864D5B100A2f3C3E0a1a3586DA;
    bytes32 internal constant PYUSDCRVUSD_USDC_MARKET_ID =
        0x9ff17ee333e340b4f833ba0ba36899a44ea6808ea2d739928f80fec89cf7ba2e;

    // Curve frxUSD/crvUSD market https://app.morpho.org/ethereum/market/0x7629b62c42febfccd87a8eb76bd91587b33bbcd474cb79bc4964aeb0479e4e53
    address internal constant FRXUSDCRVUSD_FRXUSD_ORACLE = 0xDE00641b654B5E6447D0277a8bEad00309Fc86c2;
    address internal constant FRXUSDCRVUSD_FRXUSD_COLLATERAL = 0x61ec68a5a79905a82Bd594dC847E284Df17a8760;
    bytes32 internal constant FRXUSDCRVUSD_FRXUSD_MARKET_ID =
        0x7629b62c42febfccd87a8eb76bd91587b33bbcd474cb79bc4964aeb0479e4e53;

    // Curve frxUSD/msUSD market https://app.morpho.org/ethereum/market/0x24a1ac1fb21a206906af5acf2d65a6e6d9627823c195efef112d3a9b6cd5eab6
    address internal constant FRXUSDMSUSD_FRXUSD_ORACLE = 0xC5860e9e6b6F6E9D79DCe5c5AB0F7A4b878Bd431;
    address internal constant FRXUSDMSUSD_FRXUSD_COLLATERAL = 0x3B855AA8CC56a3cBd5dBb5456F5A13Ce86AA0fe8;
    bytes32 internal constant FRXUSDMSUSD_FRXUSD_MARKET_ID =
        0x24a1ac1fb21a206906af5acf2d65a6e6d9627823c195efef112d3a9b6cd5eab6;

    // Curve frxUSD/oUSD market https://app.morpho.org/ethereum/market/0xb7d1981ca0657c42bf003aca966f6a873ade2ae55d472d019a4ea03bc74f29f0
    address internal constant FRXUSDOUSD_FRXUSD_ORACLE = 0xF0fC06217C5a728776AAc76F4bc5cf3112730960;
    address internal constant FRXUSDOUSD_FRXUSD_COLLATERAL = 0x95B2b136eb0Bf075072D0c759e475453711A33f5;
    bytes32 internal constant FRXUSDOUSD_FRXUSD_MARKET_ID =
        0xb7d1981ca0657c42bf003aca966f6a873ade2ae55d472d019a4ea03bc74f29f0;

    // Curve frxUSD/avUSD market https://app.morpho.org/ethereum/market/0x3a7c4f7a5b837facbad5ca9313042d5864c4ef5dda582c5d7339dfd431f39dc1
    address internal constant FRXUSDAVUSD_FRXUSD_ORACLE = 0x19747F93d0cd37FdF8bf52Bc158880888418316a;
    address internal constant FRXUSDAVUSD_FRXUSD_COLLATERAL = 0x4926F23927fbABe8580c183E07E34D4B147EaFc0;
    bytes32 internal constant FRXUSDAVUSD_FRXUSD_MARKET_ID =
        0x3a7c4f7a5b837facbad5ca9313042d5864c4ef5dda582c5d7339dfd431f39dc1;
}
