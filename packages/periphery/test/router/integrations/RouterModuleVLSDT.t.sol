// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {Router} from "src/router/Router.sol";
import {RouterModuleVLSDT} from "src/router/modules/RouterModuleVLSDT.sol";
import {RouterIdentifierMapping} from "src/router/modules/RouterIdentifierMapping.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IVlSDT} from "@lockers/src/interfaces/IVlSDT.sol";
import {IVeSDT} from "@lockers/src/interfaces/IVeSDT.sol";
import {IVlFeeDistributor} from "@lockers/src/interfaces/IVlFeeDistributor.sol";

contract RouterModuleVLSDTTest is Test {
    /// @dev Selector for claim(address,address) since IVlFeeDistributor overloads claim()
    bytes4 internal constant CLAIM_SELECTOR = bytes4(keccak256("claim(address,address)"));

    Router internal router;
    RouterModuleVLSDT internal module;

    address internal vlSDT = makeAddr("vlSDT");
    address internal veSDT = makeAddr("veSDT");
    address internal sdt = makeAddr("sdt");
    address internal feeDistributor1 = makeAddr("feeDistributor1");
    address internal feeDistributor2 = makeAddr("feeDistributor2");
    address internal rewardToken1 = makeAddr("rewardToken1");
    address internal rewardToken2 = makeAddr("rewardToken2");
    address internal alice = makeAddr("alice");

    function setUp() public {
        // Mock constructor dependencies
        vm.mockCall(vlSDT, abi.encodeWithSelector(IVlSDT.SDT.selector), abi.encode(sdt));
        vm.mockCall(vlSDT, abi.encodeWithSelector(IVlSDT.VE_SDT.selector), abi.encode(veSDT));

        module = new RouterModuleVLSDT(vlSDT);

        router = new Router();
        router.setModule(RouterIdentifierMapping.VLSDT, address(module), true);
    }

    ////////////////////////////////////////////////////////////////
    /// --- HELPERS
    ////////////////////////////////////////////////////////////////

    function _craftModuleCall(uint8 identifier, bytes memory data) internal pure returns (bytes memory) {
        return bytes.concat(bytes1(identifier), data);
    }

    function _craftRouterCall(bytes memory moduleCall1) internal pure returns (bytes[] memory) {
        bytes[] memory calls = new bytes[](1);
        calls[0] = moduleCall1;
        return calls;
    }

    function _craftRouterCall(bytes memory moduleCall1, bytes memory moduleCall2)
        internal
        pure
        returns (bytes[] memory)
    {
        bytes[] memory calls = new bytes[](2);
        calls[0] = moduleCall1;
        calls[1] = moduleCall2;
        return calls;
    }

    ////////////////////////////////////////////////////////////////
    /// --- STAKE
    ////////////////////////////////////////////////////////////////

    function test_stake() public {
        uint256 amount = 1000e18;

        vm.mockCall(sdt, abi.encodeWithSelector(IERC20.approve.selector, vlSDT, amount), abi.encode(true));
        vm.mockCall(vlSDT, abi.encodeWithSelector(IVlSDT.stake.selector, amount, alice), abi.encode());

        vm.expectCall(sdt, abi.encodeWithSelector(IERC20.approve.selector, vlSDT, amount));
        vm.expectCall(vlSDT, abi.encodeWithSelector(IVlSDT.stake.selector, amount, alice));

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT, abi.encodeWithSelector(RouterModuleVLSDT.stake.selector, amount)
        );

        vm.prank(alice);
        router.execute(_craftRouterCall(moduleCall));
    }

    function test_stake_returnsCorrectResult() public {
        uint256 amount = 1000e18;

        vm.mockCall(sdt, abi.encodeWithSelector(IERC20.approve.selector, vlSDT, amount), abi.encode(true));
        vm.mockCall(vlSDT, abi.encodeWithSelector(IVlSDT.stake.selector, amount, alice), abi.encode());

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT, abi.encodeWithSelector(RouterModuleVLSDT.stake.selector, amount)
        );

        vm.prank(alice);
        bytes[] memory results = router.execute(_craftRouterCall(moduleCall));

        // stake() returns void, so the delegatecall return data is empty
        assertEq(results[0].length, 0);
    }

    ////////////////////////////////////////////////////////////////
    /// --- DEPOSIT REWARDS
    ////////////////////////////////////////////////////////////////

    function test_depositRewards_singleDistributor() public {
        uint256 amount = 500e18;
        address[] memory distributors = new address[](1);
        distributors[0] = feeDistributor1;
        uint256[] memory amounts = new uint256[](1);
        amounts[0] = amount;

        vm.mockCall(
            feeDistributor1, abi.encodeWithSelector(IVlFeeDistributor.REWARD_TOKEN.selector), abi.encode(rewardToken1)
        );
        vm.mockCall(
            rewardToken1, abi.encodeWithSelector(IERC20.approve.selector, feeDistributor1, amount), abi.encode(true)
        );
        vm.mockCall(feeDistributor1, abi.encodeWithSelector(IVlFeeDistributor.deposit.selector, amount), abi.encode());

        vm.expectCall(feeDistributor1, abi.encodeWithSelector(IVlFeeDistributor.REWARD_TOKEN.selector));
        vm.expectCall(rewardToken1, abi.encodeWithSelector(IERC20.approve.selector, feeDistributor1, amount));
        vm.expectCall(feeDistributor1, abi.encodeWithSelector(IVlFeeDistributor.deposit.selector, amount));

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT,
            abi.encodeWithSelector(RouterModuleVLSDT.depositRewards.selector, distributors, amounts)
        );

        vm.prank(alice);
        router.execute(_craftRouterCall(moduleCall));
    }

    function test_depositRewards_multipleDistributors() public {
        uint256 amount1 = 500e18;
        uint256 amount2 = 300e18;
        address[] memory distributors = new address[](2);
        distributors[0] = feeDistributor1;
        distributors[1] = feeDistributor2;
        uint256[] memory amounts = new uint256[](2);
        amounts[0] = amount1;
        amounts[1] = amount2;

        // Mock distributor 1
        vm.mockCall(
            feeDistributor1, abi.encodeWithSelector(IVlFeeDistributor.REWARD_TOKEN.selector), abi.encode(rewardToken1)
        );
        vm.mockCall(
            rewardToken1, abi.encodeWithSelector(IERC20.approve.selector, feeDistributor1, amount1), abi.encode(true)
        );
        vm.mockCall(feeDistributor1, abi.encodeWithSelector(IVlFeeDistributor.deposit.selector, amount1), abi.encode());

        // Mock distributor 2
        vm.mockCall(
            feeDistributor2, abi.encodeWithSelector(IVlFeeDistributor.REWARD_TOKEN.selector), abi.encode(rewardToken2)
        );
        vm.mockCall(
            rewardToken2, abi.encodeWithSelector(IERC20.approve.selector, feeDistributor2, amount2), abi.encode(true)
        );
        vm.mockCall(feeDistributor2, abi.encodeWithSelector(IVlFeeDistributor.deposit.selector, amount2), abi.encode());

        vm.expectCall(feeDistributor1, abi.encodeWithSelector(IVlFeeDistributor.REWARD_TOKEN.selector));
        vm.expectCall(rewardToken1, abi.encodeWithSelector(IERC20.approve.selector, feeDistributor1, amount1));
        vm.expectCall(feeDistributor1, abi.encodeWithSelector(IVlFeeDistributor.deposit.selector, amount1));
        vm.expectCall(feeDistributor2, abi.encodeWithSelector(IVlFeeDistributor.REWARD_TOKEN.selector));
        vm.expectCall(rewardToken2, abi.encodeWithSelector(IERC20.approve.selector, feeDistributor2, amount2));
        vm.expectCall(feeDistributor2, abi.encodeWithSelector(IVlFeeDistributor.deposit.selector, amount2));

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT,
            abi.encodeWithSelector(RouterModuleVLSDT.depositRewards.selector, distributors, amounts)
        );

        vm.prank(alice);
        router.execute(_craftRouterCall(moduleCall));
    }

    function test_depositRewards_revertsWithMismatchedArrays() public {
        address[] memory distributors = new address[](2);
        distributors[0] = feeDistributor1;
        distributors[1] = feeDistributor2;
        uint256[] memory amounts = new uint256[](1);
        amounts[0] = 500e18;

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT,
            abi.encodeWithSelector(RouterModuleVLSDT.depositRewards.selector, distributors, amounts)
        );

        vm.prank(alice);
        vm.expectRevert(RouterModuleVLSDT.InvalidData.selector);
        router.execute(_craftRouterCall(moduleCall));
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM
    ////////////////////////////////////////////////////////////////

    function test_claim_singleDistributor() public {
        uint256 claimedAmount = 500e18;
        address[] memory distributors = new address[](1);
        distributors[0] = feeDistributor1;

        vm.mockCall(feeDistributor1, abi.encodeWithSelector(CLAIM_SELECTOR, alice, alice), abi.encode(claimedAmount));

        vm.expectCall(feeDistributor1, abi.encodeWithSelector(CLAIM_SELECTOR, alice, alice));

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT, abi.encodeWithSelector(RouterModuleVLSDT.claim.selector, distributors)
        );

        vm.prank(alice);
        bytes[] memory results = router.execute(_craftRouterCall(moduleCall));

        uint256[] memory claimedAmounts = abi.decode(results[0], (uint256[]));
        assertEq(claimedAmounts.length, 1);
        assertEq(claimedAmounts[0], claimedAmount);
    }

    function test_claim_multipleDistributors() public {
        uint256 claimedAmount1 = 500e18;
        uint256 claimedAmount2 = 300e18;
        address[] memory distributors = new address[](2);
        distributors[0] = feeDistributor1;
        distributors[1] = feeDistributor2;

        vm.mockCall(feeDistributor1, abi.encodeWithSelector(CLAIM_SELECTOR, alice, alice), abi.encode(claimedAmount1));
        vm.mockCall(feeDistributor2, abi.encodeWithSelector(CLAIM_SELECTOR, alice, alice), abi.encode(claimedAmount2));

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT, abi.encodeWithSelector(RouterModuleVLSDT.claim.selector, distributors)
        );

        vm.prank(alice);
        bytes[] memory results = router.execute(_craftRouterCall(moduleCall));

        uint256[] memory claimedAmounts = abi.decode(results[0], (uint256[]));
        assertEq(claimedAmounts.length, 2);
        assertEq(claimedAmounts[0], claimedAmount1);
        assertEq(claimedAmounts[1], claimedAmount2);
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM FOR
    ////////////////////////////////////////////////////////////////

    function test_claimFor_sendsToRouter() public {
        uint256 claimedAmount = 500e18;
        address[] memory distributors = new address[](1);
        distributors[0] = feeDistributor1;

        // In delegatecall context, address(this) = router address
        vm.mockCall(
            feeDistributor1, abi.encodeWithSelector(CLAIM_SELECTOR, alice, address(router)), abi.encode(claimedAmount)
        );

        vm.expectCall(feeDistributor1, abi.encodeWithSelector(CLAIM_SELECTOR, alice, address(router)));

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT, abi.encodeWithSelector(RouterModuleVLSDT.claimFor.selector, distributors)
        );

        vm.prank(alice);
        router.execute(_craftRouterCall(moduleCall));
    }

    function test_claimFor_returnsClaimedAmounts() public {
        uint256 claimedAmount1 = 500e18;
        uint256 claimedAmount2 = 300e18;
        address[] memory distributors = new address[](2);
        distributors[0] = feeDistributor1;
        distributors[1] = feeDistributor2;

        vm.mockCall(
            feeDistributor1, abi.encodeWithSelector(CLAIM_SELECTOR, alice, address(router)), abi.encode(claimedAmount1)
        );
        vm.mockCall(
            feeDistributor2, abi.encodeWithSelector(CLAIM_SELECTOR, alice, address(router)), abi.encode(claimedAmount2)
        );

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT, abi.encodeWithSelector(RouterModuleVLSDT.claimFor.selector, distributors)
        );

        vm.prank(alice);
        bytes[] memory results = router.execute(_craftRouterCall(moduleCall));

        uint256[] memory claimedAmounts = abi.decode(results[0], (uint256[]));
        assertEq(claimedAmounts.length, 2);
        assertEq(claimedAmounts[0], claimedAmount1);
        assertEq(claimedAmounts[1], claimedAmount2);
    }

    ////////////////////////////////////////////////////////////////
    /// --- CHECKPOINTS
    ////////////////////////////////////////////////////////////////

    function test_checkpoints_callsCheckpointToken() public {
        address[] memory distributors = new address[](2);
        distributors[0] = feeDistributor1;
        distributors[1] = feeDistributor2;

        vm.mockCall(feeDistributor1, abi.encodeWithSelector(IVlFeeDistributor.checkpointToken.selector), abi.encode());
        vm.mockCall(feeDistributor2, abi.encodeWithSelector(IVlFeeDistributor.checkpointToken.selector), abi.encode());

        vm.expectCall(feeDistributor1, abi.encodeWithSelector(IVlFeeDistributor.checkpointToken.selector));
        vm.expectCall(feeDistributor2, abi.encodeWithSelector(IVlFeeDistributor.checkpointToken.selector));

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT, abi.encodeWithSelector(RouterModuleVLSDT.checkpoints.selector, distributors)
        );

        vm.prank(alice);
        router.execute(_craftRouterCall(moduleCall));
    }

    ////////////////////////////////////////////////////////////////
    /// --- MIGRATE
    ////////////////////////////////////////////////////////////////

    function test_migrateVeSDT_callsForceMigrate() public {
        vm.mockCall(veSDT, abi.encodeWithSelector(IVeSDT.forceMigrate.selector, alice), abi.encode());

        vm.expectCall(veSDT, abi.encodeWithSelector(IVeSDT.forceMigrate.selector, alice));

        bytes memory moduleCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT, abi.encodeWithSelector(RouterModuleVLSDT.migrateVeSDT.selector)
        );

        vm.prank(alice);
        router.execute(_craftRouterCall(moduleCall));
    }

    ////////////////////////////////////////////////////////////////
    /// --- COMPOSITION
    ////////////////////////////////////////////////////////////////

    function test_composition_claimForThenStake() public {
        uint256 claimedAmount = 500e18;
        address[] memory distributors = new address[](1);
        distributors[0] = feeDistributor1;

        // Mock claimFor
        vm.mockCall(
            feeDistributor1, abi.encodeWithSelector(CLAIM_SELECTOR, alice, address(router)), abi.encode(claimedAmount)
        );

        // Mock stake
        vm.mockCall(sdt, abi.encodeWithSelector(IERC20.approve.selector, vlSDT, claimedAmount), abi.encode(true));
        vm.mockCall(vlSDT, abi.encodeWithSelector(IVlSDT.stake.selector, claimedAmount, alice), abi.encode());

        vm.expectCall(feeDistributor1, abi.encodeWithSelector(CLAIM_SELECTOR, alice, address(router)));
        vm.expectCall(sdt, abi.encodeWithSelector(IERC20.approve.selector, vlSDT, claimedAmount));
        vm.expectCall(vlSDT, abi.encodeWithSelector(IVlSDT.stake.selector, claimedAmount, alice));

        bytes memory claimForCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT, abi.encodeWithSelector(RouterModuleVLSDT.claimFor.selector, distributors)
        );
        bytes memory stakeCall = _craftModuleCall(
            RouterIdentifierMapping.VLSDT, abi.encodeWithSelector(RouterModuleVLSDT.stake.selector, claimedAmount)
        );

        vm.prank(alice);
        router.execute(_craftRouterCall(claimForCall, stakeCall));
    }
}
