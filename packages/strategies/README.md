# Stake DAO Staking v2

```
              #####
      #################
    ########################
  #################################
 ######################################
 #######################################
########################################
######       ##########################
 #####       #########################
  #######   ##############   ## #######
    #####  ###########      #### ######
          ###### #####      ##### ######
         ######   #####     #####  #####
        ######    #####     #####   #### Staking v2
```

[![Unit Tests](https://github.com/stake-dao/contracts-monorepo/actions/workflows/strategies_unit-tests.yml/badge.svg?branch=main)](https://github.com/stake-dao/contracts-monorepo/actions/workflows/strategies_unit-tests.yml)
[![Coverage](https://github.com/stake-dao/contracts-monorepo/actions/workflows/strategies_coverage.yml/badge.svg?branch=main)](https://github.com/stake-dao/contracts-monorepo/actions/workflows/strategies_coverage.yml)
[![Docs](https://github.com/stake-dao/contracts-monorepo/actions/workflows/strategies_docs.yml/badge.svg?branch=main)](https://github.com/stake-dao/contracts-monorepo/actions/workflows/strategies_docs.yml)

## Overview

Stake DAO Staking v2 is the next-generation yield aggregator protocol, designed to address the limitations of traditional DeFi vaults. It delivers instant, accurate, and portable rewards, eliminates reward dilution, and dramatically reduces harvest costs. This documentation is intended for integrators, contributors, and auditors. **User-facing documentation is available at [https://docs.stakedao.org/](https://docs.stakedao.org/).**

- **Product page:** [https://www.stakedao.org/yield](https://www.stakedao.org/yield)
- **User documentation:** [https://docs.stakedao.org/strategies](https://docs.stakedao.org/strategies) [WIP]

For detailed flow diagrams and spec-level documentation, see [SPEC.md](./documentation/SPEC.md).

## Key Features

- **Instant reward distribution:** Users receive rewards as soon as they are generated. No more streaming delays.
- **Zero reward loss on withdrawal:** All accrued rewards are claimable upon withdrawal.
- **No reward dilution:** The Accountant contract ensures new depositors cannot dilute existing users' rewards.
- **Cross-vault reward pooling:** Rewards are pooled per protocol, not per vault, enabling more frequent and efficient harvests.
- **5x lower harvest costs:** Harvester fees are reduced from 0.5% to 0.05%.
- **Full reward portability:** Users can move between vaults without losing rewards or waiting for ramp-up periods.
- **Audited and permissioned:** Security and compliance features, including emergency shutdown and granular permissions.

These improvements enable dynamic fund management across all Stake DAO vaults. Staking Architecture v2 is also compatible with [OnlyBoost](https://github.com/stake-dao/only-boost), making it the most attractive solution for liquidity provision on all supported protocols.

---

## How Staking v2 Works — Explained with an Example

This section walks through how the V2 OnlyBoost (OB) system works end-to-end, using a **Curve LP vault** (e.g., DOLA/sUSDe) as a concrete example. It explains every smart contract involved, what it does, and how they fit together.

### The Big Picture

When you deposit a Curve LP token (e.g., DOLA/sUSDe LP) into a Stake DAO V2 vault, here's what happens at a high level:

1. Your LP tokens leave your wallet and go to the **Locker** (a proxy contract that holds veCRV) and/or a **ConvexSidecar** (which stakes on Convex).
2. The **OnlyBoostAllocator** decides the optimal split between the Locker and the Sidecar to maximize CRV boost.
3. The **Strategy** executes the actual deposits/withdrawals through the **Gateway** (a Gnosis Safe multisig).
4. The **Accountant** tracks how many CRV rewards you've earned, with no streaming delay.
5. You receive vault shares (ERC20) from the **RewardVault** representing your position.

**Your LP tokens never sit in the vault contract itself.** They are forwarded directly to the Locker and/or Sidecar. The vault only mints/burns shares and coordinates the other contracts.

### Contract-by-Contract Breakdown

#### 1. RewardVault — *The User Entry Point*

**What it is:** An ERC20 token contract (one per gauge/pool) that users interact with to deposit and withdraw LP tokens.

**What it does:**
- Accepts LP token deposits from users and mints vault shares (1:1 ratio).
- On withdrawal, burns shares and returns LP tokens.
- Coordinates with the Allocator, Strategy, and Accountant during every user action.
- Manages "extra" reward tokens (e.g., CVX, LDO, incentive tokens) via a traditional 7-day streaming distribution.

**What it does NOT do:**
- It does **not** hold LP tokens. Tokens are transferred directly to allocation targets (Locker/Sidecar) during deposit.
- It does **not** calculate CRV rewards. That's the Accountant's job.

**Source:** [`src/RewardVault.sol`](src/RewardVault.sol)

---

#### 2. Accountant — *The Reward Tracker*

**What it is:** A single contract per protocol (e.g., one Accountant for all Curve vaults) that tracks CRV reward balances for every user across every vault.

**What it does:**
- Maintains an **integral-based accounting system**: a cumulative `rewardPerToken` value that increases as CRV is earned.
- On every user action (deposit, withdraw, transfer), the vault calls `checkpoint()` on the Accountant, which:
  1. Updates the global reward integral for that vault.
  2. Snapshots the user's claimable rewards based on the difference between the current integral and their last-seen integral.
- Handles `harvest()` — the batch operation where CRV is actually claimed from Curve/Convex gauges and distributed.
- Collects protocol fees (15%) and harvest fees (0.5%) from rewards.
- Exposes `claim()` for users to withdraw their earned CRV.

**Why this matters:** Because the Accountant tracks rewards globally across all vaults for a protocol, harvesting one gauge benefits all users proportionally — this is **cross-vault reward pooling**.

**Source:** [`src/Accountant.sol`](src/Accountant.sol)

---

#### 3. Strategy (CurveStrategy) — *The Execution Engine*

**What it is:** The contract that knows *how* to interact with Curve gauges — depositing LP tokens into gauges, withdrawing them, and claiming CRV rewards.

**What it does:**
- `deposit()`: Stakes LP tokens into the Curve gauge (via Gateway → Locker) or into the Sidecar (Convex).
- `withdraw()`: Unstakes LP tokens from the Curve gauge or Sidecar and sends them to the receiver.
- `harvest()`: Claims CRV rewards — calls `Minter.mint_for(gauge, locker)` to mint CRV earned by the Locker, and calls `sidecar.claim()` to get CRV from Convex.
- `shutdown()`: Emergency function that pulls all LP tokens out of a gauge back to the vault.

**How it executes transactions:** The Strategy itself doesn't hold any tokens or have any special permissions on Curve. Instead, it executes all gauge operations **through the Gateway Safe**, which instructs the **Locker** to perform the actual call. This is the `_executeTransaction()` pattern inherited from `ProtocolContext`:

```
Strategy → Gateway (Safe).execTransactionFromModule → Locker.execute → gauge.deposit()
```

The Strategy is registered as a **Safe module** on the Gateway, which gives it permission to propose transactions.

**Source:** [`src/Strategy.sol`](src/Strategy.sol) (abstract), [`src/integrations/curve/CurveStrategy.sol`](src/integrations/curve/CurveStrategy.sol) (Curve implementation)

---

#### 4. Gateway (Gnosis Safe) — *The Transaction Execution Layer*

**What it is:** A Gnosis Safe multisig that owns the Locker and authorizes protocol operations.

**What it does:**
- Owns the **Locker** and has authority to execute operations through it.
- Exposes the Safe **module system** (`execTransactionFromModule`) so that authorized contracts (Strategy, Factory) can execute transactions without needing multisig signatures.
- Only contracts registered as Safe modules can execute through it.

**On mainnet:** The Gateway and Locker are two separate contracts. The Gateway (Safe) instructs the Locker to perform operations.

**On L2s:** The Gateway and Locker are the **same contract** (a single Safe that holds tokens and executes directly), since there's no veCRV locker on L2.

**Source:** Standard Gnosis Safe — not a custom contract. Configured via [`src/ProtocolContext.sol`](src/ProtocolContext.sol).

---

#### 5. Allocator (OnlyBoostAllocator) — *The Boost Optimizer*

**What it is:** The contract that decides how to split deposited LP tokens between the Locker (Stake DAO's veCRV position) and the Sidecar (Convex) to maximize CRV boost.

**What it does:**
- On deposit: calculates the optimal split via a quadratic optimization based on:
  - Stake DAO's veCRV balance and delegation
  - Convex's boost from their veCRV position
  - Current gauge weights and inflation rate
  - Existing balances in Locker vs Sidecar
- On withdrawal: determines which source to withdraw from first (prioritizes maintaining optimal boost).
- On rebalance: recalculates and rebalances the entire position.

**Example:** If the DOLA/sUSDe gauge has a total of 100 LP tokens deposited via Stake DAO:
- The Allocator might decide 60 LP should go to the Locker (staked directly in the Curve gauge via veCRV boost) and 40 LP should go to the ConvexSidecar (staked via Convex's boost).
- This split maximizes the combined CRV yield across both boost sources.

**Source:** [`src/integrations/curve/OnlyBoostAllocator.sol`](src/integrations/curve/OnlyBoostAllocator.sol)

---

#### 6. Sidecar (ConvexSidecar) — *The Convex Integration*

**What it is:** A per-gauge contract (deployed as a minimal proxy clone) that stakes LP tokens on Convex to capture their veCRV boost.

**What it does:**
- `deposit()`: Stakes LP tokens into Convex's Booster contract (which deposits into the Curve gauge using Convex's veCRV boost).
- `withdraw()`: Unstakes from Convex's BaseRewardPool and returns LP tokens to the receiver.
- `claim()`: Claims CRV rewards from Convex's BaseRewardPool and sends them to the Accountant.
- `claimExtraRewards()`: Claims CVX and other extra reward tokens and sends them to the RewardReceiver.

**Why a separate contract per gauge?** Each Curve gauge needs its own Sidecar because Convex deposits are per-pool (each pool has a unique `pid` and `BaseRewardPool`). The Sidecar is deployed as a cheap clone via the `ConvexSidecarFactory`.

**Source:** [`src/integrations/curve/ConvexSidecar.sol`](src/integrations/curve/ConvexSidecar.sol)

---

#### 7. ProtocolController — *The Central Registry*

**What it is:** The single source of truth for all protocol component addresses and permissions.

**What it does:**
- Stores the mapping from protocol ID (`bytes4`, e.g., `keccak256("CURVE")`) to all its components: Strategy, Allocator, Accountant, Gateway, Locker, Factory, FeeReceiver.
- Stores the mapping from gauge address to its vault, asset, and reward receiver.
- Manages a granular permission system (`allowed(target, caller, selector)`) that controls which contracts can call which functions.
- Manages valid allocation targets per gauge (which addresses the vault is allowed to send LP tokens to).
- Provides emergency `shutdown(gauge)` and `pause(protocolId)` functions.

**Source:** [`src/ProtocolController.sol`](src/ProtocolController.sol)

---

#### 8. RewardReceiver — *The Extra Rewards Forwarder*

**What it is:** A per-vault minimal proxy clone that receives extra reward tokens (CVX, LDO, incentive tokens, etc.) and forwards them to the vault.

**What it does:**
- Curve gauges allow setting a `rewards_receiver` — when extra rewards are claimed from a gauge, they go to this address.
- The RewardReceiver collects those tokens and pushes them into the RewardVault via `depositRewards()`, which starts a 7-day linear streaming distribution to vault depositors.

**Why it exists:** The Locker calls `gauge.claim_rewards(locker, rewardReceiver)`. The gauge sends extra tokens to the RewardReceiver. The RewardReceiver then distributes them through the vault's extra-rewards mechanism.

**Source:** [`src/RewardReceiver.sol`](src/RewardReceiver.sol)

---

#### 9. Factory (CurveFactory) — *The Vault Deployer*

**What it is:** The contract that deploys new vaults for Curve gauges.

**What it does:**
- `create(pid)`: Given a Convex pool ID, it:
  1. Looks up the Curve gauge from Convex's Booster.
  2. Deploys a RewardVault clone (with the gauge and LP token as immutable args).
  3. Deploys a RewardReceiver clone.
  4. Approves the LP token for the gauge (via Gateway → Locker).
  5. Registers the vault in ProtocolController.
  6. Sets up extra reward tokens (CVX + gauge incentives) on the vault.
  7. Sets the gauge's `rewards_receiver` to the RewardReceiver (via Gateway → Locker).
  8. Deploys a ConvexSidecar clone for the gauge.
  9. Registers both Locker and Sidecar as valid allocation targets.

**Source:** [`src/integrations/curve/CurveFactory.sol`](src/integrations/curve/CurveFactory.sol)

---

### End-to-End Flow: Depositing into a Curve Vault

Here's exactly what happens when you deposit 100 DOLA/sUSDe LP tokens:

```
1. You call RewardVault.deposit(100 LP, yourAddress)

2. Vault asks Allocator: "How should I split 100 LP?"
   → Allocator calculates: 60 to Locker, 40 to Sidecar

3. Vault transfers 60 LP directly to the Locker address
   Vault transfers 40 LP directly to the Sidecar address

4. Vault calls Strategy.deposit(allocation, CHECKPOINT)
   → For the Locker portion:
     Strategy → Gateway (Safe) → Locker → gauge.deposit(60)
     (LP is now staked in the Curve gauge under Stake DAO's veCRV boost)
   → For the Sidecar portion:
     Strategy → Sidecar.deposit(40)
     → Sidecar → Convex Booster.deposit(pid, 40)
     (LP is now staked in Curve gauge via Convex's veCRV boost)

5. Strategy calculates pending CRV rewards for the vault

6. Vault calls Accountant.checkpoint(gauge, address(0), you, 100, pendingRewards)
   → Accountant updates the global reward integral
   → Accountant records your balance of 100 shares
   → You can now earn CRV proportional to your share

7. Vault mints 100 vault tokens to your wallet
```

### End-to-End Flow: Harvesting CRV Rewards

Harvesting is how CRV is actually claimed from gauges and made available to users:

```
1. Harvester calls Accountant.harvest([gauge1, gauge2, ...], data, harvesterAddress)

2. For each gauge, Accountant calls Strategy.harvest(gauge, data):
   → For the Locker:
     Strategy → Gateway (Safe) → Minter.mint_for(gauge, locker)
     (CRV is minted to the Locker based on gauge weight + veCRV boost)
   → For the Sidecar:
     Strategy → Sidecar.claim()
     → Sidecar → Convex BaseRewardPool.getReward()
     (CRV is claimed from Convex and sent to the Accountant)
   → Strategy stores the reward amounts in transient storage (gas optimization)

3. After all gauges, Accountant calls Strategy.flush():
   → Strategy → Gateway (Safe) → Locker → CRV.transfer(accountant, totalAmount)
   (All CRV from all gauges is sent to the Accountant in a single transfer)

4. Accountant deducts fees:
   → Protocol fee (15%) → accrued for the fee receiver
   → Harvest fee (0.5% max, scales down as reward token balance grows) → sent to harvester
   → Total fee cap: 40%

5. Remaining CRV is credited to the vault's reward integral
   → Users' claimable balances increase proportionally
```

### End-to-End Flow: Claiming Rewards

```
1. You call Accountant.claim([gauges], [], yourAddress)
   (optionally pass harvest data to trigger a harvest first)

2. Accountant computes your claimable CRV:
   claimable = pendingRewards + (vaultIntegral - yourIntegral) * yourBalance / 1e27

3. CRV is transferred from the Accountant to your address

4. For extra rewards (CVX, LDO, etc.):
   You call RewardVault.claim([tokens], yourAddress)
   → Vault transfers your accrued extra reward tokens
```

### Contract Relationship Diagram

```
                                    ┌──────────────────┐
                                    │  ProtocolController│
                                    │  (Central Registry)│
                                    └────────┬─────────┘
                                             │ registers all components
               ┌─────────────────────────────┼─────────────────────────────┐
               │                             │                             │
    ┌──────────▼──────────┐     ┌────────────▼────────────┐    ┌──────────▼──────────┐
    │    RewardVault       │     │      Accountant          │    │     Allocator        │
    │  (per gauge/pool)    │     │  (one per protocol)      │    │  (OnlyBoostAllocator)│
    │                      │     │                          │    │                      │
    │ - User deposits/     │────▶│ - Tracks CRV rewards     │    │ - Decides Locker vs  │
    │   withdraws here     │     │ - checkpoint() on every  │    │   Sidecar split      │
    │ - Mints/burns shares │     │   user action            │    │ - Quadratic boost    │
    │ - Manages extra      │     │ - harvest() claims CRV   │    │   optimization       │
    │   rewards (CVX, etc) │     │ - claim() pays users     │    └──────────────────────┘
    └──────────┬───────────┘     └────────────┬────────────┘
               │                              │
               │                              │ calls harvest/flush
               │                              ▼
               │                 ┌────────────────────────┐
               │                 │   Strategy              │
               │                 │  (CurveStrategy)        │
               │                 │                         │
               │                 │ - deposit/withdraw LP   │
               │                 │ - harvest CRV rewards   │
               │                 │ - Executes via Gateway  │
               │                 └─────────┬──────────────┘
               │                           │
               │              ┌────────────┼────────────┐
               │              │ execTransactionFromModule │
               │              ▼                          ▼
               │   ┌──────────────────┐      ┌───────────────────┐
               │   │  Gateway (Safe)   │      │  ConvexSidecar    │
               │   │                   │      │  (per gauge)      │
               │   │ - Gnosis Safe     │      │                   │
               │   │ - Owns the Locker │      │ - Stakes LP on    │
               │   │ - Strategy is a   │      │   Convex          │
               │   │   registered      │      │ - Claims CRV from │
               │   │   Safe module     │      │   BaseRewardPool  │
               │   └────────┬──────────┘      └───────────────────┘
               │            │ instructs
               │            ▼
               │   ┌──────────────────┐       ┌───────────────────┐
               │   │  Locker           │       │  RewardReceiver   │
               │   │                   │       │  (per vault)      │
               │   │ - Holds veCRV     │       │                   │
               │   │ - Stakes LP in    │       │ - Receives extra  │
               │   │   Curve gauges    │◀──────│   rewards from    │
               │   │ - Earns boosted   │       │   gauge           │
               │   │   CRV rewards     │       │ - Forwards to     │
               │   └──────────────────┘       │   RewardVault     │
               │                              └───────────────────┘
               │
               ▼
        ┌──────────────┐
        │  Curve Gauge   │  (external — e.g., DOLA/sUSDe gauge)
        │  Convex Booster│  (external — Convex Finance)
        └──────────────┘
```

### Shared vs Per-Vault Contracts

| Contract | Scope | Deployed Per |
| --- | --- | --- |
| ProtocolController | Global | Once (entire protocol) |
| Accountant | Per protocol | Once per protocol (e.g., one for Curve) |
| Strategy | Per protocol | Once per protocol |
| Allocator | Per protocol | Once per protocol |
| Gateway (Safe) | Per protocol | Once per protocol |
| Locker | Per protocol | Once per protocol |
| RewardVault | Per gauge | One per Curve gauge/pool |
| ConvexSidecar | Per gauge | One per Curve gauge/pool |
| RewardReceiver | Per gauge | One per Curve gauge/pool |
| Factory | Per protocol | Once per protocol |

### Mainnet Deployed Addresses (Curve)

| Contract | Address |
| --- | --- |
| ProtocolController | [`0x2d8BcE1FaE00a959354aCD9eBf9174337A64d4fb`](https://etherscan.io/address/0x2d8BcE1FaE00a959354aCD9eBf9174337A64d4fb) |
| Accountant | [`0x93b4B9bd266fFA8AF68e39EDFa8cFe2A62011Ce0`](https://etherscan.io/address/0x93b4B9bd266fFA8AF68e39EDFa8cFe2A62011Ce0) |
| Strategy | [`0xb010C392F9572aEb5Ea3817e94DC6745421b2bb5`](https://etherscan.io/address/0xb010C392F9572aEb5Ea3817e94DC6745421b2bb5) |
| Allocator (OnlyBoost) | [`0xC0238579E281DaE9403B7A3c1D22a14D61D7De69`](https://etherscan.io/address/0xC0238579E281DaE9403B7A3c1D22a14D61D7De69) |
| Gateway (Safe) | [`0xe5d6D047DF95c6627326465cB27B64A8b77A8b91`](https://etherscan.io/address/0xe5d6D047DF95c6627326465cB27B64A8b77A8b91) |
| Locker | [`0x52f541764E6e90eeBc5c21Ff570De0e2D63766B6`](https://etherscan.io/address/0x52f541764E6e90eeBc5c21Ff570De0e2D63766B6) |
| Factory | [`0xEf9bef9AB7b578eb0654F0cD2C75519c9A3f7FE1`](https://etherscan.io/address/0xEf9bef9AB7b578eb0654F0cD2C75519c9A3f7FE1) |
| ConvexSidecar Factory | [`0x6DFA6232eC23E029d4322115f491a912De9cF9E7`](https://etherscan.io/address/0x6DFA6232eC23E029d4322115f491a912De9cF9E7) |
| Fee Receiver | [`0x60136fefE23D269aF41aB72DE483D186dC4318D6`](https://etherscan.io/address/0x60136fefE23D269aF41aB72DE483D186dC4318D6) |

> Per-vault addresses (RewardVault, ConvexSidecar, RewardReceiver) vary by gauge. You can find all deployed vault addresses in the [offchain registry](https://github.com/stake-dao/offchain-registry/).

### Protocol Flow Diagram

Below is a diagram illustrating the deposit and withdraw flow in Staking v2:

![Staking v2 Flow](./documentation/staking-v2-flow.svg)

---

## Integrated Protocols

| Protocol | Status |
| -------- | ------ |
| Curve | Live |
| Balancer | Live |

> You can find all the deployed Stake DAO contracts [here](https://github.com/stake-dao/offchain-registry/).

## Contributing

> **Note:** Before running or testing the project, you must create a `.env` file in the root of this package and populate it with the required keys from the `.env.example` file. This is necessary for local development and CI to work correctly.

This package is a Foundry-based smart contract project and targets Solidity version `0.8.28`.

### Setup

To install all dependencies for this package, run the following command at the root of the repository:

```sh
pnpm install
```

### Quality

We enforce consistent code style and quality using the following tools:

- **Formatting:** [Forge fmt](https://book.getfoundry.sh/forge/formatting) is used to automatically format Solidity code.
- **Linting:** [solhint](https://github.com/protofire/solhint) is used to lint Solidity code for style and best practices.

To check code formatting and linting, run:

```sh
make lint
```

To automatically fix formatting and linting issues, run:

```sh
make lint-fix
```

Please ensure your code passes these checks before submitting a pull request.

### Testing

We use the **Branching Tree Technique (BTT)** to structure test specifications, which enhances clarity and coverage by modeling test cases as branching decision trees.

#### Branching Tree Technique

Test specifications are written using BTT. For more information, see:

- [Paul R. Berg's Introduction to BTT](https://x.com/PaulRBerg/status/1682346315806539776)
- [BTT Overview by Shubhchain](https://shubhchain.hashnode.dev/smart-contract-testing-made-easy)
- [Example BTT Implementations](https://github.com/PaulRBerg/btt-examples)

#### Generating Tests with Bulloak

We recommend using [Bulloak](https://github.com/alexfertel/bulloak) to generate test files from BTT specifications automatically.

To scaffold test files from your branching tree specification, run:

```sh
bulloak scaffold -w <file_name>.tree -s 0.8.28
```

## Security & Compliance

- **Audits:** The contracts have been audited by Trust Security and Omniscia. Audit reports are available in the [`audit/`](audit/) directory.
- **Permission system:** Granular, contract-level permissions are managed by the ProtocolController.
- **Emergency shutdown:** Both gauge-level and protocol-level shutdowns are available for rapid response to threats.
- **Compliance:** The protocol is non-custodial, open-source, and subject to DAO governance. Users are responsible for their own legal compliance.

## License

This package is licensed under the Business Source License (BSL). See the LICENSE file for details. The BSL expires on **January 1, 2028** or as set on-chain.

## Contact

For questions, support, or partnership inquiries, please contact: [contact@stakedao.org](mailto:contact@stakedao.org)
