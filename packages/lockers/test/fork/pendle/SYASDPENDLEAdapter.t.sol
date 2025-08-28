// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.28;

import {IERC20Metadata} from "@openzeppelin/contracts/interfaces/IERC20Metadata.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IStandardizedYield} from "@pendle/v2-sy/../interfaces/IStandardizedYield.sol";
import {SYASDPENDLE} from "src/integrations/pendle/SYASDPENDLE.sol";
import {PendleLocker, PendleProtocol} from "@address-book/src/PendleEthereum.sol";
import {SYASDPENDLEAdapter} from "src/integrations/pendle/SYASDPENDLEAdapter.sol";
import {SYASDPENDLETest} from "test/fork/pendle/SYASDPENDLE.t.sol";
import {TransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {IDepositor} from "src/interfaces/IDepositor.sol";

interface IProxyAdmin {
    function owner() external view returns (address);
    function upgradeAndCall(
        address proxy,
        address implementation,
        bytes memory data
    ) external;
}

/// @notice This test is used to test the SYASPENDLEAdapter contract
contract SYASDPENDLEAdapterTest is SYASDPENDLETest {
    IProxyAdmin internal constant PROXY_ADMIN =
        IProxyAdmin(0xA28c08f165116587D4F3E708743B4dEe155c5E64);

    function setUp() public override {
        super.setUp();

        vm.label(address(PROXY_ADMIN), "ProxyAdmin");
    }

    ///////////////////////////////////////////////////////////////
    // --- UTILS
    ///////////////////////////////////////////////////////////////

    function _setUpFork() internal override {
        vm.createSelectFork("mainnet", 23_175_750);
    }

    function _deploySY() internal override returns (IStandardizedYield _sy) {
        vm.startPrank(deployer);

        address syImplementation = address(new SYASDPENDLE());
        address adapter = address(new SYASDPENDLEAdapter());
        bytes memory data = abi.encodeWithSelector(
            bytes4(keccak256("initialize(string,string,address)")),
            "", // name - unused
            "", // symbol - unused
            adapter
        );
        _sy = IStandardizedYield(
            address(
                new TransparentUpgradeableProxy(
                    syImplementation,
                    makeAddr("admin"),
                    data
                )
            )
        );
        vm.stopPrank();
    }

    function _getExpectedSyReceived(
        address tokenIn,
        uint256 amountIn
    ) internal view override returns (uint256 expectedSYOut) {
        if (tokenIn == PendleLocker.TOKEN)
            expectedSYOut = sy.previewDeposit(tokenIn, amountIn);
        else return super._getExpectedSyReceived(tokenIn, amountIn);
    }

    ///////////////////////////////////////////////////////////////
    // --- TESTS
    ///////////////////////////////////////////////////////////////

    function test_token_exchangeRate() public view override {
        // @dev: initial exchange rate on the block 23175750
        assertEq(sy.exchangeRate(), 106_5011_184_054_819_589);
    }

    function test_metadata_getTokensIn() public view override {
        address[] memory tokens = sy.getTokensIn();
        // Take into account the extra Pendle token supported by the adapter
        assertEq(tokens.length, 3);
        assertEq(tokens[0], PendleLocker.TOKEN);
        assertEq(tokens[1], PendleLocker.SDTOKEN);
        assertEq(tokens[2], PendleLocker.ASDTOKEN);
    }

    function test_deposit_incentiveToken() public {
        ///////////////////////////////////////////////////////////
        // 1. Create some incentive token in the depositor contract
        ///////////////////////////////////////////////////////////
        address directDepositor = makeAddr("directDepositor");
        uint256 amount = 100_000 *
            10 ** IERC20Metadata(PendleProtocol.PENDLE).decimals();
        deal(PendleProtocol.PENDLE, directDepositor, amount);

        vm.prank(directDepositor);
        IERC20(PendleProtocol.PENDLE).approve(PendleLocker.DEPOSITOR, amount);

        uint256 incentiveTokenBefore = IDepositor(PendleLocker.DEPOSITOR)
            .incentiveToken();

        vm.prank(directDepositor);
        IDepositor(PendleLocker.DEPOSITOR).deposit(
            amount,
            false,
            false,
            directDepositor
        );

        uint256 incentiveTokenAfter = IDepositor(PendleLocker.DEPOSITOR)
            .incentiveToken();
        assertGt(incentiveTokenAfter, incentiveTokenBefore);

        ///////////////////////////////////////////////////////////
        // 2. Deposit some PENDLE into SYASDPENDLE
        ///////////////////////////////////////////////////////////
        address user = makeAddr("user");
        deal(PendleProtocol.PENDLE, user, amount);

        // Simulate the result of depositing the expected sdPENDLE token to the SY contract
        uint256 expectedSharesOutWithIncentive = sy.previewDeposit(
            PendleLocker.SDTOKEN,
            amount + incentiveTokenAfter
        );

        vm.startPrank(user);
        IERC20(PendleProtocol.PENDLE).approve(address(sy), amount);
        uint256 sharesOut = sy.deposit(user, PendleProtocol.PENDLE, amount, 0);
        vm.stopPrank();

        assertEq(sharesOut, sy.balanceOf(user));
        assertEq(sharesOut, expectedSharesOutWithIncentive);
        assertEq(IDepositor(PendleLocker.DEPOSITOR).incentiveToken(), 0);
    }
}
