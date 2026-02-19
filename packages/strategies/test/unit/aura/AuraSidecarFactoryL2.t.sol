// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Test.sol";

import {AuraSidecarL2} from "src/integrations/balancer/L2/AuraSidecarL2.sol";
import {AuraSidecarFactoryL2} from "src/integrations/balancer/L2/AuraSidecarFactoryL2.sol";
import {SidecarFactory} from "src/SidecarFactory.sol";
import {ProtocolController} from "src/ProtocolController.sol";
import {Accountant} from "src/Accountant.sol";
import {RewardVault, IStrategy} from "src/RewardVault.sol";
import {AuraProtocol} from "@address-book/src/AuraArbitrum.sol";
import {IAuraBoosterLite} from "@interfaces/aura/IAuraBoosterLite.sol";

/// @title AuraSidecarFactoryL2Test
/// @notice Unit tests for AuraSidecarFactoryL2 contract on Arbitrum
contract AuraSidecarFactoryL2Test is Test {
    bytes4 private constant BALANCER_PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    // Arbitrum addresses
    address constant AURA = AuraProtocol.AURA;
    address constant BOOSTER = AuraProtocol.BOOSTER_LITE;

    // BAL on Arbitrum
    address constant BAL = 0x040d1EdC9569d4Bab2D15287Dc5A4F10F56a56B8;

    // Test variables
    AuraSidecarL2 public implementation;
    AuraSidecarFactoryL2 public factory;
    ProtocolController public protocolController;
    Accountant public accountant;
    RewardVault public rewardVaultImpl;

    address public admin;
    address public strategy;
    uint256 public activePid;

    function _findActivePid() internal view returns (uint256) {
        uint256 poolLength = IAuraBoosterLite(BOOSTER).poolLength();
        for (uint256 i = poolLength > 20 ? poolLength - 20 : 0; i < poolLength; i++) {
            (,,,,, bool isShutdown) = IAuraBoosterLite(BOOSTER).poolInfo(i);
            if (!isShutdown) {
                return i;
            }
        }
        revert("No active pool found");
    }

    function setUp() public {
        // Fork Arbitrum
        vm.createSelectFork("arbitrum");

        admin = address(this);
        strategy = makeAddr("Strategy");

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

        // Deploy AuraSidecarL2 implementation
        implementation = new AuraSidecarL2({
            _accountant: address(accountant),
            _protocolController: address(protocolController),
            _aura: AURA,
            _booster: BOOSTER
        });

        // Deploy AuraSidecarFactoryL2
        factory = new AuraSidecarFactoryL2({
            _implementation: address(implementation),
            _protocolController: address(protocolController),
            _booster: BOOSTER
        });

        // Setup protocol controller
        protocolController.setStrategy(BALANCER_PROTOCOL_ID, strategy);
        protocolController.setAccountant(BALANCER_PROTOCOL_ID, address(accountant));
        protocolController.setRegistrar(address(factory), true);

        // Find an active pool
        activePid = _findActivePid();
    }

    /*//////////////////////////////////////////////////////////////////////////
                                CREATE TESTS
    //////////////////////////////////////////////////////////////////////////*/

    function test_create_deploysCloneWithCorrectArgs() public {
        uint256 pid = activePid;
        (address bptToken,, address gauge, address baseRewardPool,,) = IAuraBoosterLite(BOOSTER).poolInfo(pid);

        // Register vault first
        address rewardReceiver = makeAddr("RewardReceiver");
        protocolController.registerVault(gauge, address(rewardVaultImpl), bptToken, rewardReceiver, BALANCER_PROTOCOL_ID);

        // Create sidecar
        address sidecarAddr = factory.create(gauge, pid);
        AuraSidecarL2 sidecar = AuraSidecarL2(sidecarAddr);

        // Verify clone args
        assertEq(address(sidecar.asset()), bptToken);
        assertEq(sidecar.gauge(), gauge);
        assertEq(address(sidecar.baseRewardPool()), baseRewardPool);
        assertEq(sidecar.pid(), pid);
    }

    function test_create_registersAllocationTarget() public {
        uint256 pid = activePid;
        (address bptToken,, address gauge,,,) = IAuraBoosterLite(BOOSTER).poolInfo(pid);

        // Register vault first
        address rewardReceiver = makeAddr("RewardReceiver");
        protocolController.registerVault(gauge, address(rewardVaultImpl), bptToken, rewardReceiver, BALANCER_PROTOCOL_ID);

        // Create sidecar
        address sidecarAddr = factory.create(gauge, pid);

        // Verify it's registered as a valid allocation target
        assertTrue(protocolController.isValidAllocationTarget(gauge, sidecarAddr));
    }

    function test_create_revertsIfPoolShutdown() public {
        // Try to find a shutdown pool
        uint256 poolLength = IAuraBoosterLite(BOOSTER).poolLength();
        uint256 shutdownPid;
        bool foundShutdown = false;

        for (uint256 i = 0; i < poolLength && i < 50; i++) {
            (,,,,, bool isShutdown) = IAuraBoosterLite(BOOSTER).poolInfo(i);
            if (isShutdown) {
                shutdownPid = i;
                foundShutdown = true;
                break;
            }
        }

        if (!foundShutdown) {
            // Skip test if no shutdown pool found
            return;
        }

        (address bptToken,, address gauge,,,) = IAuraBoosterLite(BOOSTER).poolInfo(shutdownPid);

        // Register vault first
        address rewardReceiver = makeAddr("RewardReceiver");
        protocolController.registerVault(gauge, address(rewardVaultImpl), bptToken, rewardReceiver, BALANCER_PROTOCOL_ID);

        // Should revert with PoolShutdown
        vm.expectRevert(AuraSidecarFactoryL2.PoolShutdown.selector);
        factory.create(gauge, shutdownPid);
    }

    function test_create_revertsIfGaugeMismatch() public {
        uint256 pid = activePid;
        address wrongGauge = makeAddr("WrongGauge");

        vm.expectRevert(SidecarFactory.InvalidGauge.selector);
        factory.create(wrongGauge, pid);
    }

    function test_create_revertsIfVaultNotDeployed() public {
        uint256 pid = activePid;
        (,, address gauge,,,) = IAuraBoosterLite(BOOSTER).poolInfo(pid);

        // Don't register vault - should revert
        vm.expectRevert(AuraSidecarFactoryL2.VaultNotDeployed.selector);
        factory.create(gauge, pid);
    }

    function test_create_revertsIfSidecarAlreadyDeployed() public {
        uint256 pid = activePid;
        (address bptToken,, address gauge,,,) = IAuraBoosterLite(BOOSTER).poolInfo(pid);

        // Register vault first
        address rewardReceiver = makeAddr("RewardReceiver");
        protocolController.registerVault(gauge, address(rewardVaultImpl), bptToken, rewardReceiver, BALANCER_PROTOCOL_ID);

        // Create sidecar once
        factory.create(gauge, pid);

        // Try to create again - should revert
        vm.expectRevert(SidecarFactory.SidecarAlreadyDeployed.selector);
        factory.create(gauge, pid);
    }

    /*//////////////////////////////////////////////////////////////////////////
                                VIEW FUNCTION TESTS
    //////////////////////////////////////////////////////////////////////////*/

    function test_getSidecar_returnsZeroIfNotCreated() public {
        address randomGauge = makeAddr("RandomGauge");
        assertEq(factory.getSidecar(randomGauge), address(0));
    }

    function test_getSidecar_returnsSidecarAfterCreation() public {
        uint256 pid = activePid;
        (address bptToken,, address gauge,,,) = IAuraBoosterLite(BOOSTER).poolInfo(pid);

        // Register vault first
        address rewardReceiver = makeAddr("RewardReceiver");
        protocolController.registerVault(gauge, address(rewardVaultImpl), bptToken, rewardReceiver, BALANCER_PROTOCOL_ID);

        // Create sidecar
        address sidecarAddr = factory.create(gauge, pid);

        // Verify getSidecar returns correct address
        assertEq(factory.getSidecar(gauge), sidecarAddr);
    }
}
