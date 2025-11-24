// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {IVoting, VoterState} from "@interfaces/curve/IVoting.sol";
import {Test} from "forge-std/src/Test.sol";
import {IYbGaugeController} from "src/interfaces/IYbGaugeController.sol";
import {YbProtocol, YbLocker} from "@address-book/src/YbBase.sol";
import {YbVoter} from "src/integrations/yb/YbVoter.sol";
import {VoterPermissionManager} from "src/VoterPermissionManager.sol";
import {MockGateway} from "test/common/MockGateway.sol";
import {DAO} from "@address-book/src/DaoBase.sol";
import {ISafeLocker, ISafe} from "src/interfaces/ISafeLocker.sol";
import {Enum} from "@safe/contracts/Safe.sol";

contract YbVoterTest is Test {
    YbVoter internal ybVoter;
    address internal immutable authorizedAddress = makeAddr("caller");
    address internal immutable unauthorizedAddress = makeAddr("alice");

    function setUp() public virtual {
        vm.createSelectFork(vm.rpcUrl("mainnet"), 23_869_423);

        // Deploy the gateway
        address gateway = address(YbLocker.LOCKER);

        // Deploy the voter
        ybVoter = new YbVoter(gateway);

        address locker = ybVoter.LOCKER();

        // Set this contract the permission to interact with the voter
        ybVoter.setPermission(authorizedAddress, VoterPermissionManager.Permission.GAUGES_ONLY);

        // Add the safe module 
        _enableModule(locker, address(ybVoter));

        // Labels the important addresses
        vm.label(address(ybVoter), "ybVoter");
        vm.label(gateway, "gateway");
        vm.label(locker, "locker");
    }

    function testVote() public {
        uint256 nbGauges = 2;
        address[] memory _gauges = new address[](nbGauges);
        uint256[] memory _weights = new uint256[](nbGauges);

        _gauges[0] = 0xbc56e3edB67b56d598aCE07668b138815F45d7aa;
        _gauges[1] = 0xf3081A2eB8927C0462864EC3FdbE927C842A0893;

        _weights[0] = 5000;
        _weights[1] = 5000;

        // Vote with the Safe Module
        vm.prank(authorizedAddress);
        ybVoter.voteGauges(_gauges, _weights);
        vm.stopPrank();

        // Check if the vote is applied
        IYbGaugeController gc = IYbGaugeController(YbProtocol.GAUGE_CONTROLLER);
        uint256 sumPower = 0;
        for(uint256 i = 0; i < nbGauges; i++) {
            address gauge = _gauges[i];
            (,,uint256 power,) = gc.vote_user_slopes(YbLocker.LOCKER, gauge);

            assertEq(power, _weights[i], "Invalid final state");

            sumPower += power;
        }

        assertEq(sumPower, 10_000);
    }

    function testUnauthorizeVote() public {
        uint256 nbGauges = 2;
        address[] memory _gauges = new address[](nbGauges);
        uint256[] memory _weights = new uint256[](nbGauges);

        _gauges[0] = 0xbc56e3edB67b56d598aCE07668b138815F45d7aa;
        _gauges[1] = 0xf3081A2eB8927C0462864EC3FdbE927C842A0893;

        _weights[0] = 5000;
        _weights[1] = 5000;

        // Vote with the Safe Module
        vm.prank(unauthorizedAddress);
        vm.expectRevert();
        ybVoter.voteGauges(_gauges, _weights);
        vm.stopPrank();

        // Check if the vote is applied
        IYbGaugeController gc = IYbGaugeController(YbProtocol.GAUGE_CONTROLLER);
        uint256 sumPower = 0;
        for(uint256 i = 0; i < nbGauges; i++) {
            address gauge = _gauges[i];
            (,,uint256 power,) = gc.vote_user_slopes(YbLocker.LOCKER, gauge);

            assertEq(power, 0, "Invalid final state");

            sumPower += power;
        }

        assertEq(sumPower, 0);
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
}
