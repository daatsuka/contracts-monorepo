// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.28;

import {IERC20Metadata} from "@openzeppelin/contracts/interfaces/IERC20Metadata.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IStandardizedYield} from "@pendle/v2-sy/../interfaces/IStandardizedYield.sol";
import {CurveLocker, CurveProtocol} from "@address-book/src/CurveEthereum.sol";
import {SYASDCRVAdapter} from "src/integrations/curve/SYASDCRVAdapter.sol";
import {SYASDPENDLETest} from "test/fork/pendle/SYASDPENDLE.t.sol";
import {PendleERC4626WithAdapterSY} from "@pendle/v2-sy/StandardizedYield/implementations/Adapter/extensions/PendleERC4626WithAdapterSY.sol";
import {IDepositor} from "src/interfaces/IDepositor.sol";

interface IProxyAdmin {
    function owner() external view returns (address);
    function upgradeAndCall(
        address proxy,
        address implementation,
        bytes memory data
    ) external;
}

contract SYASDCRVAdapterTest is SYASDPENDLETest {
    IProxyAdmin internal constant PROXY_ADMIN =
        IProxyAdmin(0xA28c08f165116587D4F3E708743B4dEe155c5E64);
    address public constant ASDTOKEN = CurveLocker.ASDTOKEN;
    address public constant SDTOKEN = CurveLocker.SDTOKEN;

    function setUp() public override {
        super.setUp();

        vm.label(address(PROXY_ADMIN), "ProxyAdmin");
    }

    ///////////////////////////////////////////////////////////////
    // --- UTILS
    ///////////////////////////////////////////////////////////////

    function _setUpFork() internal override {
        vm.createSelectFork("mainnet", 23_124_262);
    }

    function _deploySY() internal override returns (IStandardizedYield _sy) {
        vm.startPrank(deployer);
        address adapter = address(new SYASDCRVAdapter());
        address syNewImplementation = address(
            new PendleERC4626WithAdapterSY(ASDTOKEN)
        );
        vm.stopPrank();

        _upgradeExistingProxy(CurveLocker.SYASDTOKEN, syNewImplementation);

        vm.startPrank(IProxyAdmin(CurveLocker.SYASDTOKEN).owner());
        PendleERC4626WithAdapterSY(payable(CurveLocker.SYASDTOKEN)).setAdapter(
            adapter
        );
        vm.stopPrank();

        _sy = IStandardizedYield(CurveLocker.SYASDTOKEN);
    }

    function _upgradeExistingProxy(
        address proxy,
        address newImplementation
    ) internal virtual {
        vm.startPrank(PROXY_ADMIN.owner());
        PROXY_ADMIN.upgradeAndCall(proxy, newImplementation, "");
        vm.stopPrank();
    }

    function _getExpectedSyReceived(
        address tokenIn,
        uint256 amountIn
    ) internal view override returns (uint256 expectedSYOut) {
        if (tokenIn == CurveLocker.TOKEN)
            expectedSYOut = sy.previewDeposit(tokenIn, amountIn);
        else return super._getExpectedSyReceived(tokenIn, amountIn);
    }

    function sdToken() public pure override returns (address) {
        return CurveLocker.SDTOKEN;
    }

    function asdToken() public pure override returns (address) {
        return CurveLocker.ASDTOKEN;
    }

    ///////////////////////////////////////////////////////////////
    // --- TESTS
    ///////////////////////////////////////////////////////////////

    function test_token_exchangeRate() public view override {
        // @dev: initial exchange rate on the block 23124262
        assertEq(sy.exchangeRate(), 1_671_991_618_610_903_539);
    }

    function test_metadata_getTokensIn() public view override {
        address[] memory tokens = sy.getTokensIn();
        // Take into account the extra CRV token supported by the adapter
        assertEq(tokens.length, 3);
        assertEq(tokens[0], CurveLocker.TOKEN);
        assertEq(tokens[1], SDTOKEN);
        assertEq(tokens[2], ASDTOKEN);
    }

    function test_deposit_incentiveToken() public {
        ///////////////////////////////////////////////////////////
        // 1. Create some incentive token in the depositor contract
        ///////////////////////////////////////////////////////////
        address directDepositor = makeAddr("directDepositor");
        uint256 amount = 100_000 *
            10 ** IERC20Metadata(CurveProtocol.CRV).decimals();
        deal(CurveProtocol.CRV, directDepositor, amount);

        vm.prank(directDepositor);
        IERC20(CurveProtocol.CRV).approve(CurveLocker.DEPOSITOR, amount);

        uint256 incentiveTokenBefore = IDepositor(CurveLocker.DEPOSITOR)
            .incentiveToken();

        vm.prank(directDepositor);
        IDepositor(CurveLocker.DEPOSITOR).deposit(
            amount,
            false,
            false,
            directDepositor
        );

        uint256 incentiveTokenAfter = IDepositor(CurveLocker.DEPOSITOR)
            .incentiveToken();
        assertGt(incentiveTokenAfter, incentiveTokenBefore);

        ///////////////////////////////////////////////////////////
        // 2. Deposit some PENDLE into SYASDPENDLE
        ///////////////////////////////////////////////////////////
        address user = makeAddr("user");
        deal(CurveProtocol.CRV, user, amount);

        // Simulate the result of depositing the expected sdPENDLE token to the SY contract
        uint256 expectedSharesOutWithIncentive = sy.previewDeposit(
            CurveLocker.SDTOKEN,
            amount + incentiveTokenAfter
        );

        vm.startPrank(user);
        IERC20(CurveProtocol.CRV).approve(address(sy), amount);
        uint256 sharesOut = sy.deposit(user, CurveProtocol.CRV, amount, 0);
        vm.stopPrank();

        assertEq(sharesOut, sy.balanceOf(user));
        assertEq(sharesOut, expectedSharesOutWithIncentive);
        assertEq(IDepositor(CurveLocker.DEPOSITOR).incentiveToken(), 0);
    }
}
