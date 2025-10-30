// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {ISignatureTransfer} from "@shared/test/permit2/Permit2TestLibrary.sol";
import {BaseRouterTest, RouterModules} from "test/integration/router/BaseRouterTest.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";
import {IRewardVault} from "@strategies/src/interfaces/IRewardVault.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";

contract RouterModuleMigrationCurveFork is BaseRouterTest {
    function setUp() public override {
        vm.createSelectFork("mainnet", 23_684_453);
        super.setUp();
    }

    function test_fork_migratesTheTokenFromTheLiquidityGaugeToTheRewardVault() external {
        // random holder
        address account = 0x826F5CcDB20044CaF36e31328652c4396bf01E65;
        vm.label({account: account, newLabel: "account"});

        // get the liquidity gauge and the associatedreward vault
        ILiquidityGauge gauge = ILiquidityGauge(0x4e6bB6B7447B7B2Aa268C16AB87F4Bb48BF57939);
        vm.label({account: address(gauge), newLabel: "CurveGauge"});
        IRewardVault rewardVault = IRewardVault(0xF980f195A93577DcCe48e91e98124D3B71C4a066);
        vm.label({account: address(rewardVault), newLabel: "RewardVault"});

        // get the asset used by the liquidity gauge
        address asset = gauge.lp_token();
        vm.label({account: asset, newLabel: "asset"});
        assertNotEq(gauge.balanceOf(account), 0);

        // approve the balance of shares for the router
        uint256 amount = gauge.balanceOf(account);
        vm.prank(account);
        gauge.approve(address(router), amount);

        // Construct the data to call the deposit router module
        bytes memory dataERC20ManagerModule = _craftModuleCall(
            RouterIdentifierMapping.ERC20_MANAGER,
            abi.encodeWithSelector(
                RouterModules.ERC20Manager.transferFrom.selector, address(gauge), account, address(router), amount
            )
        );
        bytes memory dataMigrationModule = _craftModuleCall(
            RouterIdentifierMapping.MIGRATION_CURVE,
            abi.encodeWithSelector(
                RouterModules.MigrationCurve.migrate.selector, address(gauge), address(rewardVault), amount
            )
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataMigrationModule);

        vm.expectEmit(true, true, true, true);
        emit IERC4626.Deposit(address(router), account, amount, amount);

        // migrate the tokens from the liquidity gauge to the reward vault
        vm.prank(account);
        router.execute(calls);

        // check that the tokens have been migrated
        assertEq(IERC20(asset).balanceOf(account), 0);
        assertEq(IERC20(asset).balanceOf(router.getModule(RouterIdentifierMapping.MIGRATION_CURVE)), 0);
    }

    function test_fork_migratesUsingPermit2() external {
        // generate from scratch a new account for the migration
        (address account, uint256 accountPrivateKey,,) = _createWallet("account");

        // store the liquidity gauge
        ILiquidityGauge gauge = ILiquidityGauge(0x4e6bB6B7447B7B2Aa268C16AB87F4Bb48BF57939);
        vm.label({account: address(gauge), newLabel: "CurveGauge"});
        IRewardVault rewardVault = IRewardVault(0xF980f195A93577DcCe48e91e98124D3B71C4a066);
        vm.label({account: address(rewardVault), newLabel: "RewardVault"});

        // get some gauge tokens for the account to migrate
        uint256 amount = 1_000 * IERC20Metadata(gauge.lp_token()).decimals();
        address asset = gauge.lp_token();
        deal(asset, account, amount);
        vm.startPrank(account);
        IERC20(asset).approve(address(gauge), amount);
        gauge.deposit(amount);
        vm.stopPrank();
        assertEq(gauge.balanceOf(account), amount);

        // store the asset used by the liquidity gauge
        vm.label({account: asset, newLabel: "asset"});
        assertNotEq(gauge.balanceOf(account), 0);

        // ------------------------------------------------------------

        // set the infinite allowance for permit2
        _utils_setInitialPermit2Allowance(address(gauge), account);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory signature,) =
            _utils_generatePermit2Payload(address(gauge), address(router), amount, accountPrivateKey);

        // Construct the data to call the deposit router module
        bytes memory dataERC20ManagerModule = _craftModuleCall(
            RouterIdentifierMapping.ERC20_MANAGER,
            abi.encodeWithSelector(
                RouterModules.ERC20Manager.transferFromPermit2.selector,
                address(gauge),
                account,
                address(router),
                amount,
                permit.nonce,
                permit.deadline,
                signature
            )
        );
        bytes memory dataMigrationModule = _craftModuleCall(
            RouterIdentifierMapping.MIGRATION_CURVE,
            abi.encodeWithSelector(
                RouterModules.MigrationCurve.migrate.selector, address(gauge), address(rewardVault), amount
            )
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataMigrationModule);

        vm.expectEmit(true, true, true, true);
        emit IERC4626.Deposit(address(router), account, amount, amount);

        vm.prank(account);
        router.execute(calls);

        assertEq(IERC20(asset).balanceOf(account), 0);
        assertEq(IERC20(asset).balanceOf(router.getModule(RouterIdentifierMapping.MIGRATION_CURVE)), 0);
    }
}
