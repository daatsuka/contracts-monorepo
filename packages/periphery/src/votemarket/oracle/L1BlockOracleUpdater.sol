// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity 0.8.28;

import "@votemarket/src/interfaces/IOracle.sol";
import "src/votemarket/interfaces/IL1Block.sol";
import "src/votemarket/interfaces/ILaPoste.sol";

/// @notice L2-only module for updating L1 block numbers in Votemarket oracles.
/// Reads from the native L1 block oracle (OP Stack precompile) and can dispatch
/// block data to other L2 chains via LaPoste. Receives cross-chain dispatches
/// only from itself (same CREATE3 address on another L2).
contract L1BlockOracleUpdater {
    ////////////////////////////////////////////////////////////////
    /// STORAGE VARIABLES
    ////////////////////////////////////////////////////////////////

    /// @notice The La Poste cross-chain messaging address.
    address public immutable LA_POSTE;
    /// @notice The native L1 block oracle on this L2 (e.g. 0x4200...0015 on OP Stack). address(0) if not available.
    address public immutable L1_BLOCK_ORACLE;

    /// @notice The governance address.
    address public governance;
    /// @notice Future governance address for two-step transfer.
    address public futureGovernance;
    /// @notice Emergency pause flag.
    bool public paused;

    /// @notice Whitelist of chain IDs allowed to send cross-chain messages.
    mapping(uint256 => bool) public allowedSourceChains;

    /// @notice Whitelist of addresses allowed to call update functions.
    mapping(address => bool) public allowedCallers;

    /// @notice Array of oracle contracts that will be updated.
    IOracle[] public oracles;

    ////////////////////////////////////////////////////////////////
    /// ERRORS
    ////////////////////////////////////////////////////////////////

    error NotLaPoste();
    error WrongSender();
    error L1BlockOracleNotSet();
    error Paused();
    error ZeroAddress();
    error NotGovernance();
    error OracleIndexOutOfBounds();
    error NoOracles();
    error ChainNotAllowed();
    error NotAllowedCaller();

    ////////////////////////////////////////////////////////////////
    /// EVENTS
    ////////////////////////////////////////////////////////////////

    event L1BlockUpdated(uint256 indexed epoch, uint256 blockNumber, bytes32 blockHash, uint256 timestamp);
    event OracleAdded(address indexed oracle);
    event OracleRemoved(address indexed oracle);
    event SetPaused(bool paused);
    event GovernanceTransferred(address indexed newGovernance);
    event GovernanceAccepted(address indexed governance);
    event SourceChainUpdated(uint256 indexed chainId, bool allowed);
    event CallerUpdated(address indexed caller, bool allowed);

    ////////////////////////////////////////////////////////////////
    /// MODIFIERS
    ////////////////////////////////////////////////////////////////

    /// @notice Reverts if the contract is paused.
    modifier whenNotPaused() {
        if (paused) revert Paused();
        _;
    }

    /// @notice Restricts update calls to governance or whitelisted callers.
    modifier onlyAllowedCaller() {
        if (msg.sender != governance && !allowedCallers[msg.sender]) revert NotAllowedCaller();
        _;
    }

    /// @notice Restricts access to La Poste only.
    modifier onlyLaPoste() {
        if (msg.sender != LA_POSTE) revert NotLaPoste();
        _;
    }

    /// @notice Restricts access to the current governance.
    modifier onlyGovernance() {
        if (msg.sender != governance) revert NotGovernance();
        _;
    }

    ////////////////////////////////////////////////////////////////
    /// CONSTRUCTOR
    ////////////////////////////////////////////////////////////////

    /// @notice Initializes the contract.
    /// @param _l1BlockOracle The native L1 block oracle on this L2, or address(0) if unavailable.
    /// @param _laPoste The La Poste cross-chain messaging address.
    /// @param _oracles Initial oracle contract addresses.
    constructor(address _l1BlockOracle, address _laPoste, address[] memory _oracles) {
        if (_laPoste == address(0)) revert ZeroAddress();

        L1_BLOCK_ORACLE = _l1BlockOracle;
        LA_POSTE = _laPoste;
        governance = msg.sender;

        for (uint256 i = 0; i < _oracles.length; i++) {
            if (_oracles[i] == address(0)) revert ZeroAddress();
            oracles.push(IOracle(_oracles[i]));
            emit OracleAdded(_oracles[i]);
        }
    }

    ////////////////////////////////////////////////////////////////
    /// GOVERNANCE
    ////////////////////////////////////////////////////////////////

    /// @notice Adds a new oracle to the update list.
    /// @param _oracle The oracle address to add.
    function addOracle(address _oracle) external onlyGovernance {
        if (_oracle == address(0)) revert ZeroAddress();
        oracles.push(IOracle(_oracle));
        emit OracleAdded(_oracle);
    }

    /// @notice Removes an oracle by index, shifting remaining elements to preserve order.
    /// @param _index The index of the oracle to remove.
    function removeOracle(uint256 _index) external onlyGovernance {
        uint256 len = oracles.length;
        if (_index >= len) revert OracleIndexOutOfBounds();

        address removed = address(oracles[_index]);
        for (uint256 i = _index; i < len - 1; i++) {
            oracles[i] = oracles[i + 1];
        }
        oracles.pop();

        emit OracleRemoved(removed);
    }

    /// @notice Pauses or unpauses the contract.
    /// @param _paused True to pause, false to unpause.
    function setPaused(bool _paused) external onlyGovernance {
        paused = _paused;
        emit SetPaused(_paused);
    }

    /// @notice Sets whether a source chain is allowed to send cross-chain messages.
    /// @param _chainId The chain ID to allow or disallow.
    /// @param _allowed True to allow, false to disallow.
    function setAllowedSourceChain(uint256 _chainId, bool _allowed) external onlyGovernance {
        allowedSourceChains[_chainId] = _allowed;
        emit SourceChainUpdated(_chainId, _allowed);
    }

    /// @notice Sets whether an address is allowed to call update functions.
    /// @param _caller The address to allow or disallow.
    /// @param _allowed True to allow, false to disallow.
    function setAllowedCaller(address _caller, bool _allowed) external onlyGovernance {
        if (_caller == address(0)) revert ZeroAddress();
        allowedCallers[_caller] = _allowed;
        emit CallerUpdated(_caller, _allowed);
    }

    /// @notice Proposes a new governance address.
    /// @param _futureGovernance The proposed governance address.
    function transferGovernance(address _futureGovernance) external onlyGovernance {
        if (_futureGovernance == address(0)) revert ZeroAddress();
        futureGovernance = _futureGovernance;
        emit GovernanceTransferred(_futureGovernance);
    }

    /// @notice Accepts the governance role.
    function acceptGovernance() external {
        if (msg.sender != futureGovernance) revert NotGovernance();
        governance = futureGovernance;
        futureGovernance = address(0);
        emit GovernanceAccepted(msg.sender);
    }

    ////////////////////////////////////////////////////////////////
    /// ORACLE UPDATES
    ////////////////////////////////////////////////////////////////

    /// @notice Reads L1 block data from the native oracle and updates all registered oracles.
    /// @dev Reverts if L1_BLOCK_ORACLE is address(0) (chain has no native oracle).
    /// @return number The L1 block number.
    /// @return hash The L1 block hash.
    /// @return timestamp The L1 block timestamp.
    function updateL1BlockNumber()
        public
        onlyAllowedCaller
        whenNotPaused
        returns (uint256 number, bytes32 hash, uint256 timestamp)
    {
        if (L1_BLOCK_ORACLE == address(0)) revert L1BlockOracleNotSet();

        number = IL1Block(L1_BLOCK_ORACLE).number();
        hash = IL1Block(L1_BLOCK_ORACLE).hash();
        timestamp = IL1Block(L1_BLOCK_ORACLE).timestamp();

        return _updateL1BlockNumber(number, hash, timestamp);
    }

    /// @notice Reads L1 block data and dispatches it to other L2 chains via LaPoste.
    /// @param chainIds The destination chain IDs.
    /// @param additionalGasLimit Additional gas limit for cross-chain messages.
    function updateL1BlockNumberAndDispatch(uint256[] memory chainIds, uint256 additionalGasLimit)
        public
        payable
        onlyAllowedCaller
        whenNotPaused
    {
        if (L1_BLOCK_ORACLE == address(0)) revert L1BlockOracleNotSet();

        uint256 number = IL1Block(L1_BLOCK_ORACLE).number();
        bytes32 hash = IL1Block(L1_BLOCK_ORACLE).hash();
        uint256 timestamp = IL1Block(L1_BLOCK_ORACLE).timestamp();

        _updateL1BlockNumber(number, hash, timestamp);

        if (chainIds.length > 0) {
            _dispatchMessage(chainIds, number, hash, timestamp, additionalGasLimit);
        }
    }

    /// @notice Receives block data from the same contract on another L2 via LaPoste.
    /// @param sender The address that sent the cross-chain message (must be address(this)).
    /// @param data The ABI-encoded (blockNumber, blockHash, timestamp).
    function receiveMessage(uint256 chainId, address sender, bytes memory data) external onlyLaPoste whenNotPaused {
        if (!allowedSourceChains[chainId]) revert ChainNotAllowed();
        if (sender != address(this)) revert WrongSender();

        (uint256 _l1BlockNumber, bytes32 _l1BlockHash, uint256 _l1Timestamp) =
            abi.decode(data, (uint256, bytes32, uint256));
        _updateL1BlockNumber(_l1BlockNumber, _l1BlockHash, _l1Timestamp);
    }

    ////////////////////////////////////////////////////////////////
    /// VIEW
    ////////////////////////////////////////////////////////////////

    /// @notice Returns the number of registered oracles.
    function oraclesLength() external view returns (uint256) {
        return oracles.length;
    }

    ////////////////////////////////////////////////////////////////
    /// INTERNAL
    ////////////////////////////////////////////////////////////////

    /// @dev Updates all registered oracles with L1 block data for the computed epoch.
    /// Only writes if no block data exists for the epoch (first write wins).
    function _updateL1BlockNumber(uint256 _l1BlockNumber, bytes32 _l1BlockHash, uint256 _l1Timestamp)
        internal
        returns (uint256 number, bytes32 hash, uint256 timestamp)
    {
        require(oracles.length > 0, NoOracles());
        uint256 epoch = (_l1Timestamp / 1 weeks) * 1 weeks;
        for (uint256 i = 0; i < oracles.length; i++) {
            StateProofVerifier.BlockHeader memory blockData = oracles[i].epochBlockNumber(epoch);
            if (blockData.number == 0) {
                oracles[i].insertBlockNumber(
                    epoch,
                    StateProofVerifier.BlockHeader({
                        number: _l1BlockNumber,
                        stateRootHash: bytes32(0),
                        hash: _l1BlockHash,
                        timestamp: _l1Timestamp
                    })
                );
            }
        }

        StateProofVerifier.BlockHeader memory blockData0 = oracles[0].epochBlockNumber(epoch);
        emit L1BlockUpdated(epoch, blockData0.number, blockData0.hash, blockData0.timestamp);
        return (blockData0.number, blockData0.hash, blockData0.timestamp);
    }

    /// @dev Dispatches block data to other L2 chains via LaPoste.
    function _dispatchMessage(
        uint256[] memory chainIds,
        uint256 number,
        bytes32 hash,
        uint256 timestamp,
        uint256 additionalGasLimit
    ) internal {
        bytes memory data = abi.encode(number, hash, timestamp);
        uint256 numChains = chainIds.length;
        for (uint256 i = 0; i < numChains;) {
            ILaPoste(LA_POSTE).sendMessage{value: msg.value / numChains}(
                ILaPoste.MessageParams({
                    destinationChainId: chainIds[i],
                    to: address(this),
                    tokens: new ILaPoste.Token[](0),
                    payload: data
                }),
                additionalGasLimit,
                msg.sender
            );
            unchecked {
                i++;
            }
        }
    }
}
