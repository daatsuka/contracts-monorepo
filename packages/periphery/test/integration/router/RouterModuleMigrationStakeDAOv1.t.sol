// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {ISignatureTransfer} from "@shared/test/permit2/Permit2TestLibrary.sol";
import {BaseRouterTest, RouterModules} from "test/integration/router/BaseRouterTest.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";

contract RouterModuleMigrationStakeDAOV1Fork is BaseRouterTest {
    function setUp() public override {
        vm.createSelectFork("mainnet", 23_684_453);
        super.setUp();
    }

    function test_fork_migratesTheTokenFromTheVaultToTheRewardVault() external {
        // random holder
        address account = 0xdED856Bbf36A3DcD070c40bB2C8D966Ec727C1a9;
        vm.label({account: account, newLabel: "account"});

        // save both vaults
        ISDVaultV1 from = ISDVaultV1(0x08d0Ce415bE57805209B41d438984ea0814910a8);
        vm.label({account: address(from), newLabel: "StakeDAOVaultV1"});
        address to = 0xC5F79C63715cc7F3d65818b6b7B585Eb5b00AA74;
        vm.label({account: to, newLabel: "StakeDAOVaultV2"});

        // save the asset used by the vault
        address asset = from.token();
        vm.label({account: asset, newLabel: "asset"});

        // get the balance of the gauge token
        IERC20 gauge = IERC20(from.liquidityGauge());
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
            RouterIdentifierMapping.MIGRATION_STAKEDAOV1,
            abi.encodeWithSelector(RouterModules.MigrationStakeDAOV1.migrate.selector, address(from), to, amount)
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataMigrationModule);

        // execute the calls as the router owner
        vm.expectEmit(true, true, true, true);
        emit IERC4626.Deposit(address(router), account, amount, amount);

        vm.prank(account);
        router.execute(calls);

        assertEq(gauge.balanceOf(account), 0);
        assertEq(gauge.balanceOf(router.getModule(RouterIdentifierMapping.MIGRATION_STAKEDAOV1)), 0);
    }

    function test_fork_migratesUsingPermit2() external {
        // generate from scratch a new account for the migration
        (address account, uint256 accountPrivateKey,,) = _createWallet("account");
        vm.label({account: account, newLabel: "account"});

        // save both vaults
        ISDVaultV1 from = ISDVaultV1(0x08d0Ce415bE57805209B41d438984ea0814910a8);
        vm.label({account: address(from), newLabel: "StakeDAOVaultV1"});
        address to = 0xC5F79C63715cc7F3d65818b6b7B585Eb5b00AA74;
        vm.label({account: to, newLabel: "StakeDAOVaultV2"});

        // store the asset used by the vault
        address asset = from.token();
        vm.label({account: asset, newLabel: "asset"});

        uint256 balance = 1_000 * IERC20Metadata(asset).decimals();
        deal(asset, account, balance);
        vm.startPrank(account);
        IERC20(asset).approve(address(from), balance);
        from.deposit(account, balance, false);
        vm.stopPrank();

        // get the balance of the gauge token
        IERC20 gauge = IERC20(from.liquidityGauge());
        assertNotEq(gauge.balanceOf(account), 0);
        uint256 amount = gauge.balanceOf(account);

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
            RouterIdentifierMapping.MIGRATION_STAKEDAOV1,
            abi.encodeWithSelector(RouterModules.MigrationStakeDAOV1.migrate.selector, address(from), to, amount)
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataMigrationModule);

        vm.expectEmit(true, true, true, true);
        emit IERC4626.Deposit(address(router), account, amount, amount);

        vm.prank(account);
        router.execute(calls);

        assertEq(gauge.balanceOf(account), 0);
        assertEq(gauge.balanceOf(router.getModule(RouterIdentifierMapping.MIGRATION_STAKEDAOV1)), 0);
    }
}

interface ISDVaultV1 {
    function token() external view returns (address);
    function liquidityGauge() external view returns (address);
    function deposit(address account, uint256 asset, bool claimRewards) external;
}
