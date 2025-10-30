// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {ISignatureTransfer} from "@shared/test/permit2/Permit2TestLibrary.sol";
import {BaseRouterTest, RouterModules} from "test/integration/router/BaseRouterTest.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {IRewardVault} from "@strategies/src/interfaces/IRewardVault.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";

contract RouterModuleWithdrawFork is BaseRouterTest {
    function setUp() public override {
        vm.createSelectFork("mainnet", 23_684_453);
        super.setUp();
    }

    function test_fork_withdraw() external {
        // random holder
        address account = 0x5bB2719f3282EC4EA21DC2D8d790c9eA6581F3D7;
        vm.label({account: account, newLabel: "account"});

        IRewardVault rewardVault = IRewardVault(0xC5F79C63715cc7F3d65818b6b7B585Eb5b00AA74);
        vm.label({account: address(rewardVault), newLabel: "RewardVault"});
        IERC20 asset = IERC20(rewardVault.asset());
        vm.label({account: address(asset), newLabel: "asset"});

        uint256 balanceBefore = asset.balanceOf(account);

        // approve the balance of shares for the router
        uint256 amount = IERC4626(rewardVault).balanceOf(account);
        vm.prank(account);
        IERC4626(rewardVault).approve(address(router), amount);

        // Construct the data to call the deposit router module
        bytes memory dataMigrationModule = _craftModuleCall(
            RouterIdentifierMapping.WITHDRAW,
            abi.encodeWithSelector(RouterModules.Withdraw.withdraw.selector, address(rewardVault), amount, account)
        );
        bytes[] memory calls = _craftRouterCall(dataMigrationModule);

        vm.expectEmit(true, true, true, true);
        emit IERC4626.Withdraw(address(router), account, account, amount, amount);

        vm.prank(account);
        router.execute(calls);

        // check that the tokens have been migrated
        assertGt(asset.balanceOf(account), balanceBefore);
        assertEq(asset.balanceOf(router.getModule(RouterIdentifierMapping.WITHDRAW)), 0);
        assertEq(IRewardVault(rewardVault).balanceOf(account), 0);
        assertEq(IRewardVault(rewardVault).balanceOf(router.getModule(RouterIdentifierMapping.WITHDRAW)), 0);
    }

    function test_fork_withdrawUsingPermit2() external {
        // generate from scratch a new account for the migration
        (address account, uint256 accountPrivateKey,,) = _createWallet("account");

        IRewardVault rewardVault = IRewardVault(0xC5F79C63715cc7F3d65818b6b7B585Eb5b00AA74);
        vm.label({account: address(rewardVault), newLabel: "RewardVault"});
        IERC20Metadata asset = IERC20Metadata(rewardVault.asset());
        vm.label({account: address(asset), newLabel: "asset"});

        // get some asset to withdraw from the reward vault
        uint256 amount = 1_000 * 10 ** asset.decimals();
        deal(address(asset), account, amount);
        uint256 balance = asset.balanceOf(account);
        assertEq(balance, amount);
        vm.startPrank(account);
        asset.approve(address(rewardVault), amount);
        rewardVault.deposit(amount, account);
        vm.stopPrank();
        assertEq(IRewardVault(rewardVault).balanceOf(account), amount);
        assertEq(asset.balanceOf(account), 0);

        // set the infinite allowance for permit2
        _utils_setInitialPermit2Allowance(address(rewardVault), account);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory signature,) =
            _utils_generatePermit2Payload(address(rewardVault), address(router), amount, accountPrivateKey);

        // Construct the data to call the deposit router module
        bytes memory dataERC20ManagerModule = _craftModuleCall(
            RouterIdentifierMapping.ERC20_MANAGER,
            abi.encodeWithSelector(
                RouterModules.ERC20Manager.transferFromPermit2.selector,
                address(rewardVault),
                account,
                address(router),
                amount,
                permit.nonce,
                permit.deadline,
                signature
            )
        );
        // Construct the data to call the deposit router module
        bytes memory dataMigrationModule = _craftModuleCall(
            RouterIdentifierMapping.WITHDRAW,
            abi.encodeWithSelector(RouterModules.Withdraw.withdrawPermit2.selector, address(rewardVault), amount)
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataMigrationModule);

        vm.expectEmit(true, true, true, true);
        emit IERC4626.Withdraw(address(router), account, address(router), amount, amount);

        vm.prank(account);
        router.execute(calls);

        // check that the tokens have been migrated
        assertEq(asset.balanceOf(account), balance);
        assertEq(asset.balanceOf(router.getModule(RouterIdentifierMapping.WITHDRAW)), 0);
        assertEq(IRewardVault(rewardVault).balanceOf(account), 0);
        assertEq(IRewardVault(rewardVault).balanceOf(router.getModule(RouterIdentifierMapping.WITHDRAW)), 0);
    }
}
