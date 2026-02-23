// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {Enum} from "@safe/contracts/Safe.sol";
import {Core} from "@address-book/src/SDBase.sol";
import {SpectraLocker} from "@address-book/src/SpectraBase.sol";
import {Test} from "forge-std/src/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ISafeLocker, ISafe} from "src/interfaces/ISafeLocker.sol";
import {SpectraVotingClaimer} from "src/integrations/spectra/SpectraVotingClaimer.sol";

contract SpectraVotingClaimerTest is Test {
    address constant USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;
    address constant GHO = 0x6Bb7a212910682DCFdbd5BCBb3e28FB4E8da10Ee;
    address constant SDEX = 0xFd4330b0312fdEEC6d4225075b82E00493FF2e3f;

    SpectraVotingClaimer claimer;

    function setUp() public {
        vm.createSelectFork(vm.rpcUrl("base"), 38_960_242);

        claimer = new SpectraVotingClaimer(msg.sender, address(SpectraLocker.LOCKER));
        _enableModule(claimer.LOCKER(), address(claimer));

        vm.prank(claimer.governance());
        claimer.allowAddress(address(this));
    }

    function _enableModule(address _locker, address _module) internal {
        vm.prank(Core.GOVERNANCE);
        ISafeLocker(_locker).execTransaction(
            _locker,
            0,
            abi.encodeWithSelector(ISafe.enableModule.selector, _module),
            Enum.Operation.Call,
            0, 0, 0, address(0), payable(0),
            abi.encodePacked(uint256(uint160(Core.GOVERNANCE)), uint8(0), uint256(1))
        );
    }

    ////////////////////////////////////////////////////////////////
    /// --- VIEW FUNCTIONS
    ///////////////////////////////////////////////////////////////

    function testCanClaim() public view {
        assertEq(claimer.canClaim(), true);
    }

    function testGetPoolCount() public view {
        assertEq(claimer.getPoolCount(), 130);
    }

    ////////////////////////////////////////////////////////////////
    /// --- CLAIM RANGE - MAIN TEST
    ///////////////////////////////////////////////////////////////

    function testClaimRange() public {
        address locker = claimer.LOCKER();
        address treasury = claimer.SD_TREASURY();
        address recipient_ = claimer.recipient();

        // Snapshot balances before [locker, treasury, recipient]
        uint256[3] memory usdcBefore = [IERC20(USDC).balanceOf(locker), IERC20(USDC).balanceOf(treasury), IERC20(USDC).balanceOf(recipient_)];
        uint256[3] memory ghoBefore = [IERC20(GHO).balanceOf(locker), IERC20(GHO).balanceOf(treasury), IERC20(GHO).balanceOf(recipient_)];
        uint256[3] memory sdexBefore = [IERC20(SDEX).balanceOf(locker), IERC20(SDEX).balanceOf(treasury), IERC20(SDEX).balanceOf(recipient_)];

        // Claim all
        uint256 gas = gasleft();
        claimer.claimRange(0, claimer.getPoolCount());
        emit log_named_uint("Gas used (all pools)", gas - gasleft());

        // Snapshot balances after
        uint256[3] memory usdcAfter = [IERC20(USDC).balanceOf(locker), IERC20(USDC).balanceOf(treasury), IERC20(USDC).balanceOf(recipient_)];
        uint256[3] memory ghoAfter = [IERC20(GHO).balanceOf(locker), IERC20(GHO).balanceOf(treasury), IERC20(GHO).balanceOf(recipient_)];
        uint256[3] memory sdexAfter = [IERC20(SDEX).balanceOf(locker), IERC20(SDEX).balanceOf(treasury), IERC20(SDEX).balanceOf(recipient_)];

        // Verify locker (Safe) balances unchanged - module only touches claimed rewards
        assertEq(usdcAfter[0], usdcBefore[0], "Locker USDC unchanged");
        assertEq(ghoAfter[0], ghoBefore[0], "Locker GHO unchanged");
        assertEq(sdexAfter[0], sdexBefore[0], "Locker SDEX unchanged");

        // Verify treasury received fees
        assertGt(usdcAfter[1], usdcBefore[1], "Treasury USDC increased");
        assertGt(ghoAfter[1], ghoBefore[1], "Treasury GHO increased");
        assertGt(sdexAfter[1], sdexBefore[1], "Treasury SDEX increased");

        // Verify recipient received rewards
        assertGt(usdcAfter[2], usdcBefore[2], "Recipient USDC increased");
        assertGt(ghoAfter[2], ghoBefore[2], "Recipient GHO increased");
        assertGt(sdexAfter[2], sdexBefore[2], "Recipient SDEX increased");

        // Log claimed amounts
        emit log_named_decimal_uint("USDC claimed", (usdcAfter[1] - usdcBefore[1]) + (usdcAfter[2] - usdcBefore[2]), 6);
        emit log_named_decimal_uint("GHO claimed", (ghoAfter[1] - ghoBefore[1]) + (ghoAfter[2] - ghoBefore[2]), 18);
        emit log_named_decimal_uint("SDEX claimed", (sdexAfter[1] - sdexBefore[1]) + (sdexAfter[2] - sdexBefore[2]), 18);
    }

    ////////////////////////////////////////////////////////////////
    /// --- GAS BENCHMARKS
    ///////////////////////////////////////////////////////////////

    function testClaimRange_GasPerBatch() public {
        uint256[] memory sizes = new uint256[](4);
        sizes[0] = 25;
        sizes[1] = 50;
        sizes[2] = 65;
        sizes[3] = 130;

        for (uint256 i; i < sizes.length; i++) {
            vm.createSelectFork(vm.rpcUrl("base"), 38_960_242);
            claimer = new SpectraVotingClaimer(msg.sender, address(SpectraLocker.LOCKER));
            _enableModule(claimer.LOCKER(), address(claimer));
            vm.prank(claimer.governance());
            claimer.allowAddress(address(this));

            uint256 gas = gasleft();
            claimer.claimRange(0, sizes[i]);
            
            emit log_string("---");
            emit log_named_uint("Batch size", sizes[i]);
            emit log_named_uint("Gas used", gas - gasleft());
        }
    }

    ////////////////////////////////////////////////////////////////
    /// --- ADMIN
    ///////////////////////////////////////////////////////////////

    function testSetRecipient() public {
        vm.prank(claimer.governance());
        claimer.setRecipient(address(0xBEEF));
        assertEq(claimer.recipient(), address(0xBEEF));
    }

    function testSetRecipient_RevertZeroAddress() public {
        vm.prank(claimer.governance());
        vm.expectRevert(SpectraVotingClaimer.ZERO_ADDRESS.selector);
        claimer.setRecipient(address(0));
    }

    function testSetRecipient_RevertNotGovernance() public {
        vm.prank(address(0xDEAD));
        vm.expectRevert();
        claimer.setRecipient(address(0xBEEF));
    }

    ////////////////////////////////////////////////////////////////
    /// --- ACCESS CONTROL
    ///////////////////////////////////////////////////////////////

    function testClaimRange_RevertNotAllowed() public {
        vm.prank(address(0xDEAD));
        vm.expectRevert();
        claimer.claimRange(0, 10);
    }

    ////////////////////////////////////////////////////////////////
    /// --- EDGE CASES
    ///////////////////////////////////////////////////////////////

    function testClaimRange_Twice() public {
        claimer.claimRange(0, 130);
        
        address treasury = claimer.SD_TREASURY();
        address recipient_ = claimer.recipient();
        
        uint256 treasuryUsdcBefore = IERC20(USDC).balanceOf(treasury);
        uint256 recipientUsdcBefore = IERC20(USDC).balanceOf(recipient_);

        claimer.claimRange(0, 130);

        assertEq(IERC20(USDC).balanceOf(treasury), treasuryUsdcBefore, "No change after second claim");
        assertEq(IERC20(USDC).balanceOf(recipient_), recipientUsdcBefore, "No change after second claim");
    }

    function testCanClaim_FalseAfterClaim() public {
        claimer.claimRange(0, 130);
        assertEq(claimer.canClaim(), false);
    }
}
