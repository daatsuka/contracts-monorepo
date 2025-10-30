// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {ISignatureTransfer} from "@shared/test/permit2/Permit2TestLibrary.sol";
import {BaseRouterTest, RouterModules} from "test/integration/router/BaseRouterTest.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {IRewardVault} from "@strategies/src/interfaces/IRewardVault.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {CurveStrategy} from "@address-book/src/CurveEthereum.sol";

contract RouterModuleDepositFork is BaseRouterTest {
    function setUp() public override {
        vm.createSelectFork("mainnet", 23_684_453);
        super.setUp();
    }

    function test_fork_deposit() external {
        // random holder
        address account = 0x84483314d2AD44Aa96839F048193CE9750AA66B0;
        vm.label({account: account, newLabel: "account"});

        IRewardVault rewardVault = IRewardVault(0xC5F79C63715cc7F3d65818b6b7B585Eb5b00AA74);
        vm.label({account: address(rewardVault), newLabel: "RewardVault"});
        IERC20 asset = IERC20(rewardVault.asset());
        vm.label({account: address(asset), newLabel: "asset"});

        // approve the balance of shares for the router
        uint256 amount = asset.balanceOf(account);
        vm.prank(account);
        asset.approve(address(rewardVault), amount);

        // Construct the data to call the deposit router module
        bytes memory dataMigrationModule = _craftModuleCall(
            RouterIdentifierMapping.DEPOSIT,
            abi.encodeWithSelector(
                bytes4(keccak256("deposit(address,address,uint256)")), address(rewardVault), account, amount
            )
        );
        bytes[] memory calls = _craftRouterCall(dataMigrationModule);

        // migrate the tokens from the liquidity gauge to the reward vault
        _cheat_setProtocolControllerAllowance(
            CurveStrategy.PROTOCOL_CONTROLLER,
            address(rewardVault),
            address(router),
            bytes4(keccak256("deposit(address,address,uint256,address)"))
        );

        vm.expectEmit(true, true, true, true);
        emit IERC4626.Deposit(address(router), account, amount, amount);

        vm.prank(account);
        router.execute(calls);

        // check that the tokens have been migrated
        assertEq(asset.balanceOf(account), 0);
        assertEq(asset.balanceOf(router.getModule(RouterIdentifierMapping.DEPOSIT)), 0);
        assertEq(IRewardVault(rewardVault).balanceOf(account), amount);
        assertEq(IRewardVault(rewardVault).balanceOf(router.getModule(RouterIdentifierMapping.DEPOSIT)), 0);
    }

    function test_fork_depositUsingPermit2() external {
        // generate from scratch a new account for the migration
        (address account, uint256 accountPrivateKey,,) = _createWallet("account");

        // store the liquidity gauge
        IRewardVault rewardVault = IRewardVault(0xC5F79C63715cc7F3d65818b6b7B585Eb5b00AA74);
        vm.label({account: address(rewardVault), newLabel: "RewardVault"});
        IERC20Metadata asset = IERC20Metadata(rewardVault.asset());
        vm.label({account: address(asset), newLabel: "asset"});

        // get some gauge tokens for the account to migrate
        uint256 amount = 1_000 * 10 ** asset.decimals();
        deal(address(asset), account, amount);
        assertNotEq(asset.balanceOf(account), 0);

        // set the infinite allowance for permit2
        _utils_setInitialPermit2Allowance(address(asset), account);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory signature,) =
            _utils_generatePermit2Payload(address(asset), address(router), amount, accountPrivateKey);

        // Construct the data to call the deposit router module
        bytes memory dataERC20ManagerModule = _craftModuleCall(
            RouterIdentifierMapping.ERC20_MANAGER,
            abi.encodeWithSelector(
                RouterModules.ERC20Manager.transferFromPermit2Approve.selector,
                address(asset),
                account,
                address(router),
                address(rewardVault),
                amount,
                permit.nonce,
                permit.deadline,
                signature
            )
        );
        // Construct the data to call the deposit router module
        bytes memory dataMigrationModule = _craftModuleCall(
            RouterIdentifierMapping.DEPOSIT,
            abi.encodeWithSelector(bytes4(keccak256("deposit(address,uint256)")), address(rewardVault), amount)
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataMigrationModule);

        vm.expectEmit(true, true, true, true);
        emit IERC4626.Deposit(address(router), account, amount, amount);

        vm.prank(account);
        router.execute(calls);

        // check that the tokens have been migrated
        assertEq(asset.balanceOf(account), 0);
        assertEq(asset.balanceOf(router.getModule(RouterIdentifierMapping.DEPOSIT)), 0);
        assertEq(IRewardVault(rewardVault).balanceOf(account), amount);
        assertEq(IRewardVault(rewardVault).balanceOf(router.getModule(RouterIdentifierMapping.DEPOSIT)), 0);
    }
}
