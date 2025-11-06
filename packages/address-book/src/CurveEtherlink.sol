// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity >=0.8.0;

library CurveProtocol {
    address internal constant CRV = 0x004A476B5B76738E34c86C7144554B9d34402F13;
    /// The factory is also the Minter.
    address internal constant FACTORY = 0x41D2c5128A7241EC1f7CE346B162C347C19548B7;
    address internal constant VECRV = 0x5De4EF4879F4fe3bBADF2227D2aC5d0E2D76C895;
}

library CurveLocker {
    address internal constant LOCKER = 0x52f541764E6e90eeBc5c21Ff570De0e2D63766B6;
}


