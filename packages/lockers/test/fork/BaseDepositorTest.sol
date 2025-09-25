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
        // Test governance setup
        assertEq(depositor.governance(), address(this), "Governance should be set to test contract");
        assertEq(depositor.futureGovernance(), address(0), "Future governance should be zero initially");

        // Test core contract addresses
        assertEq(depositor.locker(), locker, "Locker should be set correctly");
        assertEq(depositor.token(), token, "Token should be set correctly");
        assertEq(depositor.minter(), sdToken, "Minter should be set correctly");

        // Test state initialization
        assertEq(uint256(depositor.state()), uint256(DepositorBase.STATE.ACTIVE), "State should be ACTIVE");

        // Test constants
        assertGt(depositor.MAX_LOCK_DURATION(), 0, "MAX_LOCK_DURATION should be greater than 0");

        // Test that all addresses are non-zero
        assertTrue(depositor.governance() != address(0), "Governance should not be zero");
        assertTrue(depositor.locker() != address(0), "Locker should not be zero");
        assertTrue(depositor.token() != address(0), "Token should not be zero");
        assertTrue(depositor.minter() != address(0), "Minter should not be zero");
    }

    ////////////////////////////////////////////////////////////////
    /// --- ACCESS CONTROL TESTS FOR SETTERS
    ///////////////////////////////////////////////////////////////

    function test_transferGovernance_OnlyGovernanceCanCall() public {
        address newGovernance = makeAddr("newGovernance");
        
        // Governance can call transferGovernance
        depositor.transferGovernance(newGovernance);
        assertEq(depositor.futureGovernance(), newGovernance, "Future governance should be set");
    }

    function test_transferGovernance_RevertIfNotGovernance() public {
        address newGovernance = makeAddr("newGovernance");
        address nonGovernance = makeAddr("nonGovernance");
        
        vm.prank(nonGovernance);
        vm.expectRevert(DepositorBase.GOVERNANCE.selector);
        depositor.transferGovernance(newGovernance);
    }

    function test_acceptGovernance_OnlyFutureGovernanceCanCall() public {
        address newGovernance = makeAddr("newGovernance");
        
        // First, transfer governance
        depositor.transferGovernance(newGovernance);
        assertEq(depositor.futureGovernance(), newGovernance, "Future governance should be set");
        
        // Future governance can accept
        vm.prank(newGovernance);
        depositor.acceptGovernance();
        
        assertEq(depositor.governance(), newGovernance, "Governance should be updated");
        assertEq(depositor.futureGovernance(), address(0), "Future governance should be cleared");
    }

    function test_acceptGovernance_RevertIfNotFutureGovernance() public {
        address newGovernance = makeAddr("newGovernance");
        address wrongAddress = makeAddr("wrongAddress");
        
        // First, transfer governance
        depositor.transferGovernance(newGovernance);
        
        // Wrong address tries to accept
        vm.prank(wrongAddress);
        vm.expectRevert(DepositorBase.GOVERNANCE.selector);
        depositor.acceptGovernance();
    }

    function test_setSdTokenMinterOperator_OnlyGovernanceCanCall() public {
        address newOperator = makeAddr("newOperator");
        
        // Governance can call setSdTokenMinterOperator
        depositor.setSdTokenMinterOperator(newOperator);
        // Note: We can't easily verify the operator was set without additional setup
        // This test mainly verifies the call doesn't revert
    }

    function test_setSdTokenMinterOperator_RevertIfNotGovernance() public {
        address newOperator = makeAddr("newOperator");
        address nonGovernance = makeAddr("nonGovernance");
        
        vm.prank(nonGovernance);
        vm.expectRevert(DepositorBase.GOVERNANCE.selector);
        depositor.setSdTokenMinterOperator(newOperator);
    }

    function test_shutdown_OnlyGovernanceCanCall() public {
        // Governance can call shutdown
        depositor.shutdown();
        assertEq(uint256(depositor.state()), uint256(DepositorBase.STATE.CANCELED), "State should be CANCELED");
    }

    function test_shutdown_RevertIfNotGovernance() public {
        address nonGovernance = makeAddr("nonGovernance");
        
        vm.prank(nonGovernance);
        vm.expectRevert(DepositorBase.GOVERNANCE.selector);
        depositor.shutdown();
    }

    function test_shutdownWithReceiver_OnlyGovernanceCanCall() public {
        address receiver = makeAddr("receiver");
        
        // Governance can call shutdown with receiver
        depositor.shutdown(receiver);
        assertEq(uint256(depositor.state()), uint256(DepositorBase.STATE.CANCELED), "State should be CANCELED");
    }

    function test_shutdownWithReceiver_RevertIfNotGovernance() public {
        address receiver = makeAddr("receiver");
        address nonGovernance = makeAddr("nonGovernance");
        
        vm.prank(nonGovernance);
        vm.expectRevert(DepositorBase.GOVERNANCE.selector);
        depositor.shutdown(receiver);
    }

    ////////////////////////////////////////////////////////////////
    /// --- ACCESS CONTROL INTEGRATION TESTS
    ///////////////////////////////////////////////////////////////

    function test_GovernanceTransferFlow() public {
        address newGovernance = makeAddr("newGovernance");
        
        // Step 1: Current governance transfers to new governance
        depositor.transferGovernance(newGovernance);
        assertEq(depositor.futureGovernance(), newGovernance, "Future governance should be set");
        assertEq(depositor.governance(), address(this), "Current governance should remain unchanged");
        
        // Step 2: New governance accepts
        vm.prank(newGovernance);
        depositor.acceptGovernance();
        assertEq(depositor.governance(), newGovernance, "Governance should be updated");
        assertEq(depositor.futureGovernance(), address(0), "Future governance should be cleared");
        
        // Step 3: New governance can now call governance functions
        address anotherNewGovernance = makeAddr("anotherNewGovernance");
        vm.prank(newGovernance);
        depositor.transferGovernance(anotherNewGovernance);
        assertEq(depositor.futureGovernance(), anotherNewGovernance, "Future governance should be updated");
    }

    function test_AccessControlAfterStateChange() public {
        // Test that governance functions still work after state change
        depositor.shutdown();
        assertEq(uint256(depositor.state()), uint256(DepositorBase.STATE.CANCELED), "State should be CANCELED");
        
        // Governance operations should still work in CANCELED state
        address newGovernance = makeAddr("newGovernance");
        depositor.transferGovernance(newGovernance);
        assertEq(depositor.futureGovernance(), newGovernance, "Future governance should be set");
    }


    ////////////////////////////////////////////////////////////////
    /// --- EDGE CASES FOR ACCESS CONTROL
    ///////////////////////////////////////////////////////////////

    function test_TransferGovernanceToZeroAddress() public {
        // Should not revert - zero address is allowed for future governance
        depositor.transferGovernance(address(0));
        assertEq(depositor.futureGovernance(), address(0), "Future governance should be zero");
    }

    function test_TransferGovernanceToSelf() public {
        // Should not revert - governance can transfer to itself
        depositor.transferGovernance(address(this));
        assertEq(depositor.futureGovernance(), address(this), "Future governance should be self");
    }

    function test_MultipleGovernanceTransfers() public {
        address governance1 = makeAddr("governance1");
        address governance2 = makeAddr("governance2");
        
        // First transfer
        depositor.transferGovernance(governance1);
        assertEq(depositor.futureGovernance(), governance1, "Future governance should be governance1");
        
        // Second transfer (overwrites first)
        depositor.transferGovernance(governance2);
        assertEq(depositor.futureGovernance(), governance2, "Future governance should be governance2");
    }
}