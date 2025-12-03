// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {IYbGaugeController} from "src/interfaces/IYbGaugeController.sol";
import {YieldBasisProtocol, YieldBasisLocker} from "@address-book/src/YieldbasisEthereum.sol";
import {IYbPlugin, Tally, IVotingToken, ProposalParameters} from "src/interfaces/IYbPlugin.sol";
import {YbGovVoter, Vote} from "src/integrations/yieldbasis/YbGovVoter.sol";
import {VoterPermissionManager} from "src/VoterPermissionManager.sol";
import {DAO} from "@address-book/src/DaoBase.sol";
import {ISafeLocker, ISafe} from "src/interfaces/ISafeLocker.sol";
import {Enum} from "@safe/contracts/Safe.sol";

contract YbGovVoterTest is Test {
    YbGovVoter internal ybGovVoter;
    address internal immutable authorizedAddress = makeAddr("caller");
    address internal immutable unauthorizedAddress = makeAddr("alice");

    // Random Vote ID
    uint256 internal immutable VOTE_ID = 59644116019706329744859584905434994397626224313331443905663093931164277411991;

    function setUp() public virtual {
        vm.createSelectFork(vm.rpcUrl("mainnet"), 23_931_940);

        // Deploy the gateway
        address gateway = address(YieldBasisLocker.LOCKER);

        // Deploy the voter
        ybGovVoter = new YbGovVoter(gateway);

        address locker = ybGovVoter.LOCKER();

        // Initialize permissions
        ybGovVoter.setPermission(authorizedAddress, VoterPermissionManager.Permission.PROPOSALS_ONLY);

        // Add the safe module 
        _enableModule(locker, address(ybGovVoter));

        // Labels
        vm.label(address(ybGovVoter), "ybGovVoter");
        vm.label(gateway, "gateway");
        vm.label(locker, "locker");
        vm.label(authorizedAddress, "authorizedAddress");
        vm.label(unauthorizedAddress, "unauthorizedAddress");
    }

    /// @notice Test voting with 100% Yea using an authorized account
    function testVote() public {
        uint256 votingPower = _getVotingPower(VOTE_ID);
        assertGt(votingPower, 0);

        Tally memory tally = getVotes();
        assertEq(tally.yes, 0);
        assertEq(tally.no, 0);
        assertEq(tally.abstain, 0);

        tally = Tally({
            yes: votingPower, 
            no: 0, 
            abstain: 0
        });

        Vote[] memory votes = new Vote[](1);
        votes[0] = Vote({
            _voteId: VOTE_ID,
            _tally: tally,
            _tryEarlyExecution: false
        });

        vm.prank(authorizedAddress);
        ybGovVoter.votes(votes);

        tally = getVotes();
        assertEq(tally.yes, votingPower);
        assertEq(tally.no, 0);
        assertEq(tally.abstain, 0);
    }

    /// @notice Test that an unauthorized account cannot vote
    function testUnauthorizeVote() public {
        uint256 votingPower = _getVotingPower(VOTE_ID);
        assertGt(votingPower, 0);

        Tally memory tally = getVotes();
        assertEq(tally.yes, 0);
        assertEq(tally.no, 0);
        assertEq(tally.abstain, 0);

        tally = Tally({ yes: votingPower, no: 0, abstain: 0 });
        Vote[] memory votes = new Vote[](1);
        votes[0] = Vote({
            _voteId: VOTE_ID,
            _tally: tally,
            _tryEarlyExecution: false
        });

        vm.startPrank(unauthorizedAddress);
        
        vm.expectRevert(); 
        ybGovVoter.votes(votes);
        
        vm.stopPrank();

        tally = getVotes();
        assertEq(tally.yes, 0);
        assertEq(tally.no, 0);
        assertEq(tally.abstain, 0);
    }

    function testVoteSplit() public {
        uint256 votingPower = _getVotingPower(VOTE_ID);
        assertGt(votingPower, 0);

        Tally memory tally = getVotes();
        assertEq(tally.yes, 0);
        assertEq(tally.no, 0);
        assertEq(tally.abstain, 0);
        
        uint256 yesVotes = (votingPower * 40) / 100;
        uint256 noVotes = (votingPower * 40) / 100;
        // Remainder goes to abstain to avoid precision loss revert
        uint256 abstainVotes = votingPower - yesVotes - noVotes;

        tally = Tally({
            yes: yesVotes, 
            no: noVotes, 
            abstain: abstainVotes
        });

        Vote[] memory votes = new Vote[](1);
        votes[0] = Vote({
            _voteId: VOTE_ID,
            _tally: tally,
            _tryEarlyExecution: false
        });

        vm.prank(authorizedAddress);
        ybGovVoter.votes(votes);

        tally = getVotes();
        assertEq(tally.yes, yesVotes);
        assertEq(tally.no, noVotes);
        assertEq(tally.abstain, abstainVotes);
    }

    /// @notice Enable a module in the Gateway.
    function _enableModule(address _locker, address _module) internal {
        vm.prank(DAO.GOVERNANCE);
        ISafeLocker(_locker)
            .execTransaction(
                _locker,
                0,
                abi.encodeWithSelector(ISafe.enableModule.selector, _module),
                Enum.Operation.Call,
                0,
                0,
                0,
                address(0),
                payable(0),
                abi.encodePacked(uint256(uint160(DAO.GOVERNANCE)), uint8(0), uint256(1))
            );
    }

    function getVotes() internal view returns(Tally memory) {
        address plugin = ybGovVoter.PLUGIN();
        address locker = ybGovVoter.LOCKER();
        return IYbPlugin(plugin).getVotes(VOTE_ID, locker);
    }

    /// @notice Helper to fetch on-chain data and calculate exact voting power
    function _getVotingPower(uint256 voteId) internal view returns (uint256) {
        address plugin = ybGovVoter.PLUGIN();
        address locker = ybGovVoter.LOCKER();

        // 1. Fetch proposal info
        (,, ProposalParameters memory params,,,,) = IYbPlugin(plugin).getProposal(voteId);
        uint32 decayMidpoint = IYbPlugin(plugin).getDecayMidpointBasisPoints();
        address token = IYbPlugin(plugin).getVotingToken();

        // 2. Fetch Snapshot Power of the LOCKER
        uint256 snapshotPower = IVotingToken(token).getPastVotes(locker, params.snapshotTimepoint);

        // 3. Calculate Decay using the exact logic provided
        return _calculateDecayedVotingPower(
            snapshotPower,
            block.timestamp, 
            params.startDate,
            params.endDate,
            decayMidpoint
        );
    }

    /// @notice Exact replica of _getVotingPowerWithDecay logic
    function _calculateDecayedVotingPower(
        uint256 snapshotPower,
        uint256 currentTime,
        uint64 startDate,
        uint64 endDate,
        uint32 decayMidpointBasisPoints
    ) internal pure returns (uint256) {
        
        // If proposal hasn't ended yet, check for decay
        if (currentTime < endDate) {
            uint256 duration = endDate - startDate;
            
            // Calculate midpoint based on configurable ratio
            // Casting decayMidpointBasisPoints to uint256 for calculation
            uint256 midpoint = startDate + (duration * uint256(decayMidpointBasisPoints)) / 10000;

            // Before midpoint: full voting power
            if (currentTime <= midpoint) {
                return snapshotPower;
            }

            // After midpoint: linear decay
            uint256 timeRemaining = endDate - currentTime;
            uint256 decayDuration = endDate - midpoint;

            // Calculate decayed power
            return (snapshotPower * timeRemaining) / decayDuration;
        }

        // After proposal ends, voting power is 0
        return 0;
    }
}