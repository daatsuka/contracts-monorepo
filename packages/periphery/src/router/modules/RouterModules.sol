// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {RouterModuleDeposit as Deposit} from "src/router/modules/RouterModuleDeposit.sol";
import {RouterModuleWithdraw as Withdraw} from "src/router/modules/RouterModuleWithdraw.sol";
import {RouterModuleClaim as Claim} from "src/router/modules/RouterModuleClaim.sol";
import {
    RouterModuleMigrationStakeDAOV1 as MigrationStakeDAOV1
} from "src/router/modules/RouterModuleMigrationStakeDAOV1.sol";
import {RouterModuleMigrationCurve as MigrationCurve} from "src/router/modules/RouterModuleMigrationCurve.sol";
import {RouterModuleMigrationYearn as MigrationYearn} from "src/router/modules/RouterModuleMigrationYearn.sol";
import {RouterModuleSDToken as SDToken} from "src/router/modules/RouterModuleSDToken.sol";
import {RouterModuleERC20Manager as ERC20Manager} from "src/router/modules/RouterModuleERC20Manager.sol";
import {RouterModuleEnso as Enso} from "src/router/modules/RouterModuleEnso.sol";
import {RouterModuleRewardsFetcher as RewardsFetcher} from "src/router/modules/RouterModuleRewardsFetcher.sol";
import {RouterModuleLending as Lending} from "src/router/modules/RouterModuleLending.sol";
import {RouterModuleWBTC18 as WBTC18} from "src/router/modules/RouterModuleWBTC18.sol";
import {RouterModuleVLSDT as VLSDT} from "src/router/modules/RouterModuleVLSDT.sol";
