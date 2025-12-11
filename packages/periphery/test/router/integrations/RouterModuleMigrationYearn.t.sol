// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Vm} from "forge-std/src/Vm.sol";
import {
    RouterModuleMigrationYearn__migrate,
    MockYearnVault as YearnVault
} from "test/router/unit/RouterModules/RouterModuleMigrationYearn/migrate.t.sol";
import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {ISignatureTransfer} from "@shared/test/permit2/Permit2TestLibrary.sol";

interface IYearnVaultFork {
    function token() external view returns (address);
    function deposit(uint256 amount) external returns (uint256);
    function withdraw(uint256 maxShares) external returns (uint256);
    function pricePerShare() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
    function totalAssets() external view returns (uint256);
    function totalSupply() external view returns (uint256);
    function lockedProfit() external view returns (uint256);
    function lockedProfitDegradation() external view returns (uint256);
    function lastReport() external view returns (uint256);
}

/// @notice Extends the unit test with integration tests for the forked mainnet parameters
contract RouterModuleMigrationYearnFork is RouterModuleMigrationYearn__migrate {
    function setUp() public virtual override {
        vm.createSelectFork("mainnet", 22_275_265);

        super.setUp();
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

        uint256 shares = from.balanceOf(account.addr);

        // Calculate expected assets using Yearn's internal formula: shares * freeFunds / totalSupply
        // where freeFunds = totalAssets - lockedProfit (after degradation)
        IYearnVaultFork vault = IYearnVaultFork(address(from));
        uint256 lockedFundsRatio = (block.timestamp - vault.lastReport()) * vault.lockedProfitDegradation();
        uint256 DEGRADATION_COEFFICIENT = 1e18;
        uint256 currentLockedProfit;
        if (lockedFundsRatio < DEGRADATION_COEFFICIENT) {
            currentLockedProfit =
                vault.lockedProfit() - (lockedFundsRatio * vault.lockedProfit() / DEGRADATION_COEFFICIENT);
        }
        uint256 freeFunds = vault.totalAssets() - currentLockedProfit;
        uint256 expectedAssets = shares * freeFunds / vault.totalSupply();

        // ------------------------------------------------------------

        // set the infinite allowance for permit2
        _utils_setInitialPermit2Allowance(address(from), account.addr);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory sig,) =
            _utils_generatePermit2Payload(address(from), address(router), shares, account.privateKey);

        _test_token_migrationPermit2(account.addr, shares, expectedAssets, permit, sig);
    }
}
