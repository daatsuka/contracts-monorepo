// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

import {RouterBaseTest} from "test/router/unit/RouterBaseTest.t.sol";

contract Router__getters is RouterBaseTest {
    function test_ReturnsTheOwner() external view {
        // it returns the owner
        assertEq(router.owner(), owner);
    }
}
