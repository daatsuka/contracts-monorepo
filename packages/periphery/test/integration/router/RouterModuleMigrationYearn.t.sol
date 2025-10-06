// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Vm} from "forge-std/src/Vm.sol";
import {RouterModuleMigrationYearn__migrate, MockYearnVault as YearnVault} from "test/unit/router/RouterModules/RouterModuleMigrationYearn/migrate.t.sol";
import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {ISignatureTransfer} from "@shared/src/permit2/IPermit2.sol";

/// @notice Extends the unit test with integration tests for the forked mainnet parameters
contract RouterModuleMigrationYearnFork is RouterModuleMigrationYearn__migrate {
    function setUp() public virtual override {
        vm.createSelectFork("mainnet", 22_275_265);

        super.setUp();
    }

    function test_fork_migratesTheTokenFromTheVaultToTheRewardVault() external {
        // it migrates the token from the vault to the reward vault

        // random holder
        address account = 0xdB2B9D473014d8c6A5E55dA92205199457Ba6624;
        vm.label({account: account, newLabel: "account"});

        // store the vault
        from = YearnVault(0x27B5739e22ad9033bcBf192059122d163b60349D);
        vm.label({account: address(from), newLabel: "Yearn Vault"});

        // store the asset used by the vault
        asset = from.token();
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

        // store the vault
        from = YearnVault(0x27B5739e22ad9033bcBf192059122d163b60349D);
        vm.label({account: address(from), newLabel: "Yearn Vault"});

        // store the asset used by the vault
        asset = from.token();
        vm.label({account: asset, newLabel: "asset"});

        // get some gauge tokens for the account to migrate

        uint256 balance = 1_000 * 10 ** IERC20Metadata(from.token()).decimals();
        deal(from.token(), account.addr, balance);
        vm.startPrank(account.addr);
        IERC20(from.token()).approve(address(from), balance);
        from.deposit(balance);
        vm.stopPrank();
        assertNotEq(from.balanceOf(account.addr), 0);

        balance = from.balanceOf(account.addr);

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
