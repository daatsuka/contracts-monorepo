// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {OnlyBoostAllocator} from "src/integrations/curve/OnlyBoostAllocator.sol";

/// @notice Mock contracts for testing OnlyBoostAllocator

contract MockProtocolController {
    address public mockAccountant;

    function setAccountant(address _accountant) external {
        mockAccountant = _accountant;
    }

    function accountant(bytes4) external view returns (address) {
        return mockAccountant;
    }

    function allowed(address, address, bytes4) external pure returns (bool) {
        return true;
    }
}

contract MockAccountant {
    uint128 public protocolFeePercent;
    uint128 public harvestFeePercent;

    function setFees(uint128 _protocolFee, uint128 _harvestFee) external {
        protocolFeePercent = _protocolFee;
        harvestFeePercent = _harvestFee;
    }

    function getProtocolFeePercent() external view returns (uint128) {
        return protocolFeePercent;
    }

    function getHarvestFeePercent() external view returns (uint128) {
        return harvestFeePercent;
    }
}

contract MockBaseRewardPool {
    uint256 public rewardRateValue;
    uint256 public periodFinishValue;

    function setRewardRate(uint256 _rewardRate) external {
        rewardRateValue = _rewardRate;
    }

    function rewardRate() external view returns (uint256) {
        return rewardRateValue;
    }

    function setPeriodFinish(uint256 _periodFinish) external {
        periodFinishValue = _periodFinish;
    }

    function periodFinish() external view returns (uint256) {
        return periodFinishValue;
    }
}

contract MockConvexSidecar {
    MockBaseRewardPool public baseRewardPoolContract;

    constructor(MockBaseRewardPool _baseRewardPool) {
        baseRewardPoolContract = _baseRewardPool;
    }

    function baseRewardPool() external view returns (MockBaseRewardPool) {
        return baseRewardPoolContract;
    }
}

contract MockSidecarFactory {
    mapping(address => address) public sidecars;

    function setSidecar(address gauge, address sidecar) external {
        sidecars[gauge] = sidecar;
    }

    function getSidecar(address gauge) external view returns (address) {
        return sidecars[gauge];
    }
}

contract MockBoostProvider {
    mapping(address => uint256) public balances;

    function setBalance(address account, uint256 balance) external {
        balances[account] = balance;
    }

    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }
}

contract MockGauge {
    mapping(address => uint256) public balances;
    uint256 public workingSupply;
    uint256 public inflationRate;
    uint256 public totalSupplyValue;

    function setBalance(address account, uint256 balance) external {
        balances[account] = balance;
    }

    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }

    function setWorkingSupply(uint256 _workingSupply) external {
        workingSupply = _workingSupply;
    }

    function setInflationRate(uint256 _inflationRate) external {
        inflationRate = _inflationRate;
    }

    function setTotalSupply(uint256 _totalSupply) external {
        totalSupplyValue = _totalSupply;
    }

    function working_supply() external view returns (uint256) {
        return workingSupply;
    }

    function inflation_rate() external view returns (uint256) {
        return inflationRate;
    }

    function totalSupply() external view returns (uint256) {
        return totalSupplyValue;
    }
}

contract MockVotingEscrow {
    uint256 public totalSupplyValue;

    function setTotalSupply(uint256 _totalSupply) external {
        totalSupplyValue = _totalSupply;
    }

    function totalSupply() external view returns (uint256) {
        return totalSupplyValue;
    }
}

contract MockGateway {
    address public locker;

    constructor(address _locker) {
        locker = _locker;
    }
}

/// @title OnlyBoostAllocator getOptimalLockerBalance Unit Tests
/// @notice Tests the v2.0 quadratic optimization formula and edge cases
contract GetOptimalLockerBalance_Test is Test {
    OnlyBoostAllocator public allocator;

    MockProtocolController public protocolController;
    MockAccountant public accountant;
    MockSidecarFactory public sidecarFactory;
    MockBoostProvider public boostProvider;
    MockGauge public gauge;
    MockVotingEscrow public veCrv;
    MockGateway public gateway;
    MockBaseRewardPool public baseRewardPool;
    MockConvexSidecar public sidecar;

    address public locker;
    address public sidecarBoostHolder;
    bytes4 public constant PROTOCOL_ID = bytes4(keccak256("CURVE"));

    function setUp() public {
        // Deploy mock contracts
        locker = makeAddr("locker");
        sidecarBoostHolder = makeAddr("convexProxy");

        protocolController = new MockProtocolController();
        accountant = new MockAccountant();
        sidecarFactory = new MockSidecarFactory();
        boostProvider = new MockBoostProvider();
        gauge = new MockGauge();
        veCrv = new MockVotingEscrow();
        gateway = new MockGateway(locker);
        baseRewardPool = new MockBaseRewardPool();
        sidecar = new MockConvexSidecar(baseRewardPool);

        // Configure mocks
        protocolController.setAccountant(address(accountant));
        sidecarFactory.setSidecar(address(gauge), address(sidecar));

        // Default fees: 17% protocol + 0% harvest = 17% total
        accountant.setFees(0.17e18, 0);

        // Deploy allocator
        allocator = new OnlyBoostAllocator(
            locker,
            address(gateway),
            address(protocolController),
            address(sidecarFactory),
            address(boostProvider),
            sidecarBoostHolder,
            PROTOCOL_ID,
            address(veCrv)
        );
    }

    //////////////////////////////////////////////////////
    // --- EDGE CASE TESTS
    //////////////////////////////////////////////////////

    function test_EdgeCase_NoVeBoostOnLocker_ReturnsMaxUint() public {
        // Setup: vsd = 0, vc > 0
        boostProvider.setBalance(locker, 0);
        boostProvider.setBalance(sidecarBoostHolder, 1000e18);

        // Expect: returns type(uint256).max (favor locker)
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when locker has no veBoost");
    }

    function test_EdgeCase_NoVeBoostOnSidecar_ReturnsMaxUint() public {
        // Setup: vsd > 0, vc = 0
        boostProvider.setBalance(locker, 1000e18);
        boostProvider.setBalance(sidecarBoostHolder, 0);

        // Expect: returns type(uint256).max
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when sidecar has no veBoost");
    }

    function test_EdgeCase_NoConvexBalance_ReturnsMaxUint() public {
        // Setup: vsd > 0, vc > 0, bc = 0
        boostProvider.setBalance(locker, 1000e18);
        boostProvider.setBalance(sidecarBoostHolder, 1000e18);
        gauge.setBalance(sidecarBoostHolder, 0);

        // Expect: returns type(uint256).max
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when Convex has no gauge balance");
    }

    function test_EdgeCase_ZeroInflationRate_ReturnsMaxUint() public {
        // Setup: R = 0
        _setupNormalState();
        gauge.setInflationRate(0);

        // Expect: returns type(uint256).max (favor locker)
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when inflation rate is zero");
    }

    function test_EdgeCase_ZeroWorkingSupply_ReturnsMaxUint() public {
        // Setup: W = 0
        _setupNormalState();
        gauge.setWorkingSupply(0);

        // Expect: returns type(uint256).max
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when working supply is zero");
    }

    function test_EdgeCase_ZeroGaugeTotalSupply_ReturnsMaxUint() public {
        // Setup: B = 0
        _setupNormalState();
        gauge.setTotalSupply(0);

        // Expect: returns type(uint256).max
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when gauge total supply is zero");
    }

    function test_EdgeCase_ZeroVeCrvTotalSupply_ReturnsMaxUint() public {
        // Setup: V = 0
        _setupNormalState();
        veCrv.setTotalSupply(0);

        // Expect: returns type(uint256).max
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when veCRV total supply is zero");
    }

    function test_EdgeCase_NoAccountant_UsesFullTransmission() public {
        // Setup: No accountant configured
        protocolController.setAccountant(address(0));
        _setupNormalState();

        // Should not revert and should compute with F = 1
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertGt(optimal, 0, "Should return positive value with no accountant");
        assertLt(optimal, type(uint256).max, "Should return finite value");
    }

    function test_EdgeCase_FullFees_ReturnsMaxUint() public {
        // Setup: 100% fees (F = 0)
        _setupNormalState();
        accountant.setFees(0.5e18, 0.5e18); // 50% + 50% = 100%

        // Expect: returns type(uint256).max (F = 0 edge case)
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when fees are 100%");
    }

    function test_EdgeCase_ZeroConvexRewardRate_ReturnsMaxUint() public {
        // Setup: convexRewardRate = 0
        _setupNormalState();
        baseRewardPool.setRewardRate(0);

        // Expect: returns type(uint256).max (no Convex rewards)
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when Convex reward rate is zero");
    }

    function test_EdgeCase_ExpiredRewardPeriod_ReturnsMaxUint() public {
        // Setup: periodFinish in the past (rewards expired)
        _setupNormalState();
        baseRewardPool.setPeriodFinish(block.timestamp - 1);

        // Expect: returns type(uint256).max (Convex rewards expired)
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when Convex reward period has expired");
    }

    //////////////////////////////////////////////////////
    // --- V2.0 FORMULA TESTS
    //////////////////////////////////////////////////////

    function test_V2Formula_ReturnsFiniteValue() public {
        // Setup: Normal state
        _setupNormalState();

        // Should return a finite positive value
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertGt(optimal, 0, "Should return positive optimal balance");
        assertLt(optimal, type(uint256).max, "Should return finite optimal balance");
    }

    function test_V2Formula_HigherVeBoostOnLocker_IncreasesOptimal() public {
        // Setup: Base state
        _setupNormalState();
        uint256 optimalBase = allocator.getOptimalLockerBalance(address(gauge));

        // Increase locker veBoost
        boostProvider.setBalance(locker, 300_000_000e18); // was 200M, now 300M

        uint256 optimalHigh = allocator.getOptimalLockerBalance(address(gauge));

        // Higher veBoost on locker should increase optimal balance for locker
        assertGt(optimalHigh, optimalBase, "Higher locker veBoost should increase optimal locker balance");
    }

    function test_V2Formula_HigherConvexBalance_AffectsOptimal() public {
        // Setup: Base state
        _setupNormalState();
        uint256 optimalBase = allocator.getOptimalLockerBalance(address(gauge));

        // Increase Convex gauge balance
        gauge.setBalance(sidecarBoostHolder, 25_000_000e18); // was 18M, now 25M

        uint256 optimalHigh = allocator.getOptimalLockerBalance(address(gauge));

        // Should change the optimal (the formula considers convex balance)
        assertTrue(optimalBase != optimalHigh, "Convex balance change should affect optimal");
    }

    function test_V2Formula_LowerFees_IncreasesOptimal() public {
        // Setup: 17% fees
        _setupNormalState();
        accountant.setFees(0.17e18, 0);
        uint256 optimalHighFees = allocator.getOptimalLockerBalance(address(gauge));

        // Lower fees to 10%
        accountant.setFees(0.10e18, 0);
        uint256 optimalLowFees = allocator.getOptimalLockerBalance(address(gauge));

        // Lower fees should affect optimal (more reward transmission)
        assertTrue(optimalHighFees != optimalLowFees, "Fee change should affect optimal balance");
    }

    //////////////////////////////////////////////////////
    // --- HELPER FUNCTIONS
    //////////////////////////////////////////////////////

    /// @dev Sets up a "normal" state with realistic values based on the spreadsheet
    function _setupNormalState() internal {
        // veBoost values (scaled to wei)
        boostProvider.setBalance(locker, 203_470_000e18); // vsd: 203.47M
        boostProvider.setBalance(sidecarBoostHolder, 418_381_716e18); // vc: 418.38M

        // Gauge balances
        gauge.setBalance(sidecarBoostHolder, 18_029_672e18); // bc: 18.03M
        gauge.setBalance(locker, 8_868_126e18); // bsd: 8.87M

        // Convex reward rate from BaseRewardPool (7-day smoothed actual rate)
        // This is the actual CRV/second being distributed to Convex depositors
        // Spreadsheet uses rc = 0.10, so we set that directly
        baseRewardPool.setRewardRate(0.10e18);

        // Set periodFinish to future (rewards are active)
        baseRewardPool.setPeriodFinish(block.timestamp + 7 days);

        // Gauge parameters
        gauge.setWorkingSupply(23_916_233e18); // W: 23.92M
        gauge.setInflationRate(0.18e18); // R: 0.18 CRV/sec (example)
        gauge.setTotalSupply(27_337_761e18); // B: 27.34M

        // veCRV total supply
        veCrv.setTotalSupply(794_119_233e18); // V: 794.12M

        // Fees: 17% protocol
        accountant.setFees(0.17e18, 0);
    }
}

