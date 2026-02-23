// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {ILocker} from "src/interfaces/ILocker.sol";
import {BalancerVoter} from "src/integrations/balancer/BalancerVoter.sol";
import {VoterPermissionManager} from "src/VoterPermissionManager.sol";
import {MockGateway} from "test/common/MockGateway.sol";
import {BalancerStrategy, BalancerLocker} from "@address-book/src/BalancerEthereum.sol";
import {Core} from "@address-book/src/SDBase.sol";
import {ISafeLocker, ISafe} from "src/interfaces/ISafeLocker.sol";
import {Enum} from "@safe/contracts/Safe.sol";

interface CurveGaugeController {
    function last_user_vote(address, address) external view returns (uint256);
}

contract BalancerVoterTest is Test {
    address internal immutable DAO = address(0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62);
    BalancerVoter internal balancerVoter;
    address internal immutable authorizedAddress = makeAddr("caller");

    function setUp() public virtual {
        vm.createSelectFork(vm.rpcUrl("mainnet"), 24177169);

         // Deploy the gateway
        address gateway = address(BalancerStrategy.GATEWAY);

        // Deploy the voter
        balancerVoter = new BalancerVoter(gateway);

        address locker = balancerVoter.LOCKER();

        // Set this contract the permission to interact with the voter
        balancerVoter.setPermission(authorizedAddress, VoterPermissionManager.Permission.GAUGES_ONLY);

        // Add the safe module 
        _enableModule(gateway, address(balancerVoter));

        // Labels the important addresses
        vm.label(address(balancerVoter), "balancerVoter");
        vm.label(gateway, "gateway");
        vm.label(locker, "locker");
    }

    function testBalancerVoter() public {
        uint256 nbGauges = 22;
        address[] memory gaugeAddresses = new address[](nbGauges);
        uint256[] memory weights = new uint256[](nbGauges);

        // Init gauge addresses
        gaugeAddresses[0] = address(0xDc2Df969EE5E66236B950F5c4c5f8aBe62035df2);
        gaugeAddresses[1] = address(0x80CD37A62A8A58C4Cbf64003410c5cCC4d01519f);
        gaugeAddresses[2] = address(0xbf65b3fA6c208762eD74e82d4AEfCDDfd0323648);
        gaugeAddresses[3] = address(0x15C84754c7445D0DF6c613f1490cA07654347c1B);
        gaugeAddresses[4] = address(0xf8C85bd74FeE26831336B51A90587145391a27Ba);
        gaugeAddresses[5] = address(0xe77D45b5dE97aC7717E4EdE6bE16E3D805fF02A5);
        gaugeAddresses[6] = address(0xF22c4C0093a13c193A3162d5B50bC92a8ECB58ef);
        gaugeAddresses[7] = address(0xA00DB7d9c465e95e4AA814A9340B9A161364470a);
        gaugeAddresses[8] = address(0xD449Efa0A587f2cb6BE3AE577Bc167a774525810);
        gaugeAddresses[9] = address(0x5aF3B93Fb82ab8691b82a09CBBae7b8D3eB5Ac11);
        gaugeAddresses[10] = address(0x0d1b58fB1fC10F2160178DE1eAE2d520335ee372);
        gaugeAddresses[11] = address(0x5C0F23A5c1be65Fa710d385814a7Fd1Bda480b1C);
        gaugeAddresses[12] = address(0xd75026F8723b94d9a360A282080492d905c6A558);
        gaugeAddresses[13] = address(0x275dF57d2B23d53e20322b4bb71Bf1dCb21D0A00);
        gaugeAddresses[14] = address(0x0021e01B9fAb840567a8291b864fF783894EabC6);
        gaugeAddresses[15] = address(0x1e916950A659Da9813EE34479BFf04C732E03deb);
        gaugeAddresses[16] = address(0x0312AA8D0BA4a1969Fddb382235870bF55f7f242);
        gaugeAddresses[17] = address(0xf7B0751Fea697cf1A541A5f57D11058a8fB794ee);
        gaugeAddresses[18] = address(0xf720e9137baa9C7612e6CA59149a5057ab320cFa);
        gaugeAddresses[19] = address(0x9965713498c74aee49cEf80B2195461F188F24f8);
        gaugeAddresses[20] = address(0x84f7F5cD2218f31B750E7009Bb6fD34e0b945DaC);
        gaugeAddresses[21] = address(0x79eF6103A513951a3b25743DB509E267685726B7);

        // Init weights
        for (uint256 i = 0; i < nbGauges; i++) {
            weights[i] = 0;
        }

        vm.prank(authorizedAddress);
        balancerVoter.voteGauges(gaugeAddresses, weights);

        // Check votes
        for (uint256 i; i < nbGauges; i++) {
            assertTrue(checkBasicVotes(balancerVoter.CONTROLLER(), balancerVoter.LOCKER(), gaugeAddresses[i]));
        }
    }

    function checkBasicVotes(address gc, address locker, address gauge) internal view returns (bool) {
        uint256 last_vote = CurveGaugeController(gc).last_user_vote(locker, gauge);
        return last_vote == block.timestamp;
    }

    /// @notice Enable a module in the Gateway.
    function _enableModule(address _gateway, address _module) internal {
        vm.prank(DAO);
        ISafeLocker(BalancerStrategy.GATEWAY)
            .execTransaction(
                _gateway,
                0,
                abi.encodeWithSelector(ISafe.enableModule.selector, _module),
                Enum.Operation.Call,
                0,
                0,
                0,
                address(0),
                payable(0),
                abi.encodePacked(uint256(uint160(DAO)), uint8(0), uint256(1))
            );
    }
}
