# Stake DAO V2 Integration Guide

## Overview

This guide explains how to wire Stake DAO V2 vaults into your smart contracts. It focuses on builders that custody user funds, automate deposits, or aggregate yield across Curve, Balancer, Pendle, and other supported protocols.

Stake DAO V2 offers:
- ERC4626-compliant vaults for predictable deposits and withdrawals
- Instant reward accounting with optional immediate claims
- Modular strategies covering Convex, Aura, Equilibria, and more
- Unified reward management across vaults in the same protocol

## Quick Start

### Essential Concepts

Before diving into code, understand these core concepts:

1. **Dual Reward System:**
   - **Main protocol rewards** (CRV, BAL, etc.) managed by the Accountant contract
   - **Additional rewards** (CVX, LDO, etc.) managed directly by RewardVault contracts

2. **ERC4626 Standard:** All vaults implement the ERC4626 token vault standard for predictable deposit/withdraw behavior

3. **Reward Distribution Modes:**
   - **Checkpoint Mode:** Tracks pending rewards from external protocols without claiming them
   - **Harvest Mode:** Claims rewards from external protocols on every user action for immediate availability

### Integration Steps

1. **Locate Target Vault:** Resolve the RewardVault, underlying asset, and Accountant addresses from the address book or API
2. **Execute Deposits:** Approve the vault to spend the LP token, then call the ERC4626 `deposit()`/`mint()` entrypoints
3. **Manage Rewards:** Claim main rewards through the Accountant, and claim extra rewards directly from the RewardVault

## Reward Harvesting Modes

Stake DAO V2 employs two harvesting modes that determine how rewards from external protocols are processed. While both modes update the reward accounting in identical ways, they differ solely in whether tokens are claimed from the external protocol.

### Checkpoint Mode

In Checkpoint Mode, the system books rewards but leaves the tokens at the external protocol. Users see their accrued balance, yet the Accountant only receives the tokens after a manual harvest. This mode prioritizes gas savings on gas-heavy networks (e.g. mainnet Curve deployments).

### Harvest Mode

Harvest Mode immediately pulls rewards from the external protocol into the Accountant on every qualifying action. Accounting and token transfers happen together, so users can claim straight away at the cost of slightly higher gas per interaction.



### Integration Considerations

When integrating with Stake DAO vaults, the harvesting mode determines how quickly tokens become claimable:

**Reward Availability:**
- Use `accountant.getPendingRewards(vault, user)` to read newly accrued main rewards in both modes
- The function only returns rewards earned since the last checkpoint-triggering action
- For full reward balances, combine the pending amount with the formula in [Reward Calculations](#reward-calculations)



**Checkpoint Mode Handling:**
- Main rewards may require a separate harvest transaction if the Accountant lacks balance
- Schedule periodic harvests or expose a keeper hook so liquidity stays available

**Harvest Mode Handling:**
- Main rewards are available to claim right after any vault interaction

**Determining Vault Mode:**
```solidity
IStrategy.HarvestPolicy mode = vault.POLICY();
```

## Core Interfaces

### RewardVault Interface

The RewardVault is the integration surface. It conforms to ERC4626 and exposes reward helpers:

```solidity
interface IRewardVault is IERC4626 {
    // ERC4626 Standard Functions
    function deposit(uint256 assets, address receiver) external returns (uint256 shares);
    function deposit(uint256 assets, address receiver, address referrer) external returns (uint256 shares);
    function withdraw(uint256 assets, address receiver, address owner) external returns (uint256 shares);

    // Additional Reward Management
    function claim(address[] calldata tokens, address receiver) external returns (uint256[] memory amounts);

    // Reward Query Functions
    function earned(address account, address token) external view returns (uint128);
    function getRewardTokens() external view returns (address[] memory);
}
```

### Accountant Interface

The Accountant manages main protocol rewards and provides cross-vault reward aggregation:

```solidity
interface IAccountant {
    // Reward Claiming
    function claim(address[] calldata gauges, bytes[] calldata harvestData) external;
    function claim(address[] calldata gauges, bytes[] calldata harvestData, address receiver) external;

    // Reward Queries
    function getPendingRewards(address vault, address account) external view returns (uint256);

    // Token Information
    function REWARD_TOKEN() external view returns (address);
}
```

## Integration Examples

### Asset Deposits

```solidity
// Approve vault to spend tokens (1:1 share ratio)
IERC20(asset).approve(rewardVault, amount);

// Execute deposit (1:1 share ratio)
uint256 shares = IRewardVault(rewardVault).deposit(amount, receiver);
```

### Asset Withdrawals

```solidity
// Execute withdrawal (1:1 share ratio)
uint256 assets = IRewardVault(rewardVault).withdraw(amount, receiver, owner);
```

### Reward Claims

**Main Protocol Rewards:**
```solidity
// Configure claim parameters
address[] memory gauges = new address[](1);
gauges[0] = gaugeAddress;

// Option 1: Claim existing rewards (no harvesting)
// Pass empty bytes array to skip harvesting
IAccountant(accountant).claim(gauges, new bytes[](0), receiver);

// Option 2: Harvest and claim in one transaction
// Pass harvestData array with same length as gauges
// This will harvest rewards first, then claim them
bytes[] memory harvestData = new bytes[](1);
harvestData[0] = ""; // Protocol-specific harvest data (empty for basic harvest)
IAccountant(accountant).claim(gauges, harvestData, receiver);
```

**Additional Rewards:**
```solidity
// Retrieve available reward tokens
address[] memory rewardTokens = IRewardVault(rewardVault).getRewardTokens();

// Claim all available rewards
uint256[] memory amounts = IRewardVault(rewardVault).claim(rewardTokens, receiver);
```

## Reward Calculations

### Main Protocol Rewards

`getPendingRewards()` only returns rewards accrued since the last user action. To compute the full balance prior to claiming, use:

```
Total Claimable = pendingRewards + (vaultIntegral - userIntegral) × userBalance ÷ 1e27
```

**Required Data:**
- `accountant.vaults(vault)` → Current vault integral
- `accountant.accounts(vault, user)` → User balance and integral
- `accountant.getPendingRewards(vault, user)` → Pending rewards

### Additional Rewards

Additional rewards use a simpler calculation tracked inside the RewardVault:

```solidity
// Retrieve claimable additional rewards
uint128 pending = IRewardVault(rewardVault).earned(user, rewardToken);
```

## Contract Discovery

### Address Book System

Stake DAO provides a comprehensive address book for shared components:

```solidity
// Import network-specific addresses
import { CurveEthereum } from "@stake-dao/address-book";

// Access protocol-wide contracts
address accountant = CurveEthereum.ACCOUNTANT;
address protocolController = CurveEthereum.PROTOCOL_CONTROLLER;
```

### Protocol Identifiers

Each supported protocol has a unique bytes4 identifier:
- Curve: `0xc715e373` as `keccak("CURVE")`
- Other will follow similar patterns

### API Endpoints

Query deployed vaults programmatically:

```
GET https://api.stakedao.org/api/strategies/v2/curve/
```

This endpoint returns Curve vault addresses, gauges, and metadata.

## Frequently Asked Questions

**Q: What distinguishes main rewards from additional rewards?**
A: Main rewards (CRV, BAL) are pooled inside the Accountant and pay protocol/harvest fees. Additional rewards (CVX, LDO) stay inside each RewardVault and are fee-free.

**Q: Can I integrate with multiple Stake DAO vaults simultaneously?**
A: Yes. Vaults are isolated, so aggregators can manage positions across vaults and batch claims per Accountant instance.

**Q: What occurs during emergency shutdowns?**
A: Vaults flip to withdrawal-only mode via the ProtocolController. Users can still withdraw, and previously accrued rewards stay claimable.

**Q: How do I calculate precise claimable rewards?**
A: For main rewards, use the integral formula provided above. For additional rewards, the `earned()` function handles all calculations internally.

For support or questions, contact us at contact@stakedao.org or join our Discord/Telegram community.
