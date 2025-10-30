// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {RouterModuleSDToken} from "src/router/modules/RouterModuleSDToken.sol";
import {ISignatureTransfer} from "@shared/test/permit2/Permit2TestLibrary.sol";
import {CurveLocker} from "@address-book/src/CurveEthereum.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";
import {IFeeDistributor} from "@interfaces/curve/IFeeDistributor.sol";
import {BaseRouterTest, RouterModules} from "test/integration/router/BaseRouterTest.sol";

contract RouterModuleSDTokenTestFork is BaseRouterTest {
    function setUp() public override {
        vm.createSelectFork("mainnet", 23_568_850);
        super.setUp();
    }

    ////////////////////////////////////////////////////////////////
    /// --- DEPOSIT (token -> sdToken)
    ///////////////////////////////////////////////////////////////

    function test_fork_deposit() external {
        // random holder
        address account = 0x77FB357f55BEf5a70d30663955F8C9f35794DF0E;
        vm.label({account: account, newLabel: "holder"});

        // CRV token
        address token = CurveLocker.TOKEN;
        vm.label({account: token, newLabel: "CRV"});

        uint256 balance = IERC20(token).balanceOf(account);
        uint256 amount = balance / 2;

        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account), 0);

        // Construct the data to call the deposit router module
        bytes memory dataERC20ManagerModule = _craftModuleCall(
            RouterIdentifierMapping.ERC20_MANAGER,
            abi.encodeWithSelector(
                RouterModules.ERC20Manager.transferFromApprove.selector,
                token,
                account,
                address(router),
                CurveLocker.DEPOSITOR,
                amount
            )
        );
        bytes memory dataSDTokenModule = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(RouterModules.SDToken.deposit.selector, CurveLocker.DEPOSITOR, amount)
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataSDTokenModule);

        vm.startPrank(account);
        IERC20(token).approve(address(router), amount);
        router.execute(calls);
        vm.stopPrank();

        assertEq(IERC20(token).balanceOf(account), balance - amount);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account), balance - amount);
    }

    function test_fork_depositPermit2() external {
        // generate from scratch a new account for the migration
        (address account, uint256 accountPrivateKey,,) = _createWallet("account");

        // Initialize account CRV balance
        address token = CurveLocker.TOKEN;
        vm.label({account: token, newLabel: "CRV"});
        uint256 amount = 1_000 * 10 ** IERC20Metadata(token).decimals();
        deal(CurveLocker.TOKEN, account, amount);

        // set the infinite allowance for permit2 and generate the payload
        _utils_setInitialPermit2Allowance(address(CurveLocker.TOKEN), account);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory signature,) =
            _utils_generatePermit2Payload(address(CurveLocker.TOKEN), address(router), amount, accountPrivateKey);

        // Construct the data to call the deposit router module
        bytes memory dataERC20ManagerModule = _craftModuleCall(
            RouterIdentifierMapping.ERC20_MANAGER,
            abi.encodeWithSelector(
                RouterModules.ERC20Manager.transferFromPermit2Approve.selector,
                token,
                account,
                address(router),
                CurveLocker.DEPOSITOR,
                amount,
                permit.nonce,
                permit.deadline,
                signature
            )
        );
        bytes memory dataSDTokenModule = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(RouterModules.SDToken.deposit.selector, CurveLocker.DEPOSITOR, amount)
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataSDTokenModule);

        vm.prank(account);
        router.execute(calls);

        assertEq(IERC20(token).balanceOf(account), 0);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account), amount);
    }

    ////////////////////////////////////////////////////////////////
    /// --- STAKE (sdToken ->  sdToken-gauge)
    ///////////////////////////////////////////////////////////////

    function test_fork_stake() external {
        // random holder
        address account = 0x21fe3c630E718044F2Da28D5d63DBA88b46E66e5;
        vm.label({account: account, newLabel: "holder"});

        // CRV token
        address token = CurveLocker.SDTOKEN;
        vm.label({account: token, newLabel: "sdCRV"});

        uint256 balance = IERC20(token).balanceOf(account);
        uint256 amount = balance / 2;
        address gauge = CurveLocker.GAUGE;
        assertEq(IERC20(gauge).balanceOf(account), 0);

        // Construct the data to call the deposit router module
        bytes memory dataERC20ManagerModule = _craftModuleCall(
            RouterIdentifierMapping.ERC20_MANAGER,
            abi.encodeWithSelector(
                RouterModules.ERC20Manager.transferFromApprove.selector, token, account, address(router), gauge, amount
            )
        );
        bytes memory dataSDTokenModule = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(RouterModules.SDToken.stake.selector, gauge, amount)
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataSDTokenModule);

        vm.startPrank(account);
        IERC20(token).approve(address(router), amount);
        router.execute(calls);
        vm.stopPrank();

        assertEq(IERC20(token).balanceOf(account), balance - amount);
        assertEq(IERC20(gauge).balanceOf(account), amount);
    }

    function test_fork_stakePermit2() external {
        // generate from scratch a new account for the migration
        (address account, uint256 accountPrivateKey,,) = _createWallet("account");

        // Initialize account sdCRV balance
        address token = CurveLocker.SDTOKEN;
        vm.label({account: token, newLabel: "sdCRV"});
        uint256 amount = 1_000 * 10 ** IERC20Metadata(token).decimals();
        deal(token, account, amount);

        // set the infinite allowance for permit2 and generate the payload
        _utils_setInitialPermit2Allowance(token, account);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory signature,) =
            _utils_generatePermit2Payload(token, address(router), amount, accountPrivateKey);

        // Construct the data to call the deposit router module
        address gauge = CurveLocker.GAUGE;
        bytes memory dataERC20ManagerModule = _craftModuleCall(
            RouterIdentifierMapping.ERC20_MANAGER,
            abi.encodeWithSelector(
                RouterModules.ERC20Manager.transferFromPermit2Approve.selector,
                token,
                account,
                address(router),
                gauge,
                amount,
                permit.nonce,
                permit.deadline,
                signature
            )
        );
        bytes memory dataSDTokenModule = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(RouterModules.SDToken.stake.selector, gauge, amount)
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataSDTokenModule);

        vm.prank(account);
        router.execute(calls);

        assertEq(IERC20(token).balanceOf(account), 0);
        assertEq(IERC20(gauge).balanceOf(account), amount);
    }

    ////////////////////////////////////////////////////////////////
    /// --- DEPOSIT & STAKE (token -> sdToken-gauge)
    ///////////////////////////////////////////////////////////////

    function test_fork_depositAndStake() external {
        // random holder
        address account = 0x77FB357f55BEf5a70d30663955F8C9f35794DF0E;
        vm.label({account: account, newLabel: "holder"});

        // CRV token
        address token = CurveLocker.TOKEN;
        vm.label({account: token, newLabel: "CRV"});

        uint256 balance = IERC20(token).balanceOf(account);
        uint256 amount = balance / 2;
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account), 0);

        // Construct the data to call the deposit router module
        bytes memory dataERC20ManagerModule = _craftModuleCall(
            RouterIdentifierMapping.ERC20_MANAGER,
            abi.encodeWithSelector(
                RouterModules.ERC20Manager.transferFromApprove.selector,
                token,
                account,
                address(router),
                CurveLocker.DEPOSITOR,
                amount
            )
        );
        bytes memory dataSDTokenModule = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(
                RouterModules.SDToken.depositAndStake.selector, CurveLocker.DEPOSITOR, CurveLocker.GAUGE, amount
            )
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataSDTokenModule);

        vm.startPrank(account);
        IERC20(token).approve(address(router), amount);
        router.execute(calls);
        vm.stopPrank();

        assertEq(IERC20(token).balanceOf(account), balance - amount);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account), 0);
        assertEq(IERC20(CurveLocker.GAUGE).balanceOf(account), amount);
    }

    function test_fork_depositAndStakePermit2() external {
        (address account, uint256 accountPrivateKey,,) = _createWallet("account");

        // Initialize account CRV balance
        address token = CurveLocker.TOKEN;
        vm.label({account: token, newLabel: "CRV"});
        uint256 amount = 1_000 * 10 ** IERC20Metadata(token).decimals();
        deal(CurveLocker.TOKEN, account, amount);

        // set the infinite allowance for permit2 and generate the payload
        _utils_setInitialPermit2Allowance(address(CurveLocker.TOKEN), account);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory signature,) =
            _utils_generatePermit2Payload(address(CurveLocker.TOKEN), address(router), amount, accountPrivateKey);

        // Construct the data to call the deposit router module
        bytes memory dataERC20ManagerModule = _craftModuleCall(
            RouterIdentifierMapping.ERC20_MANAGER,
            abi.encodeWithSelector(
                RouterModules.ERC20Manager.transferFromPermit2Approve.selector,
                token,
                account,
                address(router),
                CurveLocker.DEPOSITOR,
                amount,
                permit.nonce,
                permit.deadline,
                signature
            )
        );
        bytes memory dataSDTokenModule = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(
                RouterModules.SDToken.depositAndStake.selector, CurveLocker.DEPOSITOR, CurveLocker.GAUGE, amount
            )
        );
        bytes[] memory calls = _craftRouterCall(dataERC20ManagerModule, dataSDTokenModule);

        vm.prank(account);
        router.execute(calls);

        assertEq(IERC20(token).balanceOf(account), 0);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account), 0);
        assertEq(IERC20(CurveLocker.GAUGE).balanceOf(account), amount);
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM REWARDS
    ///////////////////////////////////////////////////////////////

    function test_fork_claim() external {
        // random holder
        address account = 0xb0e83C2D71A991017e0116d58c5765Abc57384af;
        vm.label({account: account, newLabel: "holder"});

        // sdCRV-gauge token
        address token = CurveLocker.GAUGE;
        vm.label({account: token, newLabel: "sdCRV-gauge"});

        uint256 rewardCount = ILiquidityGauge(CurveLocker.GAUGE).reward_count();
        assertGt(rewardCount, 0);

        uint256[] memory initialBalances = new uint256[](rewardCount);
        uint256[] memory rewardAmounts = new uint256[](rewardCount);

        for (uint256 i; i < rewardCount; i++) {
            address rewardToken = ILiquidityGauge(CurveLocker.GAUGE).reward_tokens(i);

            initialBalances[i] = IERC20(rewardToken).balanceOf(account);
            rewardAmounts[i] = ILiquidityGauge(CurveLocker.GAUGE).claimable_reward(account, rewardToken);
        }

        // Construct the data to call the claim router module
        bytes memory dataModule = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(RouterModules.SDToken.claim.selector, CurveLocker.GAUGE)
        );
        bytes[] memory calls = _craftRouterCall(dataModule);

        vm.prank(account);
        router.execute(calls);

        for (uint256 i; i < rewardCount; i++) {
            address rewardToken = ILiquidityGauge(CurveLocker.GAUGE).reward_tokens(i);
            assertEq(IERC20(rewardToken).balanceOf(account), initialBalances[i] + rewardAmounts[i]);
        }
    }

    function test_fork_claimFor() external {
        // random holder
        address account = 0xb0e83C2D71A991017e0116d58c5765Abc57384af;
        vm.label({account: account, newLabel: "holder"});

        // sdCRV-gauge token
        address token = CurveLocker.GAUGE;
        vm.label({account: token, newLabel: "sdCRV-gauge"});

        // Set the router as the Gauge claimer
        address gaugeAdmin = ILiquidityGauge(CurveLocker.GAUGE).admin();
        vm.prank(gaugeAdmin);
        ILiquidityGauge(CurveLocker.GAUGE).set_claimer(address(router));

        uint256 rewardCount = ILiquidityGauge(CurveLocker.GAUGE).reward_count();
        assertGt(rewardCount, 0);

        // Get the initial balances and the claimable rewards of the user
        uint256[][] memory balances = new uint256[][](rewardCount);
        for (uint256 i; i < rewardCount; i++) {
            address rewardToken = ILiquidityGauge(CurveLocker.GAUGE).reward_tokens(i);
            balances[i] = new uint256[](2);
            balances[i][0] = IERC20(rewardToken).balanceOf(account); // initial user balance
            balances[i][1] = ILiquidityGauge(CurveLocker.GAUGE).claimable_reward(account, rewardToken); // claimable user rewards
        }

        // Construct the data to call the claimFor router module
        bytes memory dataModule = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(RouterModules.SDToken.claimFor.selector, CurveLocker.GAUGE, account)
        );
        bytes[] memory calls = _craftRouterCall(dataModule);

        // Test when the caller is not the router owner
        vm.expectRevert(RouterModuleSDToken.NotAuthorized.selector);
        router.execute(calls);

        // Test when the caller is the router owner
        vm.startPrank(router.owner());
        router.execute(calls);
        vm.stopPrank();

        for (uint256 i; i < rewardCount; i++) {
            address rewardToken = ILiquidityGauge(CurveLocker.GAUGE).reward_tokens(i);
            assertEq(IERC20(rewardToken).balanceOf(address(router)), balances[i][1]); // claimed user's rewards
            assertEq(IERC20(rewardToken).balanceOf(account), balances[i][0]); // claimed nothing
        }
    }

    function test_fork_claimVeSDT() external {
        // random holder
        address account = 0x188B6264a706a55E59eFDaEBe0aB99d7ADF773C7;
        vm.label({account: account, newLabel: "holder"});

        // veSDTFeeDistributor and its associated token
        address veSDTFeeDistributor = 0x29f3dd38dB24d3935CF1bf841e6b2B461A3E5D92;
        vm.label({account: veSDTFeeDistributor, newLabel: "veSDTFeeDistributor"});
        address sdFRAX3CRV = IFeeDistributor(veSDTFeeDistributor).token();
        vm.label({account: sdFRAX3CRV, newLabel: "sdFRAX3CRV"});

        uint256 initialBalance = IERC20(sdFRAX3CRV).balanceOf(account);

        // Construct the data to call the claimFor router module
        bytes memory dataModule = _craftModuleCall(
            RouterIdentifierMapping.SD_TOKEN,
            abi.encodeWithSelector(RouterModules.SDToken.claimVeSDT.selector, veSDTFeeDistributor)
        );
        bytes[] memory calls = _craftRouterCall(dataModule);

        // Test when the caller is the router owner
        vm.startPrank(account);
        router.execute(calls);
        vm.stopPrank();

        assertGt(IERC20(sdFRAX3CRV).balanceOf(account), initialBalance);
    }
}
