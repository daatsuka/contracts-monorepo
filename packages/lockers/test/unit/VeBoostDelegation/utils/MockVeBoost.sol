// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

contract MockVeBoost {
    mapping(address => uint256) public delegableBalances;

    // Track boost calls for verification
    struct BoostCall {
        address to;
        uint256 amount;
        uint256 endtime;
        address from;
    }
    BoostCall[] public boostCalls;

    // Track permit calls
    struct PermitCall {
        address owner;
        address spender;
        uint256 value;
        uint256 deadline;
        uint8 v;
        bytes32 r;
        bytes32 s;
    }
    PermitCall[] public permitCalls;

    function boost(address _to, uint256 _amount, uint256 _endtime, address _from) external {
        boostCalls.push(BoostCall(_to, _amount, _endtime, _from));
    }

    function delegable_balance(address _user) external view returns (uint256) {
        return delegableBalances[_user];
    }

    function permit(
        address _owner,
        address _spender,
        uint256 _value,
        uint256 _deadline,
        uint8 _v,
        bytes32 _r,
        bytes32 _s
    ) external {
        permitCalls.push(PermitCall(_owner, _spender, _value, _deadline, _v, _r, _s));
    }

    // Test helpers
    function setDelegableBalance(address _user, uint256 _amount) external {
        delegableBalances[_user] = _amount;
    }

    function getBoostCallsCount() external view returns (uint256) {
        return boostCalls.length;
    }

    function getPermitCallsCount() external view returns (uint256) {
        return permitCalls.length;
    }
}
