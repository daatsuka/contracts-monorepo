// SPDX-License-Identifier: BUSL-1.1
  pragma solidity 0.8.28;

  import {IERC20, SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
  import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";

  import {IProtocolController} from "src/interfaces/IProtocolController.sol";
  import {IRewardReceiver} from "src/interfaces/IRewardReceiver.sol";

  /// @title RewardRouter
  /// @notice Simple permissioned gateway that allows allowlisted addresses to route rewards
  ///         from RewardReceivers to either Merkle distributor or back to vault distribution.
  contract RewardRouter {
      using SafeERC20 for IERC20;
      using SafeCast for uint256;

      //////////////////////////////////////////////////////
      // --- ERRORS
      //////////////////////////////////////////////////////

      error NoRewards();
      error InvalidLength();
      error Unauthorized();
      error InvalidMerkleDistributor();

      //////////////////////////////////////////////////////
      // --- IMMUTABLES / CONSTANTS
      //////////////////////////////////////////////////////

      IProtocolController public immutable PROTOCOL_CONTROLLER;

      //////////////////////////////////////////////////////
      // --- STORAGE
      //////////////////////////////////////////////////////

      address public merkleDistributor;

      //////////////////////////////////////////////////////
      // --- EVENTS
      //////////////////////////////////////////////////////

      event MerkleDistributorUpdated(address indexed oldDistributor, address indexed newDistributor);

      //////////////////////////////////////////////////////
      // --- MODIFIERS
      //////////////////////////////////////////////////////

      /// @notice Restricts function access to addresses allowed by ProtocolController
      modifier onlyAllowed() {
          require(
              PROTOCOL_CONTROLLER.allowed(address(this), msg.sender, msg.sig),
              Unauthorized()
          );
          _;
      }

      //////////////////////////////////////////////////////
      // --- CONSTRUCTOR
      //////////////////////////////////////////////////////

      constructor(address _protocolController, address _merkleDistributor) {
          PROTOCOL_CONTROLLER = IProtocolController(_protocolController);
          merkleDistributor = _merkleDistributor;
      }

      //////////////////////////////////////////////////////
      // --- ROUTING FUNCTIONS
      //////////////////////////////////////////////////////

      /// @notice Route rewards from a gauge's receiver to Merkle distributor
      /// @param gauge The gauge address whose receiver to pull from
      /// @param token The reward token to route
      /// @return amount Amount of tokens routed
      function routeToMerkle(address gauge, address token) external onlyAllowed returns (uint128 amount) {
          require(merkleDistributor != address(0), InvalidMerkleDistributor());
          IRewardReceiver receiver = IRewardReceiver(PROTOCOL_CONTROLLER.rewardReceiver(gauge));
          return _routeToMerkle(receiver, token);
      }

      /// @notice Route rewards from a gauge's receiver to its vault (streaming distribution)
      /// @param gauge The gauge address whose receiver to pull from
      /// @param token The reward token to route
      function routeToVault(address gauge, address token) external onlyAllowed {
        IRewardReceiver receiver = IRewardReceiver(PROTOCOL_CONTROLLER.rewardReceiver(gauge));
        if(token == address(0)) {
          receiver.distributeRewards();
        } else {
            receiver.distributeRewardToken(IERC20(token));
        }
      }



      /// @notice Batch route multiple gauge/token pairs
      /// @param gauges Array of gauge addresses
      /// @param tokens Array of token addresses (must match gauges length)
      /// @param toMerkle Array of booleans indicating routing destination
      function routeBatch(
          address[] calldata gauges,
          address[] calldata tokens,
          bool[] calldata toMerkle
      ) external onlyAllowed {
          require(
              gauges.length == tokens.length && tokens.length == toMerkle.length,
              InvalidLength()
          );

          for (uint256 i = 0; i < gauges.length; i++) {
              IRewardReceiver receiver = IRewardReceiver(
                  PROTOCOL_CONTROLLER.rewardReceiver(gauges[i])
              );

              if (toMerkle[i]) {
                  _routeToMerkle(receiver, tokens[i]);
              } else {
                receiver.distributeRewardToken(IERC20(tokens[i]));
              }
          }
      }

      function _routeToMerkle(IRewardReceiver receiver, address token) internal returns (uint128 amount) {
        amount = receiver.pullRewards(token);
        require(amount > 0, NoRewards());

        IERC20(token).safeTransfer(merkleDistributor, amount);
      }


      //////////////////////////////////////////////////////
      // --- ADMIN FUNCTIONS
      //////////////////////////////////////////////////////

      /// @notice Update the Merkle distributor address
      /// @param _newMerkleDistributor New Merkle distributor address
      /// @dev Only callable by permission setters via ProtocolController
      function setMerkleDistributor(address _newMerkleDistributor) external onlyAllowed {
          address oldDistributor = merkleDistributor;
          merkleDistributor = _newMerkleDistributor;
          emit MerkleDistributorUpdated(oldDistributor, _newMerkleDistributor);
      }
  }