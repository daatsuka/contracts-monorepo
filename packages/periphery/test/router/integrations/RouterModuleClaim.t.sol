// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {BaseRouterTest} from "test/router/integrations/BaseRouterTest.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {CurveProtocol, CurveStrategy} from "@address-book/src/CurveEthereum.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract RouterModuleClaimFork is BaseRouterTest {
    function setUp() public override {
        vm.createSelectFork("mainnet", 23_684_453);
        super.setUp();
    }

    function test_fork_claimMainRewards() external {
        // random holder
        address account = 0xcE7905d9BE7e83Bf531384C0CF8b8Db060c07385;
        vm.label({account: account, newLabel: "account"});
        address accountant = CurveStrategy.ACCOUNTANT;
        vm.label({account: address(accountant), newLabel: "accountant"});

        uint256 balance = IERC20(CurveProtocol.CRV).balanceOf(account);
        vm.label({account: address(CurveProtocol.CRV), newLabel: "CRV"});
        uint256 balanceRouter = IERC20(CurveProtocol.CRV).balanceOf(address(router));

        // Construct the data to call the deposit router module
        address[] memory gauges = new address[](1);
        gauges[0] = 0x156527deF9a2AB4F54C849575f23dC4BB439d9d9;
        bytes memory dataClaimModule = _craftModuleCall(
            RouterIdentifierMapping.CLAIM,
            abi.encodeWithSelector(bytes4(keccak256("claim(address[],bytes[],address)")), gauges, hex"", account)
        );
        bytes[] memory calls = _craftRouterCall(dataClaimModule);

        // migrate the tokens from the liquidity gauge to the reward vault
        _cheat_setProtocolControllerAllowance(
            CurveStrategy.PROTOCOL_CONTROLLER,
            address(accountant),
            address(router),
            bytes4(keccak256("claim(address[],address,bytes[],address)"))
        );

        vm.prank(account);
        router.execute(calls);

        // check that the tokens have been migrated
        assertGt(IERC20(CurveProtocol.CRV).balanceOf(account), balance);
        assertEq(IERC20(CurveProtocol.CRV).balanceOf(address(router)), balanceRouter);
    }
}
