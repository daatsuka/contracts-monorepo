// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {ERC20} from "solady/src/tokens/ERC20.sol";

import {ISdToken} from "src/interfaces/ISdToken.sol";
import {DepositorBase} from "src/DepositorBase.sol";
import {ILiquidityGauge} from "src/interfaces/ILiquidityGauge.sol";

import {CommonBase} from "test/common/CommonBase.sol";

abstract contract BaseDepositorTest is CommonBase, Test {
    uint256 internal blockNumber;
    string internal chain;

    constructor(
        uint256 _blockNumber,
        string memory _chain,
        address _locker,
        address _token,
        address _sdToken,
        address _veToken,
        address _liquidityGauge
    ) {
        blockNumber = _blockNumber;
        chain = _chain;
        locker = _locker;

        sdToken = _sdToken;
        veToken = _veToken;
        liquidityGauge = ILiquidityGauge(_liquidityGauge);

        token = _token;

        vm.label(locker, "locker");
        vm.label(token, "token");
        vm.label(sdToken, "sdToken");
        vm.label(veToken, "veToken");
        vm.label(address(liquidityGauge), "liquidityGauge");
    }

    function setUp() public virtual {
        uint256 forkId = vm.createFork(vm.rpcUrl(chain), blockNumber);
        vm.selectFork(forkId);

        /// Deploy DepositorBase Contract.
        depositor = DepositorBase(_deployDepositor());

        address operator = ISdToken(sdToken).operator();

        vm.prank(operator);
        ISdToken(sdToken).setOperator(address(depositor));

        vm.label(address(depositor), "depositor");
    }

    function _deployDepositor() internal virtual returns (address depositor) {}

    function test_setup() public view virtual {
        assertEq(depositor.governance(), address(this));
        assertEq(depositor.futureGovernance(), address(0));
        assertEq(depositor.locker(), locker);
        assertEq(depositor.token(), token);
        assertEq(depositor.minter(), sdToken);
    }
}
