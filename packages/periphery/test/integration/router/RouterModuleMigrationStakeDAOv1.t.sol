// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Vm} from "forge-std/src/Vm.sol";
import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {RouterModuleMigrationStakeDAOV1__migrate, MockVault as StakeDAOVault} from "test/unit/router/RouterModules/RouterModuleMigrationStakeDAOV1/migrate.t.sol";
import {ISignatureTransfer} from "@shared/src/permit2/IPermit2.sol";

/// @notice Extends the unit test with integration tests for the forked mainnet parameters
contract RouterModuleMigrationStakeDAOV1Fork is
    RouterModuleMigrationStakeDAOV1__migrate
{
    function setUp() public override {
        vm.createSelectFork("mainnet", 22_275_265);

        super.setUp();
    }

    function test_fork_migratesTheTokenFromTheVaultToTheRewardVault() external {
        // it migrates the token from the vault to the reward vault

        // random holder
        address account = 0xA585a2096314a6FD183196c5C62B73d1B28656E7;
        vm.label({account: account, newLabel: "account"});

        // store the vault
        from = StakeDAOVault(0x08d0Ce415bE57805209B41d438984ea0814910a8);
        vm.label({account: address(from), newLabel: "Stake DAO Vault"});

        // store the asset used by the vault
        asset = from.token();
        vm.label({account: asset, newLabel: "asset"});

        uint256 balance = IERC20(from.liquidityGauge()).balanceOf(account);

        assertNotEq(balance, 0);

        // ------------------------------------------------------------

        _test_token_migration(account, balance);
    }

    function test_fork_migratesUsingPermit2() external {
        // it migrates the token from the vault to the reward vault

        // generate from scratch a new account for the migration
        Vm.Wallet memory account = vm.createWallet("account");
        vm.label({account: account.addr, newLabel: "account"});

        // store the vault
        from = StakeDAOVault(0x08d0Ce415bE57805209B41d438984ea0814910a8);
        vm.label({account: address(from), newLabel: "Stake DAO Vault"});

        // store the asset used by the vault
        asset = from.token();
        vm.label({account: asset, newLabel: "asset"});

        uint256 balance = 1_000 * IERC20Metadata(asset).decimals();
        deal(asset, account.addr, balance);
        vm.startPrank(account.addr);
        IERC20(asset).approve(address(from), balance);
        IVault(address(from)).deposit(account.addr, balance, false);
        vm.stopPrank();

        assertNotEq(IERC20(from.liquidityGauge()).balanceOf(account.addr), 0);
        balance = IERC20(from.liquidityGauge()).balanceOf(account.addr);

        // ------------------------------------------------------------

        // set the infinite allowance for permit2
        _utils_setInitialPermit2Allowance(
            address(from.liquidityGauge()),
            account.addr
        );
        (
            ISignatureTransfer.PermitTransferFrom memory permit,
            bytes memory sig,

        ) = _utils_generatePermit2Payload(
                address(from.liquidityGauge()),
                address(router),
                balance,
                account.privateKey
            );

        _test_token_migrationPermit2(account.addr, balance, permit, sig);
    }
}

interface IVault {
    function deposit(
        address account,
        uint256 asset,
        bool claimRewards
    ) external;
}
