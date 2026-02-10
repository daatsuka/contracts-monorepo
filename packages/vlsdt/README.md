# vlSDT Boost Delegation System

On-chain boost delegation and marketplace for vlSDT. Two contracts:

- **`vlBoost`** — delegation registry (source of truth for who delegated what to whom)
- **`BoostMarketplace`** — order book for buying/selling boost capacity

## vlBoost

### Overview

`vlBoost` is the delegation registry for vlSDT boost. It tracks who has delegated boost to whom, how much, and when delegations expire. It implements ERC20 (non-transferable) so wallets and explorers can display boost balances.

### Flat Boost Model

Delegations use a **flat boost** model: the delegated amount stays constant from creation until expiry, then drops to zero. There is no linear decay — it's all-or-nothing at the week boundary.

### Week-Aligned Expiry

All delegation expiries snap to **week boundaries** (`timestamp / WEEK * WEEK`). This simplifies checkpoint logic and groups expirations into discrete buckets. Maximum duration is **52 weeks**.

### Lazy Checkpointing

Balances are **not updated on every block**. Instead, `vlBoost` uses lazy checkpointing:

1. Each user has a `delegatedTotal` / `receivedTotal` and a `lastUpdate` timestamp.
2. Each user has per-week expiry buckets: `delegatedExpiring[user][weekTimestamp]` and `receivedExpiring[user][weekTimestamp]`.
3. On read (`_checkpointRead`), the contract walks week-by-week from `lastUpdate` to `block.timestamp`, subtracting expired amounts. This is bounded by `MAX_DURATION_WEEKS + 1` iterations (53 max).
4. On write (`_checkpointWrite`), the result is persisted to storage.

This means storage is only written when a delegation is created or `checkpointUser()` is called — reads are gas-efficient view calls.

### Operator System

Users can approve **operators** who can create delegations on their behalf:

```
vlBoost.setOperator(marketplaceAddress, true);
```

This is how the marketplace delegates boost without requiring the seller to sign each trade.

### Balance Computation

`balanceOf(user)` returns:

```
max(0, vlSDT.balanceOf(user) - delegatedOut) + delegatedIn
```

Where `delegatedOut` and `delegatedIn` are the checkpoint-adjusted totals. `totalSupply()` delegates to `vlSDT.totalSupply()` since delegations cancel out in aggregate.

### Key Functions

| Function | Description |
|---|---|
| `boost(delegator, amount, endtime, recipient)` | Create a delegation. Caller must be delegator or approved operator. |
| `delegableBalance(account)` | Returns `vlSDT.balanceOf - delegatedOut` (available to delegate). |
| `delegatedOut(user)` | Total boost currently delegated out by user. |
| `delegatedIn(user)` | Total boost currently received by user. |
| `setOperator(operator, approved)` | Approve/revoke an operator. |
| `checkpointUser(user)` | Force-write checkpoint for both delegated and received. |

## BoostMarketplace

### Overview

`BoostMarketplace` is an on-chain order book for trading vlSDT boost delegations. Sellers list boost capacity, buyers either fill listings directly or post offers that sellers can accept.

### Architecture

The marketplace operates as an **intermediary operator**. Sellers approve the marketplace as an operator on `vlBoost`, and the marketplace calls `vlBoost.boost()` on behalf of sellers when trades execute. Payments flow in ERC20 tokens.

### Two-Sided Order Book

#### Sell Listings (Seller Creates)

A seller locks boost capacity by creating a listing:

```
createListing(amount, pricePerWeek, maxDuration, paymentToken, expiry)
```

- `amount` — vlSDT boost to sell
- `pricePerWeek` — price per 1e18 vlSDT per week, denominated in `paymentToken`
- `maxDuration` — maximum weeks a buyer can purchase (capped by `maxDurationWeeks`)
- `expiry` — timestamp after which the listing cannot be filled (0 = no expiry)

Listings can be **partially filled**. The `filled` field tracks how much has been sold.

#### Buy Offers (Buyer Creates)

A buyer escrows funds by creating an offer:

```
createOffer(amount, pricePerWeek, duration, paymentToken, expiry)
```

- `duration` — fixed number of weeks the buyer wants
- Escrow amount = `amount * pricePerWeek * duration / 1e18`
- Funds are held in the contract until the offer is filled, cancelled, or updated

Offers can also be **partially filled**.

### Order Matching

#### fillListing (Buyer Action)

A buyer fills a sell listing:

```
fillListing(listingId, fillAmount, duration, maxTotalPayment)
```

1. Validates listing state, expiry, and remaining capacity
2. Re-checks seller's `vlBoost` operator status and delegable balance
3. Computes payment: `fillAmount * pricePerWeek * duration / 1e18`
4. Enforces `maxTotalPayment` as slippage protection
5. Transfers payment from buyer to seller (minus fee)
6. Calls `vlBoost.boost()` to create the delegation
7. Releases equivalent committed balance

#### acceptOffer (Seller Action)

A seller accepts a buy offer:

```
acceptOffer(offerId, fillAmount, minTotalPayment)
```

1. Validates offer state and expiry
2. Checks seller's operator status and delegable balance
3. Computes payment from escrowed funds
4. Enforces `minTotalPayment` as slippage protection
5. Pays seller from escrow (minus fee)
6. Calls `vlBoost.boost()` to create the delegation

### Committed Balance

The marketplace tracks **committed balance** per seller — the total vlSDT listed but not yet filled across all active listings. This prevents a seller from over-listing (creating listings totaling more boost than they have available).

```
committedBalance[seller] += amount       // on createListing
committedBalance[seller] -= remaining    // on cancelListing
committedBalance[seller] -= fillAmount   // on fillListing (partial release)
```

The capacity check on listing creation:

```
vlBoost.delegableBalance(seller) >= committedBalance[seller] + amount
```

### Fees

- `feeBps` — fee in basis points (0–10000, i.e. 0–100%)
- `feeCollector` — address that receives fees (if `address(0)`, fees are disabled)
- Fee is deducted from the total payment: `fee = totalPayment * feeBps / 10000`
- On `fillListing`, fee is transferred directly from the buyer
- On `acceptOffer`, fee is deducted from escrowed funds

### Payment Calculation

All payments use the formula:

```
totalPayment = fillAmount * pricePerWeek * duration / PRECISION
```

Where `PRECISION = 1e18` (vlSDT decimals). The `pricePerWeek` is denominated in the payment token's smallest unit per 1e18 vlSDT per week.

**Example**: Selling 100 vlSDT (100e18) at 0.01 USDC/vlSDT/week for 4 weeks:
- `pricePerWeek` = 0.01e6 (USDC has 6 decimals) = 10000
- `totalPayment` = 100e18 * 10000 * 4 / 1e18 = 4000000 = 4 USDC

### Duration & Endtime

Durations are specified in **weeks**. The actual delegation endtime is computed as:

```
nextWeek = ceil(block.timestamp / WEEK) * WEEK
endtime  = nextWeek + (durationWeeks * WEEK)
```

This means the buyer always gets **at least** `durationWeeks` of boost, rounded up to the next week boundary.

### Order Lifecycle

#### Listing Lifecycle

```
createListing  →  [fillListing]*  →  cancelListing (optional)
                   ↑                  (refunds unfilled committed balance)
                   updateListing (optional, can change amount/price)
```

#### Offer Lifecycle

```
createOffer  →  [acceptOffer]*  →  cancelOffer (optional)
                 ↑                  (refunds remaining escrow)
                 updateOffer (optional, adjusts escrow up/down)
```

### Governance

Two-step governance transfer. Governance can configure:

| Parameter | Function | Description |
|---|---|---|
| `feeBps` | `setFee` | Protocol fee (0–10000 bps) |
| `feeCollector` | `setFeeCollector` | Fee recipient |
| `minOrderAmount` | `setMinOrderAmount` | Minimum vlSDT for creating listings/offers |
| `minFillAmount` | `setMinFillAmount` | Minimum vlSDT per fill |
| `maxDurationWeeks` | `setMaxDurationWeeks` | Max delegation duration (capped by vlBoost's 52-week limit) |

### Security Considerations

- **ReentrancyGuard** on all state-mutating functions
- **Committed balance** prevents over-listing
- **Slippage protection** via `maxTotalPayment` (buyer) and `minTotalPayment` (seller)
- **Operator re-check** at fill time — seller can revoke operator approval to block pending listings
- **Delegable balance re-check** at fill time — prevents fills when seller's vlSDT has decreased
- **Payment tokens assumed standard ERC20** — fee-on-transfer, rebasing, or other exotic tokens will break escrow accounting
- **IDs start at 1** so that ID 0 can serve as a sentinel "not found" value

## Contract Interactions

```
┌──────────┐     approve operator     ┌──────────────────┐
│  Seller  │ ──────────────────────→  │     vlBoost       │
│          │                          │  (delegation      │
│          │     createListing        │   registry)       │
│          │ ──────────────────────→  │                   │
│          │                          └────────┬──────────┘
│          │                                   │
│          │     acceptOffer          ┌────────┴──────────┐
│          │ ──────────────────────→  │ BoostMarketplace  │
└──────────┘                          │  (order book)     │
                                      │                   │
┌──────────┐     fillListing          │  calls            │
│  Buyer   │ ──────────────────────→  │  vlBoost.boost()  │
│          │                          │  on trade          │
│          │     createOffer          │                   │
│          │ ──────────────────────→  └───────────────────┘
└──────────┘
```

## Development

Built with [Foundry](https://getfoundry.sh/). Part of the `@stake-dao/vlsdt` package.

```bash
# Run tests
forge test

# Run specific test file
forge test --match-path test/unit/vlBoost/boost.t.sol
```
