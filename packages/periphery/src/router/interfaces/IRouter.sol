// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IRouterModule} from "src/router/interfaces/IRouterModule.sol";

interface IRouter {
    function execute(bytes[] calldata data) external payable returns (bytes[] memory returnData);
    function setModule(uint8 identifier, address module, bool safe) external;
    function getModule(uint8 identifier) external view returns (IRouterModule module);
    function version() external view returns (string memory version);
}
