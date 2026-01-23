# Gas Benchmark: MPT vs ZK Proofs

**Date:** 2026-01-22

**Epoch:** 1769040000

**Chain:** Arbitrum

**Fork Block:** 423,918,572

# MPT Proof System (Current)

## setAccountData Transactions - Full Details

## Transaction 1

| Field        | Value                                                                                     |
| ------------ | ----------------------------------------------------------------------------------------- |
| **Hash**     | `0x2774506397a98c21014a563ac0243083eef472da61772fceff6586fc57a02094`                      |
| **Arbiscan** | https://arbiscan.io/tx/0x2774506397a98c21014a563ac0243083eef472da61772fceff6586fc57a02094 |
| **Target**   | `0xc727cb1d104e7ad2a81d001a5f75e9558cc8d2d9` (Curve Verifier)                             |
| **Calldata** | 14,276 bytes (13.94 KB)                                                                   |
| **Gas Used** | 3,106,216                                                                                 |
| **Calls**    | 2 setAccountData                                                                          |

### Calls

| #   | Account                                      | Name            | Gauge                                        | Proof   |
| --- | -------------------------------------------- | --------------- | -------------------------------------------- | ------- |
| 1   | `0x52f541764e6e90eebc5c21ff570de0e2d63766b6` | Stake DAO veCRV | `0xc26f3c4f14e90649260a19896e27674ba188862e` | 6.59 KB |
| 2   | `0x989aeb4d175e16225e39e87d0d97a3360524ad80` | Convex veCRV    | `0x26f7786de3e6d9bd37fcf47be6f2bc455a21b74a` | 6.56 KB |

**Total Proof:** 13.16 KB

## Transaction 2

| Field        | Value                                                                                     |
| ------------ | ----------------------------------------------------------------------------------------- |
| **Hash**     | `0x015705820fe5d74463464f30dc540593e345ba6263ac53bffd2ff70a5cd61f78`                      |
| **Arbiscan** | https://arbiscan.io/tx/0x015705820fe5d74463464f30dc540593e345ba6263ac53bffd2ff70a5cd61f78 |
| **Target**   | `0x895936a83c8d992ce94898f04ad6a93ed0a33efb` (Balancer Verifier)                          |
| **Calldata** | 6,724 bytes (6.57 KB)                                                                     |
| **Gas Used** | 1,520,095                                                                                 |
| **Calls**    | 1 setAccountData                                                                          |

### Calls

| #   | Account                                      | Name       | Gauge                                        | Proof   |
| --- | -------------------------------------------- | ---------- | -------------------------------------------- | ------- |
| 1   | `0xaf52695e1bb01a16d33d7194c28c42b10e0dbec2` | Aura veBAL | `0x9b237fa1958e3022464343137738926d38815801` | 6.06 KB |

**Total Proof:** 6.06 KB

## Transaction 3

| Field        | Value                                                                                     |
| ------------ | ----------------------------------------------------------------------------------------- |
| **Hash**     | `0x084a2bcac9f45bed1f69654bcdc773ed48acc3cdd7aa804f398db6329e869976`                      |
| **Arbiscan** | https://arbiscan.io/tx/0x084a2bcac9f45bed1f69654bcdc773ed48acc3cdd7aa804f398db6329e869976 |
| **Target**   | `0x895936a83c8d992ce94898f04ad6a93ed0a33efb` (Balancer Verifier)                          |
| **Calldata** | 19,940 bytes (19.47 KB)                                                                   |
| **Gas Used** | 4,527,049                                                                                 |
| **Calls**    | 3 setAccountData                                                                          |

### Calls

| #   | Account                                      | Name            | Gauge                                        | Proof   |
| --- | -------------------------------------------- | --------------- | -------------------------------------------- | ------- |
| 1   | `0xea79d1a83da6db43a85942767c389fe0acf336a5` | Stake DAO veBAL | `0x4eb7c7fd67b9b2c24d9ff1601ccda5a01bd40c7f` | 6.03 KB |
| 2   | `0x9cc56fa7734da21ac88f6a816af10c5b898596ce` | Tetu veBAL      | `0x4eb7c7fd67b9b2c24d9ff1601ccda5a01bd40c7f` | 6.22 KB |
| 3   | `0xaf52695e1bb01a16d33d7194c28c42b10e0dbec2` | Aura veBAL      | `0x4eb7c7fd67b9b2c24d9ff1601ccda5a01bd40c7f` | 6.34 KB |

**Total Proof:** 18.59 KB

## Transaction 4

| Field        | Value                                                                                     |
| ------------ | ----------------------------------------------------------------------------------------- |
| **Hash**     | `0x1be101c3a2ab0387b6e128982721999d28644035c1eaa038612456f447a19222`                      |
| **Arbiscan** | https://arbiscan.io/tx/0x1be101c3a2ab0387b6e128982721999d28644035c1eaa038612456f447a19222 |
| **Target**   | `0x895936a83c8d992ce94898f04ad6a93ed0a33efb` (Balancer Verifier)                          |
| **Calldata** | 19,844 bytes (19.38 KB)                                                                   |
| **Gas Used** | 4,116,494                                                                                 |
| **Calls**    | 3 setAccountData                                                                          |

### Calls

| #   | Account                                      | Name       | Gauge                                        | Proof   |
| --- | -------------------------------------------- | ---------- | -------------------------------------------- | ------- |
| 1   | `0x9cc56fa7734da21ac88f6a816af10c5b898596ce` | Tetu veBAL | `0xd5a0eb558d62780b10ecc202d0049b89f6145073` | 6.12 KB |
| 2   | `0xaf52695e1bb01a16d33d7194c28c42b10e0dbec2` | Aura veBAL | `0xd5a0eb558d62780b10ecc202d0049b89f6145073` | 6.38 KB |
| 3   | `0xaf52695e1bb01a16d33d7194c28c42b10e0dbec2` | Aura veBAL | `0xcf72a84edaae931385e84fb4c2edee07a32822a6` | 6.00 KB |

**Total Proof:** 18.50 KB

## Users Summary

| Address                                      | Protocol        | Inserts | Total Proof |
| -------------------------------------------- | --------------- | ------- | ----------- |
| `0x52f541764e6e90eebc5c21ff570de0e2d63766b6` | Stake DAO veCRV | 1       | 6.59 KB     |
| `0x989aeb4d175e16225e39e87d0d97a3360524ad80` | Convex veCRV    | 1       | 6.56 KB     |
| `0xea79d1a83da6db43a85942767c389fe0acf336a5` | Stake DAO veBAL | 1       | 6.03 KB     |
| `0x9cc56fa7734da21ac88f6a816af10c5b898596ce` | Tetu veBAL      | 2       | 12.34 KB    |
| `0xaf52695e1bb01a16d33d7194c28c42b10e0dbec2` | Aura veBAL      | 4       | 24.78 KB    |

---

## Gauges Summary

| Address                                      | Users | Total Proof |
| -------------------------------------------- | ----- | ----------- |
| `0x26f7786de3e6d9bd37fcf47be6f2bc455a21b74a` | 1     | 6.56 KB     |
| `0x4eb7c7fd67b9b2c24d9ff1601ccda5a01bd40c7f` | 3     | 18.59 KB    |
| `0x9b237fa1958e3022464343137738926d38815801` | 1     | 6.06 KB     |
| `0xc26f3c4f14e90649260a19896e27674ba188862e` | 1     | 6.59 KB     |
| `0xcf72a84edaae931385e84fb4c2edee07a32822a6` | 1     | 6.00 KB     |
| `0xd5a0eb558d62780b10ecc202d0049b89f6145073` | 2     | 12.50 KB    |

---

## MPT Grand Total

| Metric               | Value      |
| -------------------- | ---------- |
| Transactions         | 4          |
| setAccountData calls | 9          |
| Unique Users         | 5          |
| Unique Gauges        | 6          |
| Total Calldata       | 59.36 KB   |
| Total Proof Data     | 56.31 KB   |
| Total Gas            | 13,269,854 |

# ZK Proof System (New)

## Overview

The ZK proof system uses SP1 (Succinct Processor 1) to generate PLONK proofs that verify voting data off-chain, then submits a single compact proof on-chain for verification.

| Component                | Address                                                              |
| ------------------------ | -------------------------------------------------------------------- |
| **SP1 Verifier Gateway** | `0x3B6041173B80E77f038f3F2C0f9744f04837185e`                         |
| **Program vKey**         | `0x00448714119471bb39b1dc6372b9e1b43c326a0867d2b14cbab9819bcea6d4ff` |

## ZK Proof - Curve

| Field               | Value               |
| ------------------- | ------------------- |
| **Proof Size**      | 868 bytes (0.85 KB) |
| **Public Values**   | 608 bytes (0.59 KB) |
| **Total Calldata**  | ~1.44 KB            |
| **Gas Used**        | 477,058             |
| **Account Results** | 2                   |

### Account Results

| #   | Account                                      | Gauge                                        |
| --- | -------------------------------------------- | -------------------------------------------- |
| 1   | `0x52f541764e6e90eebc5c21ff570de0e2d63766b6` | `0xc26f3c4f14e90649260a19896e27674ba188862e` |
| 2   | `0x989aeb4d175e16225e39e87d0d97a3360524ad80` | `0x26f7786de3e6d9bd37fcf47be6f2bc455a21b74a` |

## ZK Proof - Balancer

| Field               | Value                 |
| ------------------- | --------------------- |
| **Proof Size**      | 868 bytes (0.85 KB)   |
| **Public Values**   | 1,568 bytes (1.53 KB) |
| **Total Calldata**  | ~2.38 KB              |
| **Gas Used**        | 877,041               |
| **Account Results** | 7                     |

### Account Results

| #   | Account                                      | Gauge                                        |
| --- | -------------------------------------------- | -------------------------------------------- |
| 1   | `0xaf52695e1bb01a16d33d7194c28c42b10e0dbec2` | `0x9b237fa1958e3022464343137738926d38815801` |
| 2   | `0xea79d1a83da6db43a85942767c389fe0acf336a5` | `0x4eb7c7fd67b9b2c24d9ff1601ccda5a01bd40c7f` |
| 3   | `0x9cc56fa7734da21ac88f6a816af10c5b898596ce` | `0x4eb7c7fd67b9b2c24d9ff1601ccda5a01bd40c7f` |
| 4   | `0xaf52695e1bb01a16d33d7194c28c42b10e0dbec2` | `0x4eb7c7fd67b9b2c24d9ff1601ccda5a01bd40c7f` |
| 5   | `0x9cc56fa7734da21ac88f6a816af10c5b898596ce` | `0xd5a0eb558d62780b10ecc202d0049b89f6145073` |
| 6   | `0xaf52695e1bb01a16d33d7194c28c42b10e0dbec2` | `0xd5a0eb558d62780b10ecc202d0049b89f6145073` |
| 7   | `0xaf52695e1bb01a16d33d7194c28c42b10e0dbec2` | `0xcf72a84edaae931385e84fb4c2edee07a32822a6` |

## ZK Grand Total

| Metric              | Value     |
| ------------------- | --------- |
| Transactions        | 2         |
| Account Results     | 9         |
| Total Proof Data    | 1.70 KB   |
| Total Public Values | 2.12 KB   |
| Total Calldata      | ~3.82 KB  |
| Total Gas           | 1,354,099 |

# Comparison: MPT vs ZK

## Gas Consumption

```
╔════════════════════════════════════════════════════════════════╗
║                   GAS COMPARISON: MPT vs ZK                    ║
╠════════════╦═══════════════╦═══════════════╦═══════════════════╣
║ Protocol   ║ MPT Gas       ║ ZK Gas        ║ Savings           ║
╠════════════╬═══════════════╬═══════════════╬═══════════════════╣
║ Curve      ║ 2,862,279     ║ 477,058       ║ 83%               ║
║ Balancer   ║ 9,464,480     ║ 877,041       ║ 90%               ║
╠════════════╬═══════════════╬═══════════════╬═══════════════════╣
║ TOTAL      ║ 12,326,759    ║ 1,354,099     ║ 89%               ║
╚════════════╩═══════════════╩═══════════════╩═══════════════════╝
```

## Side-by-Side Comparison

| Metric            | MPT        | ZK        | Improvement       |
| ----------------- | ---------- | --------- | ----------------- |
| **Total Gas**     | 12,326,759 | 1,354,099 | **89% reduction** |
| **Transactions**  | 4          | 2         | 50% fewer         |
| **Calldata Size** | 59.36 KB   | ~3.82 KB  | **93% reduction** |
| **Proof Data**    | 56.31 KB   | 1.70 KB   | **97% reduction** |
| **Data Inserts**  | 9          | 9         | Same coverage     |

## Key Insights

1. **Gas Savings**: ZK proofs reduce gas consumption by **89%** on average
   - Curve: 83% savings (2,385,221 gas saved)
   - Balancer: 90% savings (8,587,439 gas saved)

2. **Calldata Efficiency**: ZK proofs are **15x smaller** than MPT proofs
   - MPT: 56.31 KB of Merkle Patricia proofs
   - ZK: 1.70 KB of PLONK proofs + 2.12 KB public values

3. **Batching Advantage**: Single ZK proof can verify multiple accounts
   - MPT: Requires separate proof for each account/gauge pair
   - ZK: One proof per protocol, regardless of account count

4. **Scalability**: ZK proof size remains constant (~868 bytes) regardless of the number of accounts verified, while MPT proofs scale linearly with account count

---

# Cost Analysis

## Market Conditions

_Snapshot taken on January 23, 2026 at 11:00 CET_

| Parameter               | Value                              |
| ----------------------- | ---------------------------------- |
| **Arbitrum Gas Price**  | 20,186,000 wei (0.020 gwei)        |
| **Ethereum Gas Price**  | 64,268,531 wei (0.064 gwei)        |
| **ETH Price**           | $2,914 USD                         |
| **ZK Proof Generation** | $0.10 per proof (Succinct Network) |

> **Note:** For simplicity, this benchmark only accounts for L2 execution gas costs on Arbitrum. The L1 Data Posting Cost has been omitted. In practice, L1 data costs would further favor ZK proofs due to their 93% smaller calldata size (3.82 KB vs 59.36 KB).

---

## MPT Transaction Costs

### Per Transaction Breakdown

| Transaction | Target            | Gas            | Arbitrum (ETH) | Arbitrum (USD) | Ethereum (ETH) | Ethereum (USD) |
| ----------- | ----------------- | -------------- | -------------- | -------------- | -------------- | -------------- |
| Tx 1        | Curve Verifier    | 3,106,216      | 0.000063       | $0.18          | 0.000200       | $0.58          |
| Tx 2        | Balancer Verifier | 1,520,095      | 0.000031       | $0.09          | 0.000098       | $0.28          |
| Tx 3        | Balancer Verifier | 4,527,049      | 0.000091       | $0.27          | 0.000291       | $0.85          |
| Tx 4        | Balancer Verifier | 4,116,494      | 0.000083       | $0.24          | 0.000265       | $0.77          |
| **Total**   | -                 | **13,269,854** | **0.000268**   | **$0.78**      | **0.000853**   | **$2.49**      |

---

## ZK Proof Costs

### Per Protocol Breakdown

| Protocol     | Gas           | Arbitrum (ETH) | Arbitrum (USD) | Ethereum (ETH) | Ethereum (USD) |
| ------------ | ------------- | -------------- | -------------- | -------------- | -------------- |
| Curve        | 477,058       | 0.000010       | $0.03          | 0.000031       | $0.09          |
| Balancer     | 877,041       | 0.000018       | $0.05          | 0.000056       | $0.16          |
| **Subtotal** | **1,354,099** | **0.000027**   | **$0.08**      | **0.000087**   | **$0.25**      |

### Total ZK Cost (including proof generation)

| Component             | Arbitrum  | Ethereum  |
| --------------------- | --------- | --------- |
| On-chain verification | $0.08     | $0.25     |
| Proof generation (×2) | $0.20     | $0.20     |
| **Total**             | **$0.28** | **$0.45** |

---

## Final Cost Comparison

```
╔═══════════════════════════════════════════════════════════════════════════╗
║                         COST COMPARISON: MPT vs ZK                        ║
╠════════════╦═══════════════════════════════╦══════════════════════════════╣
║            ║           ARBITRUM            ║           ETHEREUM           ║
╠════════════╬═══════════════╦═══════════════╬══════════════╦═══════════════╣
║ System     ║ Cost          ║ Savings       ║ Cost         ║ Savings       ║
╠════════════╬═══════════════╬═══════════════╬══════════════╬═══════════════╣
║ MPT        ║ $0.78         ║ -             ║ $2.49        ║ -             ║
║ ZK         ║ $0.28         ║ 64%           ║ $0.45        ║ 82%           ║
╠════════════╬═══════════════╬═══════════════╬══════════════╬═══════════════╣
║ Saved      ║ $0.50         ║               ║ $2.04        ║               ║
╚════════════╩═══════════════╩═══════════════╩══════════════╩═══════════════╝
```

| Metric                 | Arbitrum | Ethereum |
| ---------------------- | -------- | -------- |
| **MPT Total Cost**     | $0.78    | $2.49    |
| **ZK Total Cost**      | $0.28    | $0.45    |
| **Absolute Savings**   | $0.50    | $2.04    |
| **Percentage Savings** | **64%**  | **82%**  |

---

## Cost Insights

1. **Higher savings on Ethereum**: ZK proofs provide **82% cost reduction** on Ethereum vs **64%** on Arbitrum
   - Ethereum's higher gas prices make the constant proof generation cost ($0.20) relatively smaller
   - On L2s, proof generation represents a larger portion of total cost

2. **Proof generation is fixed cost**: The $0.10 per proof on Succinct Network doesn't scale with data size
   - MPT: Cost scales linearly with number of accounts/gauges
   - ZK: Cost remains ~constant regardless of batch size

3. **Break-even analysis**: ZK proofs are more cost-effective when:
   - On Ethereum: Always cheaper (even for small batches)
   - On Arbitrum: Cheaper when batch contains more than ~1-2 accounts

4. **Projected savings at scale**: For epochs with more activity:
   - ZK proof cost stays nearly constant (~$0.30-0.50)
   - MPT cost grows linearly with number of claims
