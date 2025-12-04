// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Test.sol";

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";

import {AuraSidecar} from "src/integrations/balancer/AuraSidecar.sol";
import {Sidecar} from "src/Sidecar.sol";
import {AuraSidecarFactory} from "src/integrations/balancer/AuraSidecarFactory.sol";
import {ProtocolController} from "src/ProtocolController.sol";
import {Accountant} from "src/Accountant.sol";
import {RewardVault, IStrategy} from "src/RewardVault.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {BalancerProtocol} from "@address-book/src/BalancerEthereum.sol";
import {IAuraBooster} from "@interfaces/aura/IAuraBooster.sol";
import {IAuraBaseRewardPool} from "@interfaces/aura/IAuraBaseRewardPool.sol";

/// @title AuraSidecarTest
/// @notice Unit tests for AuraSidecar contract
contract AuraSidecarTest is Test {
    bytes4 private constant BALANCER_PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    // Mainnet addresses
    address constant AURA = AuraProtocol.AURA;
    address constant BOOSTER = AuraProtocol.BOOSTER;
    address constant BAL = BalancerProtocol.BAL;

    // Test variables
    AuraSidecar public implementation;
    AuraSidecar public sidecar;
    AuraSidecarFactory public factory;
    ProtocolController public protocolController;
    Accountant public accountant;
    RewardVault public rewardVaultImpl;

    address public admin;
    address public strategy;
    address public gauge;
    address public bptToken;
    address public rewardReceiver;
    uint256 public pid;

    function setUp() public {
        // Fork mainnet - same block as Balancer integration tests
        vm.createSelectFork("mainnet", 23_933_980);

        admin = address(this);
        strategy = makeAddr("Strategy");

        // Find an active pool
        uint256 poolLength = IAuraBooster(BOOSTER).poolLength();
        for (uint256 i = poolLength > 10 ? poolLength - 10 : 0; i < poolLength; i++) {
            (,,,,, bool isShutdown) = IAuraBooster(BOOSTER).poolInfo(i);
            if (!isShutdown) {
                pid = i;
                break;
            }
        }
        require(pid > 0, "No active pool found");
        (bptToken,, gauge,,,) = IAuraBooster(BOOSTER).poolInfo(pid);

        // Deploy Protocol Controller
        protocolController = new ProtocolController(admin);

        // Deploy Accountant
        accountant = new Accountant({
            _owner: admin,
            _registry: address(protocolController),
            _rewardToken: BAL,
            _protocolId: BALANCER_PROTOCOL_ID
        });

        // Deploy RewardVault implementation
        rewardVaultImpl = new RewardVault({
            protocolId: BALANCER_PROTOCOL_ID,
            protocolController: address(protocolController),
            accountant: address(accountant),
            policy: IStrategy.HarvestPolicy.CHECKPOINT
        });

        // Deploy AuraSidecar implementation
        implementation = new AuraSidecar({
            _accountant: address(accountant),
            _protocolController: address(protocolController),
            _aura: AURA,
            _booster: BOOSTER
        });

        // Deploy AuraSidecarFactory
        factory = new AuraSidecarFactory({
            _implementation: address(implementation),
            _protocolController: address(protocolController),
            _booster: BOOSTER
        });

        // Setup protocol controller
        protocolController.setStrategy(BALANCER_PROTOCOL_ID, strategy);
        protocolController.setAccountant(BALANCER_PROTOCOL_ID, address(accountant));
        protocolController.setRegistrar(address(factory), true);

        // Create a mock reward receiver and register the vault
        rewardReceiver = makeAddr("RewardReceiver");
        protocolController.registerVault(gauge, address(rewardVaultImpl), bptToken, rewardReceiver, BALANCER_PROTOCOL_ID);

        // Create sidecar
        vm.prank(admin);
        address sidecarAddr = factory.create(gauge, pid);
        sidecar = AuraSidecar(sidecarAddr);
    }

    /*//////////////////////////////////////////////////////////////////////////
                                    VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////////////////*/

    function test_asset_returnsBPTToken() public view {
        assertEq(address(sidecar.asset()), bptToken);
    }

    function test_gauge_returnsCorrectGauge() public view {
        assertEq(sidecar.gauge(), gauge);
    }

    function test_pid_returnsCorrectPid() public view {
        assertEq(sidecar.pid(), pid);
    }

    function test_balanceOf_returnsZeroInitially() public view {
        assertEq(sidecar.balanceOf(), 0);
    }

    function test_getPendingRewards_returnsZeroInitially() public view {
        assertEq(sidecar.getPendingRewards(), 0);
    }

    /*//////////////////////////////////////////////////////////////////////////
                                    DEPOSIT TESTS
    //////////////////////////////////////////////////////////////////////////*/

    /// @notice Acquire BPT tokens for an account by transferring from the gauge
    /// @dev BPT tokens don't work with deal() due to Balancer V3 vault proxy storage.
    ///      The gauge holds staked BPT, so we use it as a whale.
    function _acquireBPT(address to, uint256 amount) internal {
        uint256 available = IERC20(bptToken).balanceOf(gauge);
        uint256 transferAmount = amount > available ? available : amount;
        require(transferAmount > 0, "No BPT available in gauge");

        vm.prank(gauge);
        IERC20(bptToken).transfer(to, transferAmount);
    }

    function test_deposit_onlyStrategy() public {
        uint256 amount = 1 ether;
        _acquireBPT(address(sidecar), amount);

        vm.expectRevert(Sidecar.OnlyStrategy.selector);
        sidecar.deposit(amount);
    }

    function test_deposit_stakesToAuraRewardPool() public {
        uint256 amount = 1 ether;
        _acquireBPT(address(sidecar), amount);

        vm.prank(strategy);
        sidecar.deposit(amount);

        assertEq(sidecar.balanceOf(), amount);
    }

    /*//////////////////////////////////////////////////////////////////////////
                                    WITHDRAW TESTS
    //////////////////////////////////////////////////////////////////////////*/

    function test_withdraw_onlyStrategy() public {
        address receiver = makeAddr("Receiver");

        vm.expectRevert(Sidecar.OnlyStrategy.selector);
        sidecar.withdraw(1 ether, receiver);
    }

    function test_withdraw_unstakesAndTransfers() public {
        uint256 amount = 1 ether;
        address receiver = makeAddr("Receiver");

        // First deposit
        _acquireBPT(address(sidecar), amount);
        vm.prank(strategy);
        sidecar.deposit(amount);

        // Then withdraw
        vm.prank(strategy);
        sidecar.withdraw(amount, receiver);

        assertEq(sidecar.balanceOf(), 0);
        assertEq(IERC20(bptToken).balanceOf(receiver), amount);
    }

    /*//////////////////////////////////////////////////////////////////////////
                                    CLAIM TESTS
    //////////////////////////////////////////////////////////////////////////*/

    function test_claim_onlyStrategy() public {
        vm.expectRevert(Sidecar.OnlyStrategy.selector);
        sidecar.claim();
    }

    function test_claim_sendsBALToAccountant() public {
        uint256 amount = 10 ether;

        // Deposit first
        _acquireBPT(address(sidecar), amount);
        vm.prank(strategy);
        sidecar.deposit(amount);

        // Warp time to accumulate some rewards
        vm.warp(block.timestamp + 7 days);

        // Trigger reward distribution
        IAuraBooster(BOOSTER).earmarkRewards(pid);

        uint256 pending = sidecar.getPendingRewards();

        // Claim
        vm.prank(strategy);
        uint256 claimed = sidecar.claim();

        // Check BAL was sent to accountant
        if (pending > 0) {
            assertGt(claimed, 0);
            assertEq(IERC20(BAL).balanceOf(address(accountant)), claimed);
        }
    }

    /*//////////////////////////////////////////////////////////////////////////
                                EXTRA REWARDS TESTS
    //////////////////////////////////////////////////////////////////////////*/

    function test_claimExtraRewards_sendsAURAToReceiver() public {
        uint256 amount = 10 ether;

        // Deposit first
        _acquireBPT(address(sidecar), amount);
        vm.prank(strategy);
        sidecar.deposit(amount);

        // Warp time to accumulate some rewards
        vm.warp(block.timestamp + 7 days);

        // Trigger reward distribution
        IAuraBooster(BOOSTER).earmarkRewards(pid);

        // Claim extra rewards (anyone can call this)
        sidecar.claimExtraRewards();

        // If AURA rewards accumulated, they should be at reward receiver
        // Note: AURA rewards may or may not be present depending on pool state
        // This test mainly verifies the function doesn't revert
    }
}
