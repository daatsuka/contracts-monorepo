// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Vm} from "forge-std/src/Vm.sol";
import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {RouterModuleMigrationCurve__migrate, MockCurveLiquidityGauge as CurveLiquidityGauge} from "test/unit/router/RouterModules/RouterModuleMigrationCurve/migrate.t.sol";
import {ISignatureTransfer} from "@shared/src/permit2/IPermit2.sol";

/// @notice Extends the unit test with integration tests for the forked mainnet parameters
contract RouterModuleMigrationCurveFork is RouterModuleMigrationCurve__migrate {
    function setUp() public override {
        vm.createSelectFork("mainnet", 22_275_265);

        super.setUp();
    }

    function test_fork_migratesTheTokenFromTheLiquidityGaugeToTheRewardVault()
        external
    {
        // it migrates the token from the liquidity gauge to the reward vault

        // random holder
        address account = 0x826F5CcDB20044CaF36e31328652c4396bf01E65;
        vm.label({account: account, newLabel: "account"});

        // store the liquidity gauge
        from = CurveLiquidityGauge(0x4e6bB6B7447B7B2Aa268C16AB87F4Bb48BF57939);
        vm.label({account: address(from), newLabel: "Curve Liquidity Gauge"});

        // store the asset used by the liquidity gauge
        asset = from.lp_token();
        vm.label({account: asset, newLabel: "asset"});

        assertNotEq(from.balanceOf(account), 0);

        // ------------------------------------------------------------

        _test_token_migration(account, from.balanceOf(account));
    }

    function test_fork_migratesUsingPermit2() external {
        // it migrates the token from the liquidity gauge to the reward vault using permit2

        // generate from scratch a new account for the migration
        Vm.Wallet memory account = vm.createWallet("account");
        vm.label({account: account.addr, newLabel: "account"});

        // store the liquidity gauge
        from = CurveLiquidityGauge(0x4e6bB6B7447B7B2Aa268C16AB87F4Bb48BF57939);
        vm.label({account: address(from), newLabel: "Curve Liquidity Gauge"});

        // get some gauge tokens for the account to migrate
        uint256 balance = 1_000 * IERC20Metadata(from.lp_token()).decimals();
        deal(from.lp_token(), account.addr, balance);
        vm.startPrank(account.addr);
        IERC20(from.lp_token()).approve(address(from), balance);
        from.deposit(balance);
        vm.stopPrank();
        assertEq(from.balanceOf(account.addr), balance);

        // store the asset used by the liquidity gauge
        asset = from.lp_token();
        vm.label({account: asset, newLabel: "asset"});
        assertNotEq(from.balanceOf(account.addr), 0);

        // ------------------------------------------------------------

        // set the infinite allowance for permit2
        _utils_setInitialPermit2Allowance(address(from), account.addr);
        (
            ISignatureTransfer.PermitTransferFrom memory permit,
            bytes memory sig,

        ) = _utils_generatePermit2Payload(
                address(from),
                address(router),
                balance,
                account.privateKey
            );

        _test_token_migrationPermit2(account.addr, balance, permit, sig);
    }
}
