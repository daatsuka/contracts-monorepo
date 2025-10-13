// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Vm} from "forge-std/src/Vm.sol";
import {Test} from "forge-std/src/Test.sol";
import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {RouterModuleSDToken} from "src/router/modules/RouterModuleSDToken.sol";
import {CurveLocker} from "@address-book/src/CurveEthereum.sol";
import {Router} from "src/router/Router.sol";
import {DeployRouter} from "script/router/01_DeployRouter.s.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {Permit2TestLibrary, ISignatureTransfer} from "@shared/test/permit2/Permit2TestLibrary.sol";
import {ILiquidityGauge} from "@interfaces/curve/ILiquidityGauge.sol";

contract RouterModuleSDTokenTestFork is Test, DeployRouter, Permit2TestLibrary {
    Router internal router;

    function setUp() public {
        vm.createSelectFork("mainnet", 23_568_850);

        // deploy the router
        router = _run();
        vm.label({account: address(router), newLabel: "Router"});

        // deploy/set the tested module
        RouterModuleSDToken module = new RouterModuleSDToken();
        vm.prank(router.owner());
        router.setModule(RouterIdentifierMapping.SD_TOKEN, address(module));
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
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(bytes4(keccak256("deposit(address,uint256)")), CurveLocker.DEPOSITOR, amount)
        );
        bytes[] memory calls = new bytes[](1);
        calls[0] = dataModule;

        vm.startPrank(account);
        IERC20(token).approve(address(router), amount);
        router.execute(calls);
        vm.stopPrank();

        assertEq(IERC20(token).balanceOf(account), balance - amount);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account), balance - amount);
    }

    function test_fork_depositPermit2() external {
        // generate from scratch a new account for the migration
        Vm.Wallet memory account = vm.createWallet("account");
        vm.label({account: account.addr, newLabel: "account"});

        // Initialize account CRV balance
        address token = CurveLocker.TOKEN;
        vm.label({account: token, newLabel: "CRV"});
        uint256 amount = 1_000 * 10 ** IERC20Metadata(token).decimals();
        deal(CurveLocker.TOKEN, account.addr, amount);

        // set the infinite allowance for permit2 and generate the payload
        _utils_setInitialPermit2Allowance(address(CurveLocker.TOKEN), account.addr);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory signature,) =
            _utils_generatePermit2Payload(address(CurveLocker.TOKEN), address(router), amount, account.privateKey);

        // Construct the data to call the deposit router module
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(
                bytes4(keccak256("deposit(address,uint256,uint256,uint256,bytes)")),
                CurveLocker.DEPOSITOR,
                amount,
                permit.nonce,
                permit.deadline,
                signature
            )
        );
        bytes[] memory calls = new bytes[](1);
        calls[0] = dataModule;

        vm.prank(account.addr);
        router.execute(calls);

        assertEq(IERC20(token).balanceOf(account.addr), 0);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account.addr), amount);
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
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(bytes4(keccak256("stake(address,uint256)")), gauge, amount)
        );
        bytes[] memory calls = new bytes[](1);
        calls[0] = dataModule;

        vm.startPrank(account);
        IERC20(token).approve(address(router), amount);
        router.execute(calls);
        vm.stopPrank();

        assertEq(IERC20(token).balanceOf(account), balance - amount);
        assertEq(IERC20(gauge).balanceOf(account), amount);
    }

    function test_fork_stakePermit2() external {
        // generate from scratch a new account for the migration
        Vm.Wallet memory account = vm.createWallet("account");
        vm.label({account: account.addr, newLabel: "account"});

        // Initialize account sdCRV balance
        address token = CurveLocker.SDTOKEN;
        vm.label({account: token, newLabel: "sdCRV"});
        uint256 amount = 1_000 * 10 ** IERC20Metadata(token).decimals();
        deal(token, account.addr, amount);

        // set the infinite allowance for permit2 and generate the payload
        _utils_setInitialPermit2Allowance(token, account.addr);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory signature,) =
            _utils_generatePermit2Payload(token, address(router), amount, account.privateKey);

        // Construct the data to call the deposit router module
        address gauge = CurveLocker.GAUGE;
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(
                bytes4(keccak256("stake(address,uint256,uint256,uint256,bytes)")),
                gauge,
                amount,
                permit.nonce,
                permit.deadline,
                signature
            )
        );
        bytes[] memory calls = new bytes[](1);
        calls[0] = dataModule;

        vm.prank(account.addr);
        router.execute(calls);

        assertEq(IERC20(token).balanceOf(account.addr), 0);
        assertEq(IERC20(gauge).balanceOf(account.addr), amount);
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
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(
                bytes4(keccak256("depositAndStake(address,address,uint256)")),
                CurveLocker.DEPOSITOR,
                CurveLocker.GAUGE,
                amount
            )
        );
        bytes[] memory calls = new bytes[](1);
        calls[0] = dataModule;

        vm.startPrank(account);
        IERC20(token).approve(address(router), amount);
        router.execute(calls);
        vm.stopPrank();

        assertEq(IERC20(token).balanceOf(account), balance - amount);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account), 0);
        assertEq(IERC20(CurveLocker.GAUGE).balanceOf(account), amount);
    }

    function test_fork_depositAndStakePermit2() external {
        // generate from scratch a new account for the migration
        Vm.Wallet memory account = vm.createWallet("account");
        vm.label({account: account.addr, newLabel: "account"});

        // Initialize account CRV balance
        address token = CurveLocker.TOKEN;
        vm.label({account: token, newLabel: "CRV"});
        uint256 amount = 1_000 * 10 ** IERC20Metadata(token).decimals();
        deal(CurveLocker.TOKEN, account.addr, amount);

        // set the infinite allowance for permit2 and generate the payload
        _utils_setInitialPermit2Allowance(address(CurveLocker.TOKEN), account.addr);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory signature,) =
            _utils_generatePermit2Payload(address(CurveLocker.TOKEN), address(router), amount, account.privateKey);

        // Construct the data to call the deposit router module
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(
                bytes4(keccak256("depositAndStake(address,address,uint256,uint256,uint256,bytes)")),
                CurveLocker.DEPOSITOR,
                CurveLocker.GAUGE,
                amount,
                permit.nonce,
                permit.deadline,
                signature
            )
        );
        bytes[] memory calls = new bytes[](1);
        calls[0] = dataModule;

        vm.prank(account.addr);
        router.execute(calls);

        assertEq(IERC20(token).balanceOf(account.addr), 0);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account.addr), 0);
        assertEq(IERC20(CurveLocker.GAUGE).balanceOf(account.addr), amount);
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
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(bytes4(keccak256("claim(address)")), CurveLocker.GAUGE)
        );
        bytes[] memory calls = new bytes[](1);
        calls[0] = dataModule;

        vm.prank(account);
        router.execute(calls);

        for (uint256 i; i < rewardCount; i++) {
            address rewardToken = ILiquidityGauge(CurveLocker.GAUGE).reward_tokens(i);
            assertEq(IERC20(rewardToken).balanceOf(account), initialBalances[i] + rewardAmounts[i]);
        }
    }

    ////////////////////////////////////////////////////////////////
    /// --- WITHDRAW (sdToken-gauge -> sdToken)
    ///////////////////////////////////////////////////////////////

    function test_fork_withdraw() external {
        // random holder
        address account = 0xb0e83C2D71A991017e0116d58c5765Abc57384af;
        vm.label({account: account, newLabel: "holder"});

        // CRV token
        address token = CurveLocker.GAUGE;
        vm.label({account: token, newLabel: "sdCRV-gauge"});

        uint256 balance = IERC20(token).balanceOf(account);
        uint256 amount = balance / 2;
        uint256 initialSDTokenBalance = IERC20(CurveLocker.SDTOKEN).balanceOf(account);

        // Construct the data to call the deposit router module
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(bytes4(keccak256("withdraw(address,uint256)")), CurveLocker.GAUGE, amount)
        );
        bytes[] memory calls = new bytes[](1);
        calls[0] = dataModule;

        vm.startPrank(account);
        IERC20(token).approve(address(router), amount);
        router.execute(calls);
        vm.stopPrank();

        assertEq(IERC20(token).balanceOf(account), balance - amount);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account), initialSDTokenBalance + amount);
    }

    function test_fork_withdrawPermit2() external {
        // generate from scratch a new account for the migration
        Vm.Wallet memory account = vm.createWallet("account");
        vm.label({account: account.addr, newLabel: "account"});

        // Initialize account CRV balance
        address token = CurveLocker.GAUGE;
        vm.label({account: token, newLabel: "sdCRV-gauge"});
        uint256 amount = 1_000 * 10 ** IERC20Metadata(token).decimals();
        deal(token, account.addr, amount);

        // set the infinite allowance for permit2 and generate the payload
        _utils_setInitialPermit2Allowance(address(token), account.addr);
        (ISignatureTransfer.PermitTransferFrom memory permit, bytes memory signature,) =
            _utils_generatePermit2Payload(address(token), address(router), amount, account.privateKey);

        // Construct the data to call the deposit router module
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(
                bytes4(keccak256("withdraw(address,uint256,uint256,uint256,bytes)")),
                token,
                amount,
                permit.nonce,
                permit.deadline,
                signature
            )
        );
        bytes[] memory calls = new bytes[](1);
        calls[0] = dataModule;

        vm.prank(account.addr);
        router.execute(calls);

        assertEq(IERC20(token).balanceOf(account.addr), 0);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account.addr), amount);
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM & WITHDRAW (sdToken-gauge -> sdToken)
    ///////////////////////////////////////////////////////////////

    function test_fork_claimAndWithdraw() external {
        // random holder
        address account = 0xb0e83C2D71A991017e0116d58c5765Abc57384af;
        vm.label({account: account, newLabel: "holder"});

        // sdCRV-gauge token
        address token = CurveLocker.GAUGE;
        vm.label({account: token, newLabel: "sdCRV-gauge"});
        uint256 balance = IERC20(token).balanceOf(account);
        uint256 initialSDTokenBalance = IERC20(CurveLocker.SDTOKEN).balanceOf(account);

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
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(bytes4(keccak256("claimAndWithdraw(address,uint256)")), CurveLocker.GAUGE, balance)
        );
        bytes[] memory calls = new bytes[](1);
        calls[0] = dataModule;

        vm.startPrank(account);
        IERC20(token).approve(address(router), balance);
        router.execute(calls);
        vm.stopPrank();

        for (uint256 i; i < rewardCount; i++) {
            address rewardToken = ILiquidityGauge(CurveLocker.GAUGE).reward_tokens(i);
            assertEq(IERC20(rewardToken).balanceOf(account), initialBalances[i] + rewardAmounts[i]);
        }

        assertEq(IERC20(CurveLocker.GAUGE).balanceOf(account), 0);
        assertEq(IERC20(CurveLocker.SDTOKEN).balanceOf(account), initialSDTokenBalance + balance);
    }
}
