// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

/// @title Shared strategy infrastructure addresses on Ethereum mainnet.
/// @dev These are protocol-agnostic — used by Curve, Balancer, and any future integration.
library StrategiesCommon {
    address internal constant PROTOCOL_CONTROLLER = 0x2d8BcE1FaE00a959354aCD9eBf9174337A64d4fb;
    address internal constant PROTOCOL_TIMELOCK = 0xb27afc7844988948FBd6210AeF4E1362bC2d8E6a;
    address internal constant REGISTRAR = 0x1c3A4d06532D9D1C631F99eC50dD72dA43a5c6De;
    address internal constant REWARD_ROUTER = 0x9A207a85E372fCDAC3014F945a65868f2a05Ba12;
    address internal constant REWARD_RECEIVER_IMPLEMENTATION = 0x78f1bBA3868B67f4994b3e7f7ec9b0485Dc85aD7;
}
