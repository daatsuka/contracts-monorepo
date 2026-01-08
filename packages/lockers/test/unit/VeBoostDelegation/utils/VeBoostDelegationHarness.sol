// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {VeBoostDelegation} from "src/common/VeBoostDelegation.sol";

contract VeBoostDelegationHarness is VeBoostDelegation {
    constructor(
        address _lockerProxy,
        address _veBoost,
        address _rewardToken1,
        address _rewardToken2,
        string memory _name,
        string memory _symbol,
        uint256 _startTimestamp
    ) VeBoostDelegation(_lockerProxy, _veBoost, _rewardToken1, _rewardToken2, _name, _symbol, _startTimestamp) {}

    function exposed_boostInternal(uint256 _amount, uint256 _endtime, address _recipient) external {
        _boostInternal(_amount, _endtime, _recipient);
    }

    function exposed_update(uint256 _bias, uint256 _slope, uint256 _endtime, address _user) external {
        _update(_bias, _slope, _endtime, _user);
    }

    function exposed_claim(address _user, address _recipient, address _token) external returns (uint256) {
        return _claim(_user, _recipient, _token);
    }

    function exposed_checkpointRead(address _user) external view returns (Point memory) {
        return _checkpointRead(_user);
    }

    function exposed_checkpointWrite(address _user) external {
        Point memory p = boosts[_user];
        _checkpointWrite(_user, p);
        boosts[_user] = p;
    }

    function exposed_checkpointReward(address _token, bool _force) external {
        _checkpointReward(_token, _force);
    }

    // Direct state access helpers
    function getBoost(address _user) external view returns (uint112 bias, uint112 slope, uint32 ts) {
        Point memory p = boosts[_user];
        return (p.bias, p.slope, p.ts);
    }

    function getSlopeChange(address _user, uint256 _endtime) external view returns (uint256) {
        return slopeChanges[_user][_endtime];
    }

    function getHistoryBoost(address _user, uint256 _week) external view returns (uint256) {
        return historyBoosts[_user][_week];
    }

    function getWeeklyReward(address _token, uint256 _week) external view returns (uint256) {
        return weeklyRewards[_token][_week];
    }

    function getClaimIndex(address _user, address _token) external view returns (uint256) {
        return claimIndex[_user][_token];
    }

    function getLastReward(address _token) external view returns (uint128 balance, uint128 timestamp) {
        RewardData memory rd = lastRewards[_token];
        return (rd.balance, rd.timestamp);
    }
}
