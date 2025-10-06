// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Vm} from "forge-std/src/Vm.sol";
import {Test} from "forge-std/src/Test.sol";
import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {ISignatureTransfer} from "@shared/test/permit2/Permit2TestLibrary.sol";
import {RouterModuleSDToken} from "src/router/modules/RouterModuleSDToken.sol";
import {CurveLocker} from "@address-book/src/CurveEthereum.sol";
import {Router} from "src/router/Router.sol";
import {DeployRouter} from "script/router/01_DeployRouter.s.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";

// TODO:
/// @notice Extends the unit test with integration tests for the forked mainnet parameters
contract RouterModuleSDTokenTestFork is Test, DeployRouter {
    Router internal router;

    function setUp() public {
        vm.createSelectFork("mainnet", 22_275_265);

        // deploy the router
        router = _run();
        vm.label({account: address(router), newLabel: "Router"});

        // deploy/set the tested module
        RouterModuleSDToken module = new RouterModuleSDToken();
        vm.prank(router.owner());
        router.setModule(RouterIdentifierMapping.SD_TOKEN, address(module));
    }

    function skip_test_fork_deposit() external {
        // random holder
        address account = 0x77FB357f55BEf5a70d30663955F8C9f35794DF0E;
        vm.label({account: account, newLabel: "holder"});

        // CRV token
        address token = CurveLocker.TOKEN;
        vm.label({account: token, newLabel: "CRV"});

        uint256 balance = IERC20(token).balanceOf(account);
        uint256 amount = balance / 2;

        // router.deposit(CurveLocker.DEPOSITOR, amount);

        // Construct the data to call the deposit router module
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(
                bytes4(keccak256("deposit(address,uint256)")),
                CurveLocker.DEPOSITOR,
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
    }

    function skip_test_fork_depositPermit2() external {
        // random holder
        address account = 0x77FB357f55BEf5a70d30663955F8C9f35794DF0E;
        vm.label({account: account, newLabel: "holder"});

        // CRV token
        address token = CurveLocker.TOKEN;
        vm.label({account: token, newLabel: "CRV"});

        uint256 balance = IERC20(token).balanceOf(account);
        uint256 amount = balance / 2;

        // router.deposit(CurveLocker.DEPOSITOR, amount);

        // Construct the data to call the deposit router module
        bytes memory dataModule = bytes.concat(
            bytes1(RouterIdentifierMapping.SD_TOKEN),
            abi.encodeWithSelector(
                bytes4(keccak256("deposit(address,uint256)")),
                CurveLocker.DEPOSITOR,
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
    }
}
