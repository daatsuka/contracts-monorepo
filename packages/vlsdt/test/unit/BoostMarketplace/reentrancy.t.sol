// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {Test} from "forge-std/src/Test.sol";
import {BoostMarketplace} from "src/BoostMarketplace.sol";
import {IBoostMarketplace} from "src/interfaces/IBoostMarketplace.sol";
import {IvlBoost} from "src/interfaces/IvlBoost.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @dev Attack type enum for ReentrantvlBoost
enum AttackType {
    None,
    FillListing,
    AcceptOffer,
    CancelListing,
    UpdateListing,
    CreateListing,
    CancelOffer
}

/// @dev Malicious boost registry that attempts reentrancy during boost()
contract ReentrantvlBoost is IvlBoost {
    BoostMarketplace public marketplace;
    AttackType public attackType;
    uint256 public targetId;
    bool public attacked;

    mapping(address => uint256) public delegableBalances;
    mapping(address => mapping(address => bool)) public operators;

    function setMarketplace(address _marketplace) external {
        marketplace = BoostMarketplace(_marketplace);
    }

    function setDelegableBalance(address account, uint256 balance) external {
        delegableBalances[account] = balance;
    }

    /// @notice IvlBoost: Set operator approval for msg.sender
    function setOperator(address operator, bool approved) external override {
        operators[msg.sender][operator] = approved;
    }

    function armAttack(AttackType _attackType, uint256 _targetId) external {
        attackType = _attackType;
        targetId = _targetId;
        attacked = false;
    }

    function disarm() external {
        attackType = AttackType.None;
        attacked = false;
    }

    function boost(address, uint256, uint256, address) external override {
        if (attacked) return;
        attacked = true;

        if (attackType == AttackType.FillListing) {
            marketplace.fillListing(targetId, 1e18, 1, type(uint256).max, address(0));
        } else if (attackType == AttackType.AcceptOffer) {
            marketplace.acceptOffer(targetId, 1e18, 0);
        } else if (attackType == AttackType.CancelListing) {
            marketplace.cancelListing(targetId);
        } else if (attackType == AttackType.UpdateListing) {
            marketplace.updateListing(targetId, 5e18, 50e6);
        } else if (attackType == AttackType.CancelOffer) {
            marketplace.cancelOffer(targetId);
        } else if (attackType == AttackType.CreateListing) {
            marketplace.createListing(1e18, 100e6, 1, address(0x1), 0);
        }
    }

    function delegableBalance(address account) external view override returns (uint256) {
        return delegableBalances[account];
    }

    function isOperator(address delegator, address operator) external view override returns (bool) {
        return operators[delegator][operator];
    }

    function delegatedOut(address) external pure override returns (uint256) {
        return 0;
    }

    function delegatedIn(address) external pure override returns (uint256) {
        return 0;
    }

    function checkpointUser(address) external override {
        // No-op in malicious mock
    }

    function MAX_DURATION_WEEKS() external pure override returns (uint256) {
        return 52;
    }

    // --- ERC20 stubs ---

    function name() external pure override returns (string memory) {
        return "Vote-Locked SDT Boost";
    }

    function symbol() external pure override returns (string memory) {
        return "vlBoost";
    }

    function decimals() external pure override returns (uint8) {
        return 18;
    }

    function totalSupply() external pure override returns (uint256) {
        return 0;
    }

    function balanceOf(address) external pure override returns (uint256) {
        return 0;
    }

    function adjusted_balance_of(address) external pure override returns (uint256) {
        return 0;
    }

    function allowance(address, address) external pure override returns (uint256) {
        return 0;
    }

    function transfer(address, uint256) external pure override returns (bool) {
        revert NON_TRANSFERABLE();
    }

    function transferFrom(address, address, uint256) external pure override returns (bool) {
        revert NON_TRANSFERABLE();
    }

    function approve(address, uint256) external pure override returns (bool) {
        revert NON_TRANSFERABLE();
    }
}

/// @dev Malicious ERC20 that attempts reentrancy on transfer
contract ReentrantERC20 is ERC20 {
    BoostMarketplace public marketplace;
    bool public attackOnTransfer;
    bool public attackOnTransferFrom;
    uint256 public listingIdToCreate;
    uint256 public offerIdToCancel;
    bool public attacked;

    constructor() ERC20("Malicious", "MAL") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function setMarketplace(address _marketplace) external {
        marketplace = BoostMarketplace(_marketplace);
    }

    function armTransferAttack(uint256 _offerIdToCancel) external {
        attackOnTransfer = true;
        offerIdToCancel = _offerIdToCancel;
        attacked = false;
    }

    function armTransferFromAttack(uint256 _listingIdToCreate) external {
        attackOnTransferFrom = true;
        listingIdToCreate = _listingIdToCreate;
        attacked = false;
    }

    function disarm() external {
        attackOnTransfer = false;
        attackOnTransferFrom = false;
    }

    function transfer(address to, uint256 amount) public override returns (bool) {
        if (attackOnTransfer && !attacked) {
            attacked = true;
            // Attempt reentrant call during cancelOffer refund
            marketplace.cancelOffer(offerIdToCancel);
        }
        return super.transfer(to, amount);
    }

    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        if (attackOnTransferFrom && !attacked) {
            attacked = true;
            // Attempt reentrant call during createOffer escrow
            marketplace.createOffer(1e18, 100e6, 1, address(this), block.timestamp + 7 days, address(0));
        }
        return super.transferFrom(from, to, amount);
    }
}

contract BoostMarketplace__Reentrancy is Test {
    BoostMarketplace public marketplace;
    ReentrantvlBoost public maliciousRegistry;
    ReentrantERC20 public maliciousToken;

    address public governance = makeAddr("governance");
    address public feeCollector = makeAddr("feeCollector");
    address public attacker = makeAddr("attacker");
    address public seller = makeAddr("seller");
    address public buyer = makeAddr("buyer");

    uint256 constant MIN_ORDER_AMOUNT = 1e18;
    uint256 constant MIN_FILL_AMOUNT = 0.1e18;
    uint256 constant MAX_DURATION_WEEKS = 52;

    function setUp() public {
        // Deploy malicious registry
        maliciousRegistry = new ReentrantvlBoost();

        // Deploy marketplace with malicious registry
        marketplace = new BoostMarketplace(
            address(maliciousRegistry), governance, feeCollector, MIN_ORDER_AMOUNT, MIN_FILL_AMOUNT, MAX_DURATION_WEEKS
        );

        maliciousRegistry.setMarketplace(address(marketplace));

        // Deploy malicious token
        maliciousToken = new ReentrantERC20();
        maliciousToken.setMarketplace(address(marketplace));

        // Setup: set fee
        vm.prank(governance);
        marketplace.setFee(100);
    }

    function _setupSeller(address _seller, uint256 balance) internal {
        vm.prank(_seller);
        maliciousRegistry.setOperator(address(marketplace), true);
        maliciousRegistry.setDelegableBalance(_seller, balance);
    }

    function _setupBuyer(address _buyer, uint256 amount) internal {
        maliciousToken.mint(_buyer, amount);
        vm.prank(_buyer);
        maliciousToken.approve(address(marketplace), type(uint256).max);
    }

    // --- fillListing reentrancy ---

    function test_RevertGiven_ReentrancyOnFillListing() external {
        // Create a listing
        _setupSeller(seller, 10e18);
        vm.prank(seller);
        uint256 listingId = marketplace.createListing(10e18, 100e6, 4, address(maliciousToken), 0);

        // Arm the attack - when boost() is called, it will try to re-enter fillListing
        maliciousRegistry.armAttack(AttackType.FillListing, listingId);

        // Setup buyer
        uint256 maxEffDur = 2 * 7 days + (7 days - 1);
        uint256 totalPayment = 5e18 * 100e6 * maxEffDur / 7 days / 1e18;
        _setupBuyer(buyer, totalPayment);

        // The fillListing should revert due to reentrancy guard
        vm.prank(buyer);
        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        marketplace.fillListing(listingId, 5e18, 2, type(uint256).max, address(0));
    }

    // --- acceptOffer reentrancy ---

    function test_RevertGiven_ReentrancyOnAcceptOffer() external {
        // Create an offer
        uint256 maxEffDur4 = 4 * 7 days + (7 days - 1);
        uint256 totalEscrow = 10e18 * 100e6 * maxEffDur4 / 7 days / 1e18;
        _setupBuyer(buyer, totalEscrow);
        vm.prank(buyer);
        uint256 offerId =
            marketplace.createOffer(10e18, 100e6, 4, address(maliciousToken), block.timestamp + 7 days, address(0));

        // Arm the attack - when boost() is called, it will try to re-enter acceptOffer
        maliciousRegistry.armAttack(AttackType.AcceptOffer, offerId);

        // Setup seller
        _setupSeller(seller, 10e18);

        // The acceptOffer should revert due to reentrancy guard
        vm.prank(seller);
        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        marketplace.acceptOffer(offerId, 5e18, 0);
    }

    // --- Cross-function reentrancy: fillListing -> cancelListing ---

    function test_RevertGiven_ReentrancyFillListingToCancelListing() external {
        // Create a listing
        _setupSeller(seller, 10e18);
        vm.prank(seller);
        uint256 listingId = marketplace.createListing(10e18, 100e6, 4, address(maliciousToken), 0);

        // Arm attack: during fillListing's boost() call, try to cancel the listing
        maliciousRegistry.armAttack(AttackType.CancelListing, listingId);

        // Setup buyer
        uint256 maxEffDur2 = 2 * 7 days + (7 days - 1);
        uint256 totalPayment = 5e18 * 100e6 * maxEffDur2 / 7 days / 1e18;
        _setupBuyer(buyer, totalPayment);

        // The fillListing should revert due to reentrancy guard
        vm.prank(buyer);
        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        marketplace.fillListing(listingId, 5e18, 2, type(uint256).max, address(0));
    }

    // --- Cross-function reentrancy: fillListing -> updateListing ---

    function test_RevertGiven_ReentrancyFillListingToUpdateListing() external {
        // Create a listing
        _setupSeller(seller, 10e18);
        vm.prank(seller);
        uint256 listingId = marketplace.createListing(10e18, 100e6, 4, address(maliciousToken), 0);

        // Arm attack: during fillListing's boost() call, try to update the listing
        maliciousRegistry.armAttack(AttackType.UpdateListing, listingId);

        // Setup buyer
        uint256 maxEffDur2 = 2 * 7 days + (7 days - 1);
        uint256 totalPayment = 5e18 * 100e6 * maxEffDur2 / 7 days / 1e18;
        _setupBuyer(buyer, totalPayment);

        // The fillListing should revert due to reentrancy guard
        vm.prank(buyer);
        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        marketplace.fillListing(listingId, 5e18, 2, type(uint256).max, address(0));
    }

    // --- Cross-function reentrancy: acceptOffer -> cancelOffer ---

    function test_RevertGiven_ReentrancyAcceptOfferToCancelOffer() external {
        // Create an offer
        uint256 maxEffDur4 = 4 * 7 days + (7 days - 1);
        uint256 totalEscrow = 10e18 * 100e6 * maxEffDur4 / 7 days / 1e18;
        _setupBuyer(buyer, totalEscrow);
        vm.prank(buyer);
        uint256 offerId =
            marketplace.createOffer(10e18, 100e6, 4, address(maliciousToken), block.timestamp + 7 days, address(0));

        // Arm attack: during acceptOffer's boost() call, try to cancel the offer
        maliciousRegistry.armAttack(AttackType.CancelOffer, offerId);

        // Setup seller
        _setupSeller(seller, 10e18);

        // The acceptOffer should revert due to reentrancy guard
        vm.prank(seller);
        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        marketplace.acceptOffer(offerId, 5e18, 0);
    }

    // --- cancelOffer reentrancy (via token transfer callback) ---

    function test_RevertGiven_ReentrancyOnCancelOffer() external {
        // Create two offers
        uint256 maxEffDur4 = 4 * 7 days + (7 days - 1);
        uint256 totalEscrow = 10e18 * 100e6 * maxEffDur4 / 7 days / 1e18;
        _setupBuyer(buyer, totalEscrow * 2);

        vm.prank(buyer);
        uint256 offerId1 =
            marketplace.createOffer(10e18, 100e6, 4, address(maliciousToken), block.timestamp + 7 days, address(0));

        vm.prank(buyer);
        uint256 offerId2 =
            marketplace.createOffer(10e18, 100e6, 4, address(maliciousToken), block.timestamp + 7 days, address(0));

        // Arm the attack - when the refund transfer happens, try to cancel another offer
        maliciousToken.armTransferAttack(offerId2);

        // The cancelOffer should revert due to reentrancy guard
        vm.prank(buyer);
        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        marketplace.cancelOffer(offerId1);
    }

    // --- createOffer reentrancy (via token transferFrom callback) ---

    function test_RevertGiven_ReentrancyOnCreateOffer() external {
        // Setup buyer with tokens and approval
        uint256 maxEffDur4 = 4 * 7 days + (7 days - 1);
        uint256 totalEscrow = 10e18 * 100e6 * maxEffDur4 / 7 days / 1e18;
        _setupBuyer(buyer, totalEscrow * 2);

        // Arm the attack - when transferFrom happens, try to create another offer
        maliciousToken.armTransferFromAttack(0); // doesn't matter, just triggers re-entry

        // The createOffer should revert due to reentrancy guard
        vm.prank(buyer);
        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        marketplace.createOffer(10e18, 100e6, 4, address(maliciousToken), block.timestamp + 7 days, address(0));
    }
}
