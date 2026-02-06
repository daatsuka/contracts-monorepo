# vlSDT (Vote Locked SDT)

A new tokenomics system replacing the decaying vote-escrow model with flat voting power and delayed unstaking.

## Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Components](#components)
  - [vlSDT Contract](#vlsdt-contract)
  - [FeeDistributor](#feedistributor)
  - [veSDT v2 (Migration Mode)](#vesdt-v2-migration-mode)
  - [Coming Soon](#coming-soon)
- [Migration Guide](#migration-guide)
- [Integration Guide](#integration-guide)
- [Contract Addresses](#contract-addresses)
- [API Reference](#api-reference)
- [Development](#development)
- [Technical Appendix](#technical-appendix)

## Overview

vlSDT replaces veSDT's Curve-style vote-escrow model with a simpler, more user-friendly system:

| Aspect        | veSDT (old)                        | vlSDT (new)                       |
| ------------- | ---------------------------------- | --------------------------------- |
| Voting power  | Decays linearly over lock duration | Flat (1:1 with staked amount)     |
| Lock duration | 1 week to 4 years                  | None                              |
| Exit          | Wait for lock expiry               | 8-week unstake queue              |
| Boost         | Decaying delegation via veBoost    | Flat delegation via BoostRegistry |

### Key Benefits

- **Predictable voting power**: Your voting power equals your staked SDT, no decay calculations
- **Flexible exit**: Request unstake anytime; receive SDT after 8-week delay
- **Simpler rewards**: Fee distribution uses straightforward checkpoint-based calculations
- **Cancel anytime**: Pending unstake requests can be cancelled to restore voting power

## Architecture

```mermaid
flowchart TB
    subgraph Legacy
        veSDT[veSDT]
        veBoost[veBoost]
    end

    subgraph New
        vlSDT[vlSDT]
        BoostRegistry[BoostRegistry]
        BoostMarketplace[BoostMarketplace]
        FeeDistributor[FeeDistributor]
    end

    subgraph Integration
        Aggregator[Aggregator]
        veBoostDelProxy[veBoostDelegationProxy]
        Gauges[Gauges]
    end

    veSDT -->|migrate| vlSDT
    veSDT -->|balanceOf| Aggregator
    vlSDT -->|balanceOf| Aggregator
    veBoost -->|delegations| Aggregator
    BoostRegistry -->|delegations| Aggregator

    BoostMarketplace -->|creates delegations| BoostRegistry
    BoostRegistry -->|checks available| vlSDT

    Aggregator --> veBoostDelProxy
    veBoostDelProxy --> Gauges

    vlSDT -->|checkpoints| FeeDistributor
```

### Three-Layer System

**Legacy Layer**: The existing veSDT and veBoost contracts continue operating for users who haven't migrated. veSDT v2 disables new locks while enabling migration to vlSDT.

**New Layer**: vlSDT provides flat voting power with an 8-week unstake queue. BoostRegistry and BoostMarketplace handle delegation without decay math. FeeDistributor uses vlSDT checkpoints for efficient reward calculations.

**Integration Layer**: The Aggregator combines balances from both systems, enabling seamless gauge voting during the transition period. Users can migrate at their own pace without disrupting governance.

## Components

### vlSDT Contract

The core staking contract that replaces veSDT's time-decaying model.

**Purpose**: Hold SDT to receive voting power and earn protocol fees.

#### Voting Power Formula

```
votingPower = vlSDT.balanceOf(user)
```

Unlike veSDT where voting power decays over time, vlSDT provides constant 1:1 voting power. When you stake 100 SDT, you get 100 vlSDT voting power. vlSDT tokens are burned immediately on unstake, so pending unstake amounts do not count as voting power.

#### Staking Flow

1. Approve vlSDT contract to spend your SDT
2. Call `stake(amount, recipient)` to stake SDT for any address
3. Voting power is credited immediately
4. A checkpoint is recorded for fee distribution

#### Unstaking Flow

1. Call `unstake(amount)` to request unstake
2. Voting power is reduced immediately (vlSDT burned)
3. SDT enters 8-week withdrawal queue
4. After 8 weeks, call `withdraw(id, recipient)` to receive SDT

```solidity
// Request unstake
uint256 requestId = vlSDT.unstake(100e18);

// After 8 weeks
vlSDT.withdraw(requestId, msg.sender);
```

#### Cancelling Unstake

Pending unstake requests can be cancelled to restore voting power:

```solidity
vlSDT.cancelUnstake(requestId);
// Voting power is restored, request is deleted
```

#### Checkpointing System

Every balance change creates a checkpoint storing:

- User balance at that timestamp
- Total supply at that timestamp

These checkpoints enable FeeDistributor to calculate historical balances without complex decay math.

### FeeDistributor

Distributes protocol fees to vlSDT holders based on their share of total voting power.

#### Epoch-Based Distribution

- **Epoch duration**: 7 days (aligned with gauge epochs)
- **Epoch boundary**: Thursday 00:00 UTC
- **Eligibility**: Based on balance at epoch start

#### Reward Calculation Formula

```
userShare = (userBalanceAtEpochStart / totalSupplyAtEpochStart) * tokensForEpoch
```

#### Key Functions

| Function            | Description                                |
| ------------------- | ------------------------------------------ |
| `deposit(amount)`   | Deposit reward tokens and checkpoint       |
| `claim(user)`       | Claim accumulated rewards for a user       |
| `claimable(user)`   | View claimable amount without claiming     |
| `checkpointToken()` | Distribute newly received tokens to epochs |

#### Claiming Rewards

```solidity
// Claim for yourself
feeDistributor.claim(msg.sender);

// Claim for another user (rewards go to them)
feeDistributor.claim(otherUser);

// Batch claim for multiple users
address[] memory users = new address[](2);
users[0] = user1;
users[1] = user2;
feeDistributor.claim(users);
```

#### Limitations

- **Zero supply epochs**: If all users unstake, tokens deposited for that epoch are unrecoverable
- **First-epoch eligibility**: Users earn rewards starting from the first FULL epoch after staking
- **Checkpoint frequency**: Token checkpoint processes max 20 epochs per call; call multiple times if needed
- **Max claim epochs**: Claims process max 50 epochs per call to prevent gas issues

### veSDT v2 (Migration Mode)

The upgraded veSDT contract with migration support. All deposit functions are disabled.

#### Disabled Functions

These functions now revert:

- `create_lock()` - "Migration enabled, no new locks"
- `increase_amount()` - "Migration enabled, no new deposits"
- `increase_unlock_time()` - "Migration enabled, no lock extensions"
- `deposit_for()` - "Migration enabled, no new deposits"

#### Migration Functions

| Function             | Caller | Description                                     |
| -------------------- | ------ | ----------------------------------------------- |
| `migrate()`          | User   | Migrate your own lock to vlSDT                  |
| `forceMigrate(user)` | Admin  | Force migrate a user (still checks delegations) |

#### Migration Constraints

- Full lock only (no partial migration)
- One-way (cannot migrate back to veSDT)
- Active outgoing veBoost delegations block migration (protects boost buyers)

### Coming Soon

The following contracts are planned but not yet implemented:

**BoostRegistry**: Tracks flat boost delegations with expiry timestamps. Replaces veBoost's decaying delegation system.

**BoostMarketplace**: Order book for buying and selling boost. Creates delegations through BoostRegistry.

**Aggregator**: Combines balances from veSDT, vlSDT, veBoost, and BoostRegistry for seamless gauge integration during the transition period.

## Migration Guide

### For Users

1. **Check delegations**: If you have active outgoing delegations in veBoost, wait for them to expire or cancel them
2. **Call migrate**: Execute `veSDT.migrate()` from your wallet
3. **Receive vlSDT**: Your full locked SDT is transferred to vlSDT regardless of remaining lock time
4. **Start earning**: You can claim fees from FeeDistributor starting the next full epoch

```solidity
// Check if you have active delegations (migration will fail if > 0)
uint256 delegated = veBoost.delegated_boost(msg.sender);

// Migrate to vlSDT
veSDT.migrate();

// Your vlSDT balance now equals your previously locked SDT
uint256 balance = vlSDT.balanceOf(msg.sender);
```

### Migration Constraints

- **Delegation check**: Users with active outgoing veBoost delegations cannot migrate until those delegations expire
- **Full migration**: Partial migration is not supported; your entire lock moves to vlSDT
- **Expired locks**: Users with expired locks can either call `withdraw()` to get SDT directly, or call `migrate()` to move to vlSDT

### Coexistence Period

Both systems operate in parallel during migration:

- veSDT holders retain their existing voting power (decaying)
- vlSDT holders have flat voting power
- The Aggregator (when deployed) will combine both for gauge voting
- No deadline for migration; veSDT remains available indefinitely

## Integration Guide

### For Frontend Developers

#### Reading Balances

```typescript
// vlSDT voting power
const votingPower = await vlSDT.balanceOf(userAddress);

// Historical balance at a timestamp
const historicalBalance = await vlSDT.balanceOfAt(userAddress, timestamp);

// Total supply
const totalSupply = await vlSDT.totalSupply();
```

#### Unstake Request Status

```typescript
// Get request details
const [amount, deadline] = await vlSDT.unstakeRequests(requestId);

// Check if withdrawable
const isWithdrawable = Date.now() / 1000 >= deadline;
```

#### Fee Distribution

```typescript
// Check claimable rewards
const claimable = await feeDistributor.claimable(userAddress);

// Current epoch
const epoch = await feeDistributor.currentEpoch();

// Tokens available for an epoch
const tokens = await feeDistributor.tokensPerEpoch(epochTimestamp);
```

### For Smart Contract Integrators

#### Staking on Behalf of Users

```solidity
// Approve SDT spending
IERC20(SDT).approve(address(vlSDT), amount);

// Stake for another address
vlSDT.stake(amount, recipient);
```

#### Querying Historical Data

```solidity
// Get balance at a specific timestamp (for reward calculations)
uint256 balance = vlSDT.balanceOfAt(user, timestamp);
uint256 supply = vlSDT.totalSupplyAt(timestamp);

// Calculate share
uint256 share = (balance * rewardAmount) / supply;
```

#### Unstake Request ID Encoding

The unstake request ID encodes both the nonce and owner:

```solidity
// ID = (nonce << 160) | owner
uint256 id = (uint256(nonce) << 160) | uint256(uint160(owner));

// Extract owner from ID
address owner = address(uint160(id));
```

## Contract Addresses

### Existing Contracts (Ethereum Mainnet)

| Contract               | Address                                      |
| ---------------------- | -------------------------------------------- |
| SDT                    | `0x73968b9a57c6E53d41345FD57a6E6ae27d6CDB2F` |
| veSDT (Proxy)          | `0x0C30476f66034E11782938DF8e4384970B6c9e8a` |
| veSDT (Implementation) | `0x8fb539bf3bd39487525a0a1a8960dcf240d8abf4` |
| veBoost                | `0x47B3262C96BB55A8D2E4F8E3Fed29D2eAB6dB6e9` |
| veBoostDelegationProxy | `0xD67bdBefF01Fc492f1864E61756E5FBB3f173506` |
| FeeDistributor (SDT)   | `0x29f3dd38dB24d3935CF1bf841e6b2B461A3E5D92` |
| FeeDistributor (USDC)  | `0xC126bf16CECC6825D87b74287534cD97b3538073` |
| ProxyAdmin             | `0xfE612c237A81527a86f2Cac1FD19939CF4F91B9B` |
| SmartWalletChecker     | `0x37E8386602d9EBEa2c56dd11d8E142290595f1b5` |
| Timelock               | `0xD3cFc4E65a73BB6C482383EB38f5C3E1d1411616` |
| Governance             | `0xB0552b6860CE5C0202976Db056b5e3Cc4f9CC765` |

### New Contracts (To Be Deployed)

| Contract         | Address |
| ---------------- | ------- |
| vlSDT            | TBD     |
| FeeDistributor   | TBD     |
| BoostRegistry    | TBD     |
| BoostMarketplace | TBD     |
| Aggregator       | TBD     |

## API Reference

### vlSDT Events

```solidity
event Staked(address indexed caller, address indexed recipient, uint256 amount);
event UnstakeRequested(uint256 indexed id, address indexed owner, uint256 amount, uint256 deadline);
event UnstakeCancelled(uint256 indexed id, address indexed owner, uint256 amount);
event Withdrawn(uint256 indexed id, address indexed owner, address indexed recipient, uint256 amount);
```

### FeeDistributor Events

```solidity
event CheckpointToken(uint256 indexed time, uint256 tokens);
event Claimed(address indexed user, uint256 amount, uint256 claimUpToEpoch);
event Deposited(address indexed depositor, uint256 amount);
event Recovered(address indexed emergencyAddress, address indexed token, uint256 amount);
event EmergencyAddressUpdated(address indexed newEmergencyAddress);
event Killed();
```

### veSDT v2 Events

```solidity
event Migrate(address indexed sender, address indexed user, uint256 amount, uint256 ts);
```

### Error Codes

#### vlSDT Errors

| Error                            | Description                              |
| -------------------------------- | ---------------------------------------- |
| `NonTransferable()`              | vlSDT cannot be transferred              |
| `AmountMustBeGreaterThanZero()`  | Amount must be > 0                       |
| `AmountExceedsUsableBalance()`   | Unstake amount exceeds available balance |
| `RecipientCannotBeZeroAddress()` | Recipient cannot be zero address         |
| `Unauthorized()`                 | Caller not authorized                    |
| `UnstakeRequestNotFound()`       | Request ID does not exist                |
| `UnstakeRequestNotExpired()`     | 8-week delay not yet passed              |

#### FeeDistributor Errors

| Error                        | Description                     |
| ---------------------------- | ------------------------------- |
| `ContractKilled()`           | Contract has been killed        |
| `ZeroAddress()`              | Address cannot be zero          |
| `ZeroAmount()`               | Amount cannot be zero           |
| `CannotRecoverRewardToken()` | Cannot recover the reward token |
| `NoStakers()`                | No stakers in vlSDT at deposit time |

### Interfaces

- [IVlSDT.sol](../interfaces/IVlSDT.sol) - vlSDT interface
- [IVeSDT.sol](../interfaces/IVeSDT.sol) - veSDT v2 interface

## Technical Appendix

### Vyper Compatibility

The veSDT contract is built with Vyper v0.2.16, which is outdated and deprecated. That version is not aligned with our other Vyper contracts and contains a serious bug. The bug does not affect the current contract (neither v1 nor v2); it is described below. Take care when updating the contract.

Because this older contract breaks our compilation toolchain, it has been excluded from Forge's automatic build. After the v2 implementation was frozen, it was compiled and the output was stored in [veSDT.json](./veSDT.json). The bytecode in that file is the source of truth: it is used by both the migration tests and scripts. Any change to the implementation requires recompiling and updating the JSON. Use these commands to generate the ABI, bytecode, runtime bytecode, and method identifiers:

```sh
docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/vlSDT/veSDT.vy -f abi
docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/vlSDT/veSDT.vy -f bytecode
docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/vlSDT/veSDT.vy -f bytecode_runtime
docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/vlSDT/veSDT.vy -f method_identifiers
```

Vyper 0.2.16 also lacks features such as immutable variables and the ability to expose a constant as public without writing a getter manually.

### Storage Layout

In Vyper 0.2.16, each `@nonreentrant('lock')` decorator allocates its own storage slot (this is the known reentrancy bug fixed in v0.3.1). Our contract is not affected thanks to its minimal logic and adherence to the checks-effects-interactions pattern. Adding `@nonreentrant` to a new function would, however, shift the storage layout and break upgrades. Do not add or change `@nonreentrant` usage in future updates.

To generate the storage layout with the correct compiler version:

```sh
docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/vlSDT/veSDT.vy -f layout
```

Always verify the layout before upgrading, especially given this bug.

Upgrading the compiler has not been pursued because 0.3.0 introduced a type error that would require code changes. Those changes could introduce arithmetic inconsistencies and severe production issues.

#### Sources

- [GitHub](https://github.com/vyperlang/vyper/pull/2391)
- [Hackmd](https://hackmd.io/@vyperlang/HJUgNMhs2)

### Unstake Request ID Encoding

Each unstake request has a unique ID that encodes both the global nonce and the owner address:

```
ID = (nonce << 160) | owner

Where:
- nonce: uint96, global counter incremented on each unstake request
- owner: address (160 bits)
```

This encoding allows:

- Extracting the owner without storage reads: `owner = address(uint160(id))`
- Unique IDs even if the same user creates multiple requests
- Efficient storage as the mapping key

### Checkpoint Data Structure

vlSDT uses OpenZeppelin's `Checkpoints.Trace208` for audited checkpoint management:

```solidity
struct Checkpoint208 {
    uint48 _key;    // timestamp
    uint208 _value; // balance
}
```

The `Trace208` provides:

- `push(key, value)`: Add or update checkpoint at timestamp
- `upperLookup(key)`: Binary search for value at or before timestamp
- Automatic handling of same-block updates (no duplicates)

Checkpoints are created on:

- Stake
- Unstake request
- Cancel unstake
- Migration from veSDT
