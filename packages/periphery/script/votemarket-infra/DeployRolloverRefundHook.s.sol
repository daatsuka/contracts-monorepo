// SPDX-License-Identifier: GPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {RolloverRefundHook} from "src/votemarket-infra/hooks/RolloverRefundHook.sol";

interface ICreate3Factory {
    function deployCreate3(bytes32 salt, bytes memory code) external returns (address);
}

contract DeployRolloverRefundHook is Script {
    address public governance = 0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765;

    address public CRV_VOTEMARKET = 0x8c2c5A295450DDFf4CB360cA73FCCC12243D14D9;
    address public BAL_VOTEMARKET = 0xDD2FaD5606cD8ec0c3b93Eb4F9849572b598F4c7;
    address public FXN_VOTEMARKET = 0x155a7Cf21F8853c135BdeBa27FEA19674C65F2b4;
    address public YB_VOTEMARKET = 0x9Babb77562AeBDD19930b5bd9396B06636f6dDd6;
    address public PENDLE_VOTEMARKET = 0x105694FC5204787eD571842671d1262A54a8135B;

    address public constant CREATE3_FACTORY = address(0xba5Ed099633D3B313e4D5F7bdc1305d3c28ba5Ed);

    /// @notice Default rollover threshold (refund on last period only)
    uint256 public constant ROLLOVER_THRESHOLD = 1;

    string[] public chains = ["arbitrum", "optimism", "base", "polygon"];

    function run() public {
        // Generate a random seed for the deterministic deployment of the protocol
        bytes8 randomSeed = bytes8(uint64(vm.randomUint()));

        // This prefix is the same for all the deployments across all chains.
        string memory saltPrefix =
            string.concat("STAKEDAO.VOTEMARKET.V2.COMMON.", vm.toString(abi.encodePacked(randomSeed)), ".");

        // This is the salt for the deployment of the rollover refund hook.
        bytes32 salt = keccak256(abi.encodePacked(saltPrefix, type(RolloverRefundHook).name));

        for (uint256 i = 0; i < chains.length; i++) {
            vm.createSelectFork(vm.rpcUrl(chains[i]));
            bytes memory initCode =
                abi.encodePacked(type(RolloverRefundHook).creationCode, abi.encode(msg.sender, ROLLOVER_THRESHOLD));

            vm.startBroadcast();
            address rolloverRefundHook = ICreate3Factory(CREATE3_FACTORY).deployCreate3(salt, initCode);

            RolloverRefundHook(rolloverRefundHook).enableVotemarket(CRV_VOTEMARKET);
            RolloverRefundHook(rolloverRefundHook).enableVotemarket(BAL_VOTEMARKET);
            RolloverRefundHook(rolloverRefundHook).enableVotemarket(FXN_VOTEMARKET);
            RolloverRefundHook(rolloverRefundHook).enableVotemarket(YB_VOTEMARKET);
            RolloverRefundHook(rolloverRefundHook).enableVotemarket(PENDLE_VOTEMARKET);

            RolloverRefundHook(rolloverRefundHook).transferGovernance(governance);

            vm.stopBroadcast();
        }
    }
}