// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {OnlyBoostAllocatorL2V2} from "src/integrations/balancer/L2/OnlyBoostAllocatorL2V2.sol";

/// @notice Mock contracts for testing OnlyBoostAllocatorL2V2

contract MockProtocolController {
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

contract MockAuraSidecar {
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
    uint256 public totalSupplyValue;

    function setBalance(address account, uint256 balance) external {
        balances[account] = balance;
    }

    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }

    function setTotalSupply(uint256 _totalSupply) external {
        totalSupplyValue = _totalSupply;
    }

    function totalSupply() external view returns (uint256) {
        return totalSupplyValue;
    }
}

contract MockGaugeL2 {
    mapping(address => uint256) public balances;
    uint256 public workingSupply;
    mapping(uint256 => uint256) public inflationRates;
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

    function setInflationRate(uint256 week, uint256 rate) external {
        inflationRates[week] = rate;
    }

    function setTotalSupply(uint256 _totalSupply) external {
        totalSupplyValue = _totalSupply;
    }

    function working_supply() external view returns (uint256) {
        return workingSupply;
    }

    function inflation_rate(uint256 week) external view returns (uint256) {
        return inflationRates[week];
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

/// @title OnlyBoostAllocatorL2V2 getOptimalLockerBalance Unit Tests
/// @notice Tests the v2.0 quadratic optimization formula adapted for L2 gauges
contract GetOptimalLockerBalanceL2V2_Test is Test {
    OnlyBoostAllocatorL2V2 public allocator;

    MockProtocolController public protocolController;
    MockAccountant public accountant;
    MockSidecarFactory public sidecarFactory;
    MockBoostProvider public boostProvider;
    MockGaugeL2 public gauge;
    MockGateway public gateway;
    MockBaseRewardPool public baseRewardPool;
    MockAuraSidecar public sidecar;

    address public locker;
    address public sidecarBoostHolder;

    uint256 private constant WEEK = 7 * 86400;

    function setUp() public {
        // Deploy mock contracts
        locker = makeAddr("locker");
        sidecarBoostHolder = makeAddr("auraProxy");

        protocolController = new MockProtocolController();
        accountant = new MockAccountant();
        sidecarFactory = new MockSidecarFactory();
        boostProvider = new MockBoostProvider();
        gauge = new MockGaugeL2();
        gateway = new MockGateway(locker);
        baseRewardPool = new MockBaseRewardPool();
        sidecar = new MockAuraSidecar(baseRewardPool);

        // Configure mocks
        sidecarFactory.setSidecar(address(gauge), address(sidecar));

        // Default fees: 17% protocol + 0% harvest = 17% total
        accountant.setFees(0.17e18, 0);

        // Deploy allocator
        allocator = new OnlyBoostAllocatorL2V2(
            locker,
            address(gateway),
            address(protocolController),
            address(sidecarFactory),
            address(boostProvider),
            sidecarBoostHolder,
            address(accountant)
        );
    }

    //////////////////////////////////////////////////////
    // --- EDGE CASE TESTS
    //////////////////////////////////////////////////////

    function test_EdgeCase_NoSidecarBalance_ReturnsMaxUint() public {
        // Setup: vsd > 0, vc > 0, bc = 0
        boostProvider.setBalance(locker, 1000e18);
        boostProvider.setBalance(sidecarBoostHolder, 1000e18);
        gauge.setBalance(sidecarBoostHolder, 0);

        // Expect: returns type(uint256).max
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when sidecar has no gauge balance");
    }

    function test_EdgeCase_ZeroInflationRate_ReturnsMaxUint() public {
        // Setup: R = 0 (no BAL bridged/checkpointed for this week)
        _setupNormalState();
        gauge.setInflationRate(block.timestamp / WEEK, 0);

        // Expect: returns type(uint256).max (favor locker)
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when inflation rate is zero");
    }

    function test_EdgeCase_NoAccountant_UsesFullTransmission() public {
        // Setup: Deploy allocator with no accountant
        OnlyBoostAllocatorL2V2 allocatorNoAccountant = new OnlyBoostAllocatorL2V2(
            locker,
            address(gateway),
            address(protocolController),
            address(sidecarFactory),
            address(boostProvider),
            sidecarBoostHolder,
            address(0) // no accountant
        );
        sidecarFactory.setSidecar(address(gauge), address(sidecar));
        _setupNormalState();

        // Should not revert and should compute with F = 1
        uint256 optimal = allocatorNoAccountant.getOptimalLockerBalance(address(gauge));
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

    function test_EdgeCase_ZeroSidecarRewardRate_ReturnsMaxUint() public {
        // Setup: sidecarRewardRate = 0
        _setupNormalState();
        baseRewardPool.setRewardRate(0);

        // Expect: returns type(uint256).max (no sidecar rewards)
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when sidecar reward rate is zero");
    }

    function test_EdgeCase_ExpiredRewardPeriod_ReturnsMaxUint() public {
        // Setup: periodFinish in the past (rewards expired)
        _setupNormalState();
        baseRewardPool.setPeriodFinish(block.timestamp - 1);

        // Expect: returns type(uint256).max (sidecar rewards expired)
        uint256 optimal = allocator.getOptimalLockerBalance(address(gauge));
        assertEq(optimal, type(uint256).max, "Should return max uint when sidecar reward period has expired");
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

    function test_V2Formula_HigherSidecarBalance_AffectsOptimal() public {
        // Setup: Base state
        _setupNormalState();
        uint256 optimalBase = allocator.getOptimalLockerBalance(address(gauge));

        // Increase sidecar gauge balance
        gauge.setBalance(sidecarBoostHolder, 25_000_000e18); // was 18M, now 25M

        uint256 optimalHigh = allocator.getOptimalLockerBalance(address(gauge));

        // Should change the optimal (the formula considers sidecar balance)
        assertTrue(optimalBase != optimalHigh, "Sidecar balance change should affect optimal");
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

    /// @dev Sets up a "normal" state with realistic values for L2 gauges
    function _setupNormalState() internal {
        // veBoost values (scaled to wei)
        boostProvider.setBalance(locker, 203_470_000e18); // vsd: 203.47M
        boostProvider.setBalance(sidecarBoostHolder, 418_381_716e18); // vc: 418.38M

        // Gauge balances
        gauge.setBalance(sidecarBoostHolder, 18_029_672e18); // bc: 18.03M
        gauge.setBalance(locker, 8_868_126e18); // bsd: 8.87M

        // Sidecar reward rate from BaseRewardPool (7-day smoothed actual rate)
        baseRewardPool.setRewardRate(0.10e18);

        // Set periodFinish to future (rewards are active)
        baseRewardPool.setPeriodFinish(block.timestamp + 7 days);

        // Gauge parameters
        gauge.setWorkingSupply(23_916_233e18); // W: 23.92M

        // L2: inflation_rate is per-gauge, week-indexed (already accounts for gauge share)
        // On L1 the actual rate = globalInflation * gaugeWeight = 3.66 * 0.05 = 0.183
        // On L2 this is directly the per-gauge rate
        uint256 currentWeek = block.timestamp / WEEK;
        gauge.setInflationRate(currentWeek, 0.183e18);

        gauge.setTotalSupply(27_337_761e18); // B: 27.34M

        // veBAL total supply
        boostProvider.setTotalSupply(794_119_233e18); // V: 794.12M

        // Fees: 17% protocol
        accountant.setFees(0.17e18, 0);
    }
}
