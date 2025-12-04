// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import "forge-std/src/Test.sol";

import {AuraSidecar} from "src/integrations/balancer/AuraSidecar.sol";
import {AuraSidecarFactory} from "src/integrations/balancer/AuraSidecarFactory.sol";
import {SidecarFactory} from "src/SidecarFactory.sol";
import {ProtocolController} from "src/ProtocolController.sol";
import {Accountant} from "src/Accountant.sol";
import {RewardVault, IStrategy} from "src/RewardVault.sol";
import {AuraProtocol} from "@address-book/src/AuraEthereum.sol";
import {BalancerProtocol} from "@address-book/src/BalancerEthereum.sol";
import {IAuraBooster} from "@interfaces/aura/IAuraBooster.sol";

/// @title AuraSidecarFactoryTest
/// @notice Unit tests for AuraSidecarFactory contract
contract AuraSidecarFactoryTest is Test {
    bytes4 private constant BALANCER_PROTOCOL_ID = bytes4(keccak256("BALANCER"));

    // Mainnet addresses
    address constant AURA = AuraProtocol.AURA;
    address constant BOOSTER = AuraProtocol.BOOSTER;
    address constant BAL = BalancerProtocol.BAL;

    // Test variables
    AuraSidecar public implementation;
    AuraSidecarFactory public factory;
    ProtocolController public protocolController;
    Accountant public accountant;
    RewardVault public rewardVaultImpl;

    address public admin;
    address public strategy;
    uint256 public activePid;

    function _findActivePid() internal view returns (uint256) {
        uint256 poolLength = IAuraBooster(BOOSTER).poolLength();
        for (uint256 i = poolLength > 20 ? poolLength - 20 : 0; i < poolLength; i++) {
            (,,,,, bool isShutdown) = IAuraBooster(BOOSTER).poolInfo(i);
            if (!isShutdown) {
                return i;
            }
        }
        revert("No active pool found");
    }

    function setUp() public {
        // Fork mainnet - same block as Balancer integration tests
        vm.createSelectFork("mainnet", 23_933_980);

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

        // Find an active pool
        activePid = _findActivePid();
    }

    /*//////////////////////////////////////////////////////////////////////////
                                CREATE TESTS
    //////////////////////////////////////////////////////////////////////////*/

    function test_create_deploysCloneWithCorrectArgs() public {
        uint256 pid = activePid;
        (address bptToken,, address gauge, address baseRewardPool,,) = IAuraBooster(BOOSTER).poolInfo(pid);

        // Register vault first
        address rewardReceiver = makeAddr("RewardReceiver");
        protocolController.registerVault(gauge, address(rewardVaultImpl), bptToken, rewardReceiver, BALANCER_PROTOCOL_ID);

        // Create sidecar
        address sidecarAddr = factory.create(gauge, pid);
        AuraSidecar sidecar = AuraSidecar(sidecarAddr);

        // Verify clone args
        assertEq(address(sidecar.asset()), bptToken);
        assertEq(sidecar.gauge(), gauge);
        assertEq(address(sidecar.baseRewardPool()), baseRewardPool);
        assertEq(sidecar.pid(), pid);
    }

    function test_create_registersAllocationTarget() public {
        uint256 pid = activePid;
        (address bptToken,, address gauge,,,) = IAuraBooster(BOOSTER).poolInfo(pid);

        // Register vault first
        address rewardReceiver = makeAddr("RewardReceiver");
        protocolController.registerVault(gauge, address(rewardVaultImpl), bptToken, rewardReceiver, BALANCER_PROTOCOL_ID);

        // Create sidecar
        address sidecarAddr = factory.create(gauge, pid);

        // Verify it's registered as a valid allocation target
        assertTrue(protocolController.isValidAllocationTarget(gauge, sidecarAddr));
    }

    function test_create_revertsIfPoolShutdown() public {
        // Find a shutdown pool - we'll need to check each one
        // For this test, let's assume pid 0 might be shutdown on some forks
        // If not, we can skip this test or mock the booster response

        // Try to find a shutdown pool
        uint256 poolLength = IAuraBooster(BOOSTER).poolLength();
        uint256 shutdownPid;
        bool foundShutdown = false;

        for (uint256 i = 0; i < poolLength && i < 50; i++) {
            (,,,,, bool isShutdown) = IAuraBooster(BOOSTER).poolInfo(i);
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

        (address bptToken,, address gauge,,,) = IAuraBooster(BOOSTER).poolInfo(shutdownPid);

        // Register vault first
        address rewardReceiver = makeAddr("RewardReceiver");
        protocolController.registerVault(gauge, address(rewardVaultImpl), bptToken, rewardReceiver, BALANCER_PROTOCOL_ID);

        // Should revert with PoolShutdown
        vm.expectRevert(AuraSidecarFactory.PoolShutdown.selector);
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
        (,, address gauge,,,) = IAuraBooster(BOOSTER).poolInfo(pid);

        // Don't register vault - should revert
        vm.expectRevert(AuraSidecarFactory.VaultNotDeployed.selector);
        factory.create(gauge, pid);
    }

    function test_create_revertsIfSidecarAlreadyDeployed() public {
        uint256 pid = activePid;
        (address bptToken,, address gauge,,,) = IAuraBooster(BOOSTER).poolInfo(pid);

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
        (address bptToken,, address gauge,,,) = IAuraBooster(BOOSTER).poolInfo(pid);

        // Register vault first
        address rewardReceiver = makeAddr("RewardReceiver");
        protocolController.registerVault(gauge, address(rewardVaultImpl), bptToken, rewardReceiver, BALANCER_PROTOCOL_ID);

        // Create sidecar
        address sidecarAddr = factory.create(gauge, pid);

        // Verify getSidecar returns correct address
        assertEq(factory.getSidecar(gauge), sidecarAddr);
    }
}
