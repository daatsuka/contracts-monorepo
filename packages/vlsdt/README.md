# vlSDT: Stake DAO Governance Galaxy

A complete replacement for the veSDT vote-escrow model. vlSDT eliminates time-decaying voting power in favor of a flat 1:1 model, introduces an on-chain boost marketplace, and distributes protocol fees through checkpoint-based epochs.

## Table of Contents

- [Why vlSDT](#why-vlsdt)
- [Architecture](#architecture)
- [Contracts](#contracts)
  - [vlSDT: The Core](#vlsdt-the-core)
  - [vlBoost: Delegation Registry](#vlboost-delegation-registry)
  - [BoostMarketplace: Order Book](#boostmarketplace-order-book)
  - [FeeDistributor: Revenue Sharing](#feedistributor-revenue-sharing)
  - [veSDT v2: Migration Bridge](#vesdt-v2-migration-bridge)
- [Cross-Contract Interactions](#cross-contract-interactions)
- [Design Decisions](#design-decisions)
- [Migration from veSDT](#migration-from-vesdt)
- [Vyper Compatibility Notes](#vyper-compatibility-notes)

## Why vlSDT

veSDT uses Curve's vote-escrow model: lock SDT for up to 4 years, receive voting power that decays linearly toward zero. This creates several problems. Users must constantly re-lock to maintain influence. Voting power calculations require complex bias/slope math both on-chain and off-chain. Boost delegations inherit the same decay, making delegation markets harder to reason about. And the UX is hostile: you commit years of capital for power that erodes daily.

vlSDT replaces all of this with a flat model:

|                  | veSDT                            | vlSDT                                          |
| ---------------- | -------------------------------- | ---------------------------------------------- |
| Voting power     | Decays linearly over lock        | 1:1 with staked SDT, constant                  |
| Lock             | 1 week to 4 years                | None                                           |
| Exit             | Wait for lock expiry             | 8-week queue, optional early exit with penalty |
| Boost            | Decaying delegations via veBoost | Flat delegations via vlBoost                   |
| Fee distribution | Complex decay-weighted epochs    | Simple balance-at-epoch-start snapshots        |

The tradeoff is explicit: instead of punishing disloyalty with decay, vlSDT uses a withdrawal queue. You can always leave, but not instantly. This aligns incentives (stakers commit to governance) without the cognitive overhead of managing lock durations and decaying positions.

## Architecture

```
                          ┌─────────────┐
                          │   veSDT v2  │
                          │  (migrate)  │
                          └──────┬──────┘
                                 │ calls vlSDT.migrateFrom()
                                 │ reads vlSDT.isOperator()
                                 ▼
┌──────────────────────────────────────────────────────────┐
│                          vlSDT                           │
│                                                          │
│  Staking  ·  Unstaking  ·  Checkpoints  ·  Operators     │
│                    │                                     │
│    reads vlBoost.delegatedOut() on unstake               │
└───┬──────────────┬───────────────────────────┬───────────┘
    │              │                           │
    │              │                           │
    ▼              ▼                           ▼
┌─────────┐  ┌──────────────┐          ┌──────────────┐
│ vlBoost │  │FeeDistributor│          │  Any future  │
│         │  │              │          │  satellite   │
│ reads   │  │ reads vlSDT  │          │              │
│ vlSDT   │  │ checkpoints  │          │ reads vlSDT  │
│ balances│  │ for rewards  │          │ .isOperator()│
└────┬────┘  └──────────────┘          └──────────────┘
     ▲
     │ calls vlBoost.boost()
     │
┌──────────────────┐
│BoostMarketplace  │
│                  │
│ Listings · Offers│
└──────────────────┘
```

Five contracts form the galaxy. vlSDT sits at the center: it holds SDT, mints non-transferable voting power, records checkpoints, and acts as the global operator registry. vlBoost tracks who delegated boost to whom. BoostMarketplace lets users trade boost capacity through an on-chain order book. FeeDistributor pays protocol fees to vlSDT holders. veSDT v2 is the upgraded legacy contract that bridges users into the new system.

## Contracts

### vlSDT: The Core

vlSDT is a non-transferable ERC20. When you stake SDT, you receive an equal amount of vlSDT. Your voting power is your balance, nothing more. No decay, no multipliers, no lock duration to optimize.

**Staking** transfers SDT from the caller, mints vlSDT to any recipient, and writes a checkpoint recording the new balance and timestamp. Voting power is immediate.

**Unstaking** burns vlSDT immediately (voting power drops at that moment) and creates a withdrawal request. The SDT enters an 8-week queue. After the delay, the owner calls withdraw to receive their SDT. Critically, you cannot unstake more than your "usable balance," which is your vlSDT balance minus any boost you have delegated out through vlBoost. This prevents a staker from unstaking SDT that is backing active boost delegations.

**Cancelling** an unstake request mints the vlSDT back, restoring voting power. The withdrawal request is deleted.

**Early exit** is an optional path for users who don't want to wait the full 8 weeks. If governance has enabled it (by setting a penalty receiver address), a user can withdraw early by paying a linear time-decaying penalty. The penalty is at its maximum (initially 25%, adjustable by governance) immediately after requesting unstake and decays to zero at the original deadline. The penalty SDT is sent to the penalty receiver (typically the FeeDistributor), redistributing it to remaining stakers. Changes to the maximum penalty rate require a 7-day timelock, so users in the queue cannot be surprised by a governance vote raising the exit cost.

**Checkpoints** are the foundation for fee distribution. Every balance change (stake, unstake, cancel, migration) writes a `(timestamp, balance)` pair for both the user and the total supply. These use OpenZeppelin's `Trace208`, which stores `uint48` timestamps and `uint208` balances, handles same-block deduplication automatically, and provides binary search via `upperLookup`. The FeeDistributor reads these checkpoints to determine each user's share at any past epoch boundary.

**Operators** are a global authorization layer. vlSDT maintains a mapping of addresses that governance has approved as operators. Any satellite contract in the galaxy can call `vlSDT.isOperator(address)` to gate its own privileged actions. This centralizes operator management: governance sets operators once on vlSDT, and the FeeDistributor, veSDT v2, and any future contract can read it. Each satellite decides independently which of its functions operators may invoke.

**Request ID encoding** packs the global nonce and the owner address into a single `uint256`: `(nonce << 160) | owner`. This allows extracting the owner without a storage read (`address(uint160(id))`) and guarantees uniqueness even when the same user creates multiple requests. The nonce starts at 1 rather than 0 to avoid the EVM's expensive zero-to-nonzero storage write on the first unstake.

### vlBoost: Delegation Registry

vlBoost is the source of truth for boost delegations. It tracks who delegated how much to whom, and when each delegation expires. It implements ERC20 (non-transferable) so wallets and block explorers can display boost balances.

**Flat boost model.** A delegation of 100 vlSDT boost means exactly 100 vlSDT of boost from the moment the delegation is created until its expiry. Then it drops to zero. There is no linear decay, no partial erosion over time. This is the core departure from veBoost, where delegated amounts decayed alongside the delegator's veSDT balance.

**Week-aligned expiry.** All delegation end times snap to week boundaries (`timestamp / WEEK * WEEK`). This groups expirations into discrete buckets and simplifies the checkpoint math. Maximum delegation duration is 52 weeks.

**Lazy checkpointing.** vlBoost does not update balances on every block. Instead, each user has a running total (`delegatedTotal` / `receivedTotal`) and a `lastUpdate` timestamp. Alongside these, per-week expiry buckets record how much expires at each week boundary. On read, the contract walks week-by-week from `lastUpdate` to `block.timestamp`, subtracting expired amounts. This walk is bounded at 53 iterations (52 max weeks + 1 for rounding). On write, the computed result is persisted to storage. This means storage is only touched when a delegation is created or when someone explicitly checkpoints a user; view calls are purely computational.

**Balance computation.** `balanceOf(user)` returns `max(0, vlSDT.balanceOf(user) - delegatedOut) + delegatedIn`, where `delegatedOut` and `delegatedIn` are the lazy-checkpointed totals. `totalSupply()` simply returns `vlSDT.totalSupply()` because delegations redistribute boost but do not create new supply.

**Per-delegator operator system.** Unlike vlSDT's global operator registry, vlBoost uses per-delegator approvals. A user approves specific addresses (typically the BoostMarketplace) as operators who can call `boost()` on their behalf. This is how the marketplace creates delegations without requiring the seller to sign each trade.

**Capacity enforcement.** Before creating a delegation, vlBoost checkpoints the delegator, reads their `vlSDT.balanceOf`, and verifies that the remaining undelegated balance covers the requested amount. This, combined with vlSDT's unstake check against `delegatedOut`, creates a two-way guard: you can't unstake what you've delegated, and you can't delegate more than your undelegated balance.

### BoostMarketplace: Order Book

The BoostMarketplace is an on-chain order book for buying and selling vlSDT boost delegations. Sellers list boost capacity at a price; buyers either fill those listings or post their own offers that any seller can accept.

**How it works as an intermediary.** Sellers approve the marketplace as an operator on vlBoost. When a trade executes, the marketplace calls `vlBoost.boost()` on behalf of the seller, creating the delegation directly. Payment flows in any standard ERC20 token. The marketplace never holds vlSDT or boost; it only orchestrates the delegation creation.

**Sell listings.** A seller creates a listing specifying an amount of boost, a price per vlSDT per week, a maximum duration buyers can request, a payment token, and an optional expiry. Listings support partial fills: multiple buyers can fill portions of the same listing until the total amount is consumed.

**Buy offers.** A buyer creates an offer specifying an amount, price, duration, payment token, expiry, and an optional recipient for the boost. The buyer escrows the worst-case payment upfront (calculated assuming the maximum effective duration due to week-boundary rounding). When a seller fills the offer, actual payment is computed from the real effective duration, and any excess escrow is refunded when the offer is fully filled.

**Committed balance.** The marketplace tracks how much boost each seller has listed but not yet filled. When creating a listing, the marketplace verifies that the seller's `vlBoost.delegableBalance()` covers their existing committed balance plus the new listing amount. This prevents over-listing: a seller with 1000 delegable vlSDT cannot create two listings totaling 1500. Committed balance is decremented on fill (partially) and on cancellation (remaining).

**Pricing.** All payments use the formula: `totalPayment = fillAmount * pricePerWeek * effectiveDuration / WEEK / PRECISION`. The `effectiveDuration` is the actual number of seconds from trade execution to the week-aligned delegation end time. This means the buyer pays for real delivered time, not nominal weeks. If the week-boundary rounding adds time beyond the requested weeks, the buyer pays for that extra time (but at least gets full coverage).

**Escrow math.** Buy offer escrow is calculated for the worst case: `maxEffectiveDuration = durationWeeks * WEEK + (WEEK - 1)`. This accounts for the scenario where `block.timestamp` falls just past a week boundary, causing the ceil-aligned end time to extend by almost a full extra week. The surplus is refunded.

**Fees.** Governance can set a fee in basis points (capped at 10%) and a fee collector address. Fees are deducted from the total payment. On listing fills, the fee is transferred directly from the buyer. On offer accepts, it comes out of the escrowed funds.

**Slippage protection.** `fillListing` takes a `maxTotalPayment` parameter; `acceptOffer` takes a `minTotalPayment`. These protect both parties from price changes between transaction submission and execution.

### FeeDistributor: Revenue Sharing

The FeeDistributor pays protocol fees to vlSDT holders, proportional to their share of total supply at each epoch's start.

**Epoch structure.** An epoch is 7 days, aligned to Thursday 00:00 UTC (because Unix timestamp 0 was a Thursday). The contract's `START_TIME` is set to the next epoch boundary at deployment, ensuring a clean first epoch.

**Token checkpointing.** When reward tokens arrive, they must be distributed into epoch buckets. `checkpointToken()` computes how many new tokens the contract has received (by comparing its balance to the last recorded balance) and splits them across epochs proportionally by time elapsed. If tokens were received over a period spanning multiple epochs, each epoch gets its time-weighted share. The function processes at most 20 epochs per call; if more have passed, call it again to continue.

**Reward calculation.** For each epoch, a user's share is:

```
userReward = (userBalanceAtEpochStart / totalSupplyAtEpochStart) * tokensForEpoch
```

The balance and supply come from vlSDT's checkpoints via `balanceOfAt` and `totalSupplyAt`. Because vlSDT checkpoints are written on every balance change, the FeeDistributor never needs to compute decay.

**First-claim optimization.** When a user claims for the first time, the contract finds their first vlSDT checkpoint and starts iteration from the next full epoch. A user who staked mid-epoch earns nothing for that partial epoch (they had zero balance at the epoch's start) but earns from the next full epoch onward. Returning claimers continue from where they left off.

**Claim limits.** Claims process at most 50 epochs per call. For a user who hasn't claimed in a year, they would need to call `claim()` once to process the first 50 weeks, then again for the remainder.

**Operator claims.** An operator (authorized through vlSDT's global operator registry) can claim on behalf of a user and route the reward tokens to a different receiver address. This enables third-party claim aggregators or auto-compounding strategies.

**Known limitation: zero-supply epochs.** If all stakers unstake and the total supply drops to zero for an epoch, any tokens allocated to that epoch are permanently unrecoverable. The `deposit()` function guards against the most obvious case (depositing when nobody is staked), but edge cases remain if supply drops to zero after a deposit but before the checkpoint catches up. The `kill()` function exists as an emergency escape to recover remaining tokens.

### veSDT v2: Migration Bridge

veSDT v2 is the existing vote-escrow contract, upgraded via proxy to disable new deposits and enable migration to vlSDT.

**All deposit functions are disabled.** `create_lock`, `increase_amount`, `increase_unlock_time`, `deposit_for`, and `deposit_for_from` all revert. Users cannot create new positions or extend existing ones.

**`migrate()` transfers the entire locked SDT to vlSDT** regardless of remaining lock time. A user who locked for 4 years and has 3 years remaining gets their full SDT amount migrated, receiving equivalent vlSDT voting power immediately. The lock is cleared, the veSDT supply is decremented, and the SDT is sent directly to the vlSDT contract, which mints vlSDT to the user.

**`forceMigrate(user)` allows the veSDT admin or vlSDT operators to migrate unresponsive users.** The caller must be either the veSDT proxy admin or an address registered in vlSDT's operator registry.

**Migration does not check veBoost delegations.** Earlier designs blocked migration when a user had active outgoing veBoost delegations (to protect boost buyers). The current implementation allows migration regardless. Active veBoost delegations from a migrated user will decay naturally and eventually expire. This simplifies the migration path: users can migrate immediately without waiting for delegation expiry.

**`withdraw()` still works for expired locks.** Users with expired veSDT positions can choose to either withdraw their SDT directly (traditional path) or migrate to vlSDT.

## Cross-Contract Interactions

The galaxy's contracts are tightly coupled through five key interactions:

**vlSDT checks vlBoost on unstake.** When a user calls `unstake(amount)`, vlSDT reads `vlBoost.delegatedOut(user)` and enforces `amount + delegatedOut <= balance`. This prevents unstaking SDT that backs active boost delegations. If you have 1000 vlSDT and 300 delegated out, you can only unstake up to 700.

**vlBoost checks vlSDT on delegation.** When creating a boost delegation, vlBoost reads `vlSDT.balanceOf(delegator)` to verify available capacity. Your delegable balance is your vlSDT balance minus your current `delegatedOut`. These two checks (vlSDT on unstake, vlBoost on delegation) form a mutual guard that maintains system consistency.

**FeeDistributor reads vlSDT checkpoints.** To compute reward shares, the FeeDistributor calls `vlSDT.balanceOfAt(user, epochStart)` and `vlSDT.totalSupplyAt(epochStart)`. It never touches vlBoost; fee distribution is based purely on staked amounts, not boosted amounts.

**BoostMarketplace calls vlBoost.boost().** The marketplace is an operator on vlBoost for each seller. When a trade executes, the marketplace calls `vlBoost.boost(seller, amount, endtime, recipient)` to create the delegation.

**Satellite contracts call vlSDT.isOperator().** The FeeDistributor's `claim(user, receiver)` function, veSDT v2's `forceMigrate()`, and any future privileged actions check `vlSDT.isOperator(msg.sender)` to authorize the caller. Governance manages the operator set once on vlSDT.

## Design Decisions

**Why flat voting power instead of decay?** The core thesis is that decay solves the wrong problem. It was meant to reward long-term commitment, but in practice it rewards frequent re-locking and punishes passive holders. Flat power with a withdrawal queue achieves commitment (you can't dump instantly) while treating all stakers equally regardless of when they entered.

**Why an 8-week unstake queue instead of a lock?** A lock binds you to a specific exit date. A queue lets you decide to leave at any time; you just have to wait. This is more flexible (no lock management, no re-locking, no "should I lock for 2 or 4 years") while still preventing flash-stake governance attacks.

**Why linear penalty decay for early exit?** The penalty is highest immediately after unstaking (when you've committed the least time) and decays to zero at the deadline (when you've waited the full queue). This creates a fair price for impatience: the less you wait, the more you pay. The 7-day timelock on penalty changes protects users in the queue from governance front-running.

**Why lazy checkpointing in vlBoost?** Boost delegations are long-lived (weeks to months) and users interact infrequently. Eagerly updating storage on every block would waste gas for no benefit. Lazy checkpointing defers computation to the moment someone actually needs the data, bounded at 53 iterations max (52 weeks + 1). This is a space-time tradeoff: reads are slightly more expensive (walking expired buckets), but writes happen only when necessary.

**Why week-aligned expiry for delegations?** Gauge epochs are weekly. Aligning boost expiry to week boundaries ensures delegations don't partially overlap epoch boundaries in confusing ways. It also simplifies the lazy checkpoint walk: one check per week instead of arbitrary timestamps.

**Why does vlSDT own the operator registry instead of each contract managing its own?** Centralizing operators on vlSDT means governance makes one transaction to authorize a new service across the entire galaxy. Each satellite contract decides independently which of its functions operators may access. This is simpler than maintaining parallel operator sets and reduces the risk of inconsistent authorization state.

**Why does the FeeDistributor use epoch-start balances?** Using balance at epoch start (rather than time-weighted averages within the epoch) makes the calculation trivially simple: one checkpoint lookup per user per epoch. It also creates clear incentives: stake before Thursday UTC to earn for that week. The tradeoff is that mid-epoch stakers earn nothing for the partial epoch, but this avoids gaming where users stake just before distribution and unstake immediately after.

**Why does the BoostMarketplace use committed balance instead of locking SDT?** Locking SDT would require the marketplace to hold stakers' tokens, adding trust assumptions and complexity. Instead, the marketplace tracks how much each seller has listed and checks against their `delegableBalance` on vlBoost. The actual delegation only happens at fill time. The tradeoff is that committed balance can become stale if a seller delegates directly through vlBoost, but this is a minor edge case that self-corrects when listings fail to fill.

**Why nonce starts at 1?** In the EVM, writing a storage slot from zero to nonzero costs 20,000 gas (cold SSTORE). Writing from nonzero to nonzero costs 2,900 gas. By starting the nonce at 1, the first user to unstake saves ~17,000 gas.

## Migration from veSDT

Migration is voluntary and one-way. Both systems coexist indefinitely.

1. Call `veSDT.migrate()` from your wallet
2. Your full locked SDT (regardless of remaining lock time) transfers to vlSDT
3. You receive an equal amount of vlSDT voting power, immediately
4. Fee earnings begin at the next full epoch (Thursday 00:00 UTC)

Users with expired locks can either call `veSDT.withdraw()` to get their SDT back directly, or call `migrate()` to move into vlSDT. There is no deadline for migration.

Active veBoost delegations do not block migration. Any outgoing delegations will decay naturally under the old veBoost system and eventually expire.

## Vyper Compatibility Notes

The veSDT contract uses Vyper v0.2.16, which is deprecated and has a known reentrancy guard bug (each `@nonreentrant('lock')` decorator allocates a separate storage slot instead of sharing one). This bug does not affect veSDT because the contract follows checks-effects-interactions, but it creates a critical constraint: the contract has exactly 6 `@nonreentrant` functions occupying storage slots 0-5. All user variables start at slot 6. Adding or removing a `@nonreentrant` function would shift the entire storage layout and corrupt the proxy state.

Because Vyper 0.2.16 breaks the standard compilation toolchain, the contract is excluded from Forge's automatic build. A pre-compiled artifact (`src/veSDT.json`) contains the ABI, bytecode, and runtime bytecode. This file is the deployment source of truth.
