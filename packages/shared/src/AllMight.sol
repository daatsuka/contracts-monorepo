// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity ^0.8.19;

import {VM} from "weiroll/VM.sol";
import {SafeTransferLib} from "solady/src/utils/SafeTransferLib.sol";

/// @title  AllMight
/// @notice Weiroll implementation that allow to do literally anything.
/// @author Stake DAO
/// @custom:contact info@stakedao.org
contract AllMight is VM {

    /// @notice Address of the governance contract.
    address public governance;

    /// @notice Address of the future governance contract.
    address public futureGovernance;

    /// @notice Address authorized to call the execute function.
    mapping(address => bool) public isAllowed;

    ////////////////////////////////////////////////////////////////
    /// --- EVENTS & ERRORS
    ///////////////////////////////////////////////////////////////

    /// @notice Event emitted when a new governance is proposed.
    event GovernanceProposed(address indexed newGovernance);

    /// @notice Event emitted when the governance is changed.
    event GovernanceChanged(address indexed newGovernance);

    /// @notice Event emitted when an address is allowed to execute.
    event AddressAllowed(address indexed allowed);

    /// @notice Event emitted when an address is disallowed from executing.
    event AddressDisallowed(address indexed disallowed);

    /// @notice Event emitted when a weiroll plan is executed.
    event PlanExecuted(address indexed executor, uint256 commandsCount);

    /// @notice Throws if caller is not the governance.
    error GOVERNANCE();

    /// @notice Throws if caller is not allowed.
    error NOT_ALLOWED();

    /// @notice Throws if the length of the tokens and amounts arrays are not equal.
    error WRONG_LENGTH();

    /// @notice Throws if caller is not the contract itself (for self-calls).
    error ONLY_SELF();

    /// @notice Throws if a zero address is provided where non-zero is required.
    error ZERO_ADDRESS();

    ////////////////////////////////////////////////////////////////
    /// --- MODIFIERS
    ///////////////////////////////////////////////////////////////

    modifier onlyGovernance() {
        if (msg.sender != governance) revert GOVERNANCE();
        _;
    }

    modifier onlyAllowed() {
        if (!isAllowed[msg.sender]) revert NOT_ALLOWED();
        _;
    }

    constructor(address _governance) {
        if (_governance == address(0)) revert ZERO_ADDRESS();
        governance = _governance;
        // Allow governance to execute by default
        isAllowed[_governance] = true;
        emit AddressAllowed(_governance);
    }

    ////////////////////////////////////////////////////////////////
    /// --- ADMIN FUNCTIONS
    ///////////////////////////////////////////////////////////////

    /// @notice Allow an address to call the execute function.
    /// @param _address Address to allow.
    function allowAddress(address _address) external onlyGovernance {
        if (_address == address(0)) revert ZERO_ADDRESS();
        isAllowed[_address] = true;
        emit AddressAllowed(_address);
    }

    /// @notice Disallow an address to call the execute function.
    /// @param _address Address to disallow.
    function disallowAddress(address _address) external onlyGovernance {
        if (_address == address(0)) revert ZERO_ADDRESS();
        isAllowed[_address] = false;
        emit AddressDisallowed(_address);
    }

    /// @notice Transfer the governance to a new address.
    /// @param _governance Address of the new governance.
    function transferGovernance(address _governance) external onlyGovernance {
        emit GovernanceProposed(futureGovernance = _governance);
    }

    /// @notice Accept the governance transfer.
    function acceptGovernance() external {
        if (msg.sender != futureGovernance) revert GOVERNANCE();
        emit GovernanceChanged(governance = msg.sender);
        // Clear proposed governance after acceptance
        futureGovernance = address(0);
    }

    /// @notice Withdraw ETH or ERC20 tokens from the contract.
    function withdraw(address[] calldata _tokens, uint256[] calldata _amount, address _recipient)
        external
        onlyGovernance
    {
        if (_recipient == address(0)) revert ZERO_ADDRESS();
        if (_tokens.length != _amount.length) revert WRONG_LENGTH();
        uint256 len = _tokens.length;
        for (uint256 i = 0; i < len; ) {
            if (_tokens[i] == address(0)) {
                SafeTransferLib.safeTransferETH(_recipient, _amount[i]);
            } else {
                SafeTransferLib.safeTransfer(_tokens[i], _recipient, _amount[i]);
            }
            unchecked { ++i; }
        }
    }

    ////////////////////////////////////////////////////////////////
    /// --- EXECUTE FUNCTION
    ///////////////////////////////////////////////////////////////

    /// @notice Execute a list of commands.
    /// @param commands List of commands to execute.
    /// @param state State to execute the commands on.
    function execute(bytes32[] calldata commands, bytes[] memory state)
        external
        payable
        onlyAllowed
        returns (bytes[] memory)
    {
        bytes[] memory out = _execute(commands, state);
        emit PlanExecuted(msg.sender, commands.length);
        return out;
    }

    ////////////////////////////////////////////////////////////////
    /// --- SELF-CALL TRAMPOLINES
    ///////////////////////////////////////////////////////////////

    /// @notice Execute a call with value from within a weiroll plan.
    /// @dev Only callable by the contract itself during plan execution.
    /// @param to Target address to call.
    /// @param value ETH amount to send with the call.
    /// @param data Calldata to send.
    /// @return ret Return data from the call.
    function planCall(address to, uint256 value, bytes calldata data) 
        external 
        returns (bytes memory ret) 
    {
        if (msg.sender != address(this)) revert ONLY_SELF();
        
        (bool success, bytes memory returnData) = to.call{value: value}(data);
        if (!success) {
            // Bubble up the exact revert reason
            assembly { revert(add(returnData, 32), mload(returnData)) }
        }
        return returnData;
    }

    /// @notice Execute a static call from within a weiroll plan.
    /// @dev Only callable by the contract itself during plan execution.
    /// @param to Target address to call.
    /// @param data Calldata to send.
    /// @return ret Return data from the call.
    function planStaticCall(address to, bytes calldata data) 
        external 
        view 
        returns (bytes memory ret) 
    {
        if (msg.sender != address(this)) revert ONLY_SELF();
        
        (bool success, bytes memory returnData) = to.staticcall(data);
        if (!success) {
            // Bubble up the exact revert reason
            assembly { revert(add(returnData, 32), mload(returnData)) }
        }
        return returnData;
    }

    /// @notice Execute a delegatecall from within a weiroll plan.
    /// @dev Only callable by the contract itself during plan execution.
    /// @param to Target address to delegatecall.
    /// @param data Calldata to send.
    /// @return ret Return data from the call.
    function planDelegateCall(address to, bytes calldata data) 
        external 
        returns (bytes memory ret) 
    {
        if (msg.sender != address(this)) revert ONLY_SELF();
        
        (bool success, bytes memory returnData) = to.delegatecall(data);
        if (!success) {
            // Bubble up the exact revert reason
            assembly { revert(add(returnData, 32), mload(returnData)) }
        }
        return returnData;
    }

    receive() external payable {}
}
