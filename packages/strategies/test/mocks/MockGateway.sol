// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {IModuleManager} from "@interfaces/safe/IModuleManager.sol";

interface SimpleModuleManager {
    function execTransactionFromModule(
        address to,
        uint256 value,
        bytes calldata data,
        IModuleManager.Operation operation
    ) external returns (bool success);

    function execTransactionFromModuleReturnData(
        address to,
        uint256 value,
        bytes calldata data,
        IModuleManager.Operation operation
    ) external returns (bool success, bytes memory returnData);
}

contract MockGateway is SimpleModuleManager {
    address internal locker;

    constructor(address _locker) {
        locker = _locker;
    }

    function execTransactionFromModule(address, uint256 value, bytes calldata data, IModuleManager.Operation)
        external
        override
        returns (bool success)
    {
        (success,) = locker.call{value: value}(data);
    }

    function execTransactionFromModuleReturnData(address, uint256 value, bytes calldata data, IModuleManager.Operation)
        external
        override
        returns (bool success, bytes memory returnData)
    {
        (success, returnData) = locker.call{value: value}(data);
    }
}
