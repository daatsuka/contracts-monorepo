// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

library RouterIdentifierMapping {
    uint8 internal constant DEPOSIT = 0x00;
    uint8 internal constant WITHDRAW = 0x01;
    uint8 internal constant CLAIM = 0x02;
    uint8 internal constant MIGRATION_STAKEDAOV1 = 0x03;
    uint8 internal constant MIGRATION_CURVE = 0x04;
    uint8 internal constant MIGRATION_YEARN = 0x05;
    uint8 internal constant SD_TOKEN = 0x06;
    uint8 internal constant ERC20_MANAGER = 0x07;
    uint8 internal constant ENSO = 0x08;
    uint8 internal constant REWARDS_FETCHER = 0x09;
    uint8 internal constant LENDING = 0x0A;
    uint8 internal constant WBTC18 = 0x0B;
    uint8 internal constant VLSDT = 0x0C;
}
