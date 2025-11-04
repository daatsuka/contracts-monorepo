// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import {Script} from "forge-std/src/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeProxyFactory} from "@safe/contracts/proxies/SafeProxyFactory.sol";
import {Safe, Enum} from "@safe/contracts/Safe.sol";

import {Common} from "@address-book/src/CommonEthereum.sol";
import {DAO} from "@address-book/src/DaoEthereum.sol";
import {YieldBasisProtocol} from "@address-book/src/YieldBasisEthereum.sol";

import {YieldBasisDepositor} from "src/integrations/yieldbasis/Depositor.sol";
import {YieldBasisFallbackHandler} from "src/utils/YieldBasisFallbackHandler.sol";
import {sdToken as SdToken} from "src/SDToken.sol";
import {ISafe} from "src/interfaces/ISafe.sol";
import {ISafeLocker} from "src/interfaces/ISafeLocker.sol";

contract Deploy is Script {
    address internal locker;
    address internal sdYB;
    address internal depositor;
    address internal fallbackHandler;

    SafeProxyFactory internal safeProxyFactory = SafeProxyFactory(Common.SAFE_PROXY_FACTORY);
    address internal safeSingleton = Common.SAFE_L2_SINGLETON;
    address internal deployer =0x000755Fbe4A24d7478bfcFC1E561AfCE82d1ff62; 

    function run() public {
        vm.createSelectFork("mainnet");
        vm.startBroadcast(deployer);

        locker = _deploySafeLocker();

        sdYB = address(new SdToken("Stake DAO YieldBasis Token", "sdYB"));

        depositor = address(
            new YieldBasisDepositor(
                YieldBasisProtocol.YB,
                locker,
                sdYB,
                locker,
                YieldBasisProtocol.VE_YB
            )
        );

        fallbackHandler = address(new YieldBasisFallbackHandler(depositor, YieldBasisProtocol.VE_YB, locker));

        SdToken(sdYB).setOperator(depositor);
        YieldBasisDepositor(depositor).setFallbackHandler(fallbackHandler);

        _safeEnableModule(depositor);
        _safeSetFallbackHandler(fallbackHandler);
        _safeApproveYieldBasis();

        YieldBasisDepositor(depositor).transferGovernance(DAO.GOVERNANCE);

        _safeTransferSafeOwnershipToGovernance();

        vm.stopBroadcast();
    }

    function _deploySafeLocker() internal returns (address _locker) {
        address[] memory owners = new address[](1);
        owners[0] = deployer;

        bytes memory initializer = abi.encodeWithSelector(
            Safe.setup.selector,
            owners,
            uint256(1),
            address(0),
            abi.encodePacked(),
            address(0),
            address(0),
            uint256(0),
            address(0)
        );

        uint256 saltNonce = uint256(keccak256(abi.encodePacked(deployer, block.timestamp)));
        _locker = address(safeProxyFactory.createProxyWithNonce(safeSingleton, initializer, saltNonce));
    }

    function _safeEnableModule(address module) internal {
        ISafeLocker(locker)
            .execTransaction(
                locker,
                0,
                abi.encodeWithSelector(ISafe.enableModule.selector, module),
                Enum.Operation.Call,
                0,
                0,
                0,
                address(0),
                payable(0),
                _buildSignature()
            );
    }

    function _safeSetFallbackHandler(address handler) internal {
        ISafeLocker(locker)
            .execTransaction(
                locker,
                0,
                abi.encodeWithSelector(ISafe.setFallbackHandler.selector, handler),
                Enum.Operation.Call,
                0,
                0,
                0,
                address(0),
                payable(0),
                _buildSignature()
            );
    }

    function _safeApproveYieldBasis() internal {
        ISafeLocker(locker)
            .execTransaction(
                YieldBasisProtocol.YB,
                0,
                abi.encodeWithSelector(IERC20.approve.selector, YieldBasisProtocol.VE_YB, type(uint256).max),
                Enum.Operation.Call,
                0,
                0,
                0,
                address(0),
                payable(0),
                _buildSignature()
            );
    }

    function _safeTransferSafeOwnershipToGovernance() internal {
        ISafeLocker(locker)
            .execTransaction(
                locker,
                0,
                abi.encodeWithSelector(ISafe.addOwnerWithThreshold.selector, DAO.GOVERNANCE, uint256(1)),
                Enum.Operation.Call,
                0,
                0,
                0,
                address(0),
                payable(0),
                _buildSignature()
            );

        ISafeLocker(locker)
            .execTransaction(
                locker,
                0,
                abi.encodeWithSelector(ISafe.removeOwner.selector, DAO.GOVERNANCE, deployer, uint256(1)),
                Enum.Operation.Call,
                0,
                0,
                0,
                address(0),
                payable(0),
                _buildSignature()
            );
    }

    function _buildSignature() internal view returns (bytes memory) {
        return abi.encodePacked(uint256(uint160(deployer)), uint8(0), uint256(1));
    }
}
