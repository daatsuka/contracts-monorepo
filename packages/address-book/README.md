# Stake DAO Address Book

```
              ######
      ####################
    ############################
  ##################################
 ######################################
#########################################
######        ##########################
 #####        #########################
  #######   ###############   ## #######
    #####  ############     #### ######
          ###### #####     ##### ######
         ######   #####    #####  #####
        ######    #####    #####   #### Address Book
```

[![Synchronization](https://github.com/stake-dao/contracts-monorepo/actions/workflows/book_synchronization.yml/badge.svg?branch=main)](https://github.com/stake-dao/contracts-monorepo/actions/workflows/book_synchronization.yml)

## Overview

The Stake DAO Address Book is the canonical, up-to-date mapping of all protocol and product smart contract addresses used by Stake DAO and its ecosystem. It serves as the **single source of truth** for addresses referenced by other smart contract packages, scripts, and off-chain integrations.

- **Centralized Address Management:** All protocol and product addresses are maintained in one place, ensuring consistency and reducing the risk of errors across the Stake DAO codebase.
- **Automation:** The CI pipeline automatically exports the address book to both JSON and Markdown formats and uploads them to the [Stake DAO Offchain Registry](https://github.com/stake-dao/offchain-registry/tree/main/data/address-book) for use in documentation, monitoring, and integrations.
- **Reference:** Other smart contract packages and off-chain tools should import addresses from here, not hardcode them elsewhere.

## Where to find the address book library files

- All Solidity address book libraries are located in [`src/`](./src/).
- Each file corresponds to a protocol and network, and may contain multiple libraries for different products or sections (e.g., Locker, Strategy, Votemarket).
- Example:
  - `CurveEthereum.sol` — Curve protocol addresses on Ethereum
  - `SDEthereum.sol` — Stake DAO core addresses on Ethereum
  - `SpectraBase.sol` — Spectra protocol addresses on Base

### File categories

| Pattern                   | Purpose                                            | Included in output           |
| ------------------------- | -------------------------------------------------- | ---------------------------- |
| `{Protocol}{Network}.sol` | Protocol/product addresses                         | Yes                          |
| `SD{Network}.sol`         | Stake DAO core addresses                           | Yes                          |
| `External{Network}.sol`   | Third-party addresses (tokens, oracles, factories) | No (excluded by SKIP config) |

### `External*` files

`External*` files contain generic third-party addresses that are not tied to any specific protocol Stake DAO integrates with: tokens (USDC, WETH), oracles (Chainlink price feeds), deployer factories (CREATE2, Safe), and cross-chain infrastructure (LayerZero). They exist so that Stake DAO contracts can import them on-chain, but they are **excluded from the generated JSON and Markdown outputs** by the `SKIP` config.

### Library conventions

Each protocol file can contain multiple Solidity libraries. Two naming conventions coexist, each with a distinct role:

**`{Protocol}Protocol`** libraries (e.g., `CurveProtocol`, `BalancerProtocol`) hold addresses that belong to the external protocol itself, not to Stake DAO. These are addresses like the protocol's governance token, veToken, gauge controller, or booster. They exist so that Stake DAO contracts can import them on-chain, but they are **excluded from the generated outputs** by the `SKIP` config.

**`{Protocol}{Product}`** libraries (e.g., `CurveLocker`, `CurveStrategy`, `BalancerVotemarket`) hold Stake DAO-owned contract addresses for a specific product built on top of that protocol. These are the contracts Stake DAO deploys and operates (lockers, strategies, votemarkets, accumulators, etc.). They are **included in the generated outputs** and represent the core of the address book.

When creating a new protocol file, separate concerns:

- External protocol addresses go in `{Protocol}Protocol`
- Stake DAO product addresses go in `{Protocol}{Product}` (one library per product)

## CI Automation & Outputs

- The CI pipeline automatically generates and uploads:
  - **`address-book.json`** — Enriched, hierarchical address book with protocol metadata, chain info, and explorer links.
  - **`README.md`** — Human-friendly Markdown address book with tables and direct links.
- Both files are available in the [Stake DAO Offchain Registry](https://github.com/stake-dao/offchain-registry/tree/main/data/address-book).
- **Do NOT run the scripts manually.** The output files are git-ignored and will be generated automatically by the CI pipeline on every relevant change.

## Scripts

The [`scripts/`](./scripts/) directory contains automation tools for generating address book outputs:

- **`generate-json-book.js`**
  Scans all Solidity files in `src/`, extracts `address` and `bytes32` constants, and outputs an enriched `address-book.json`.
  - Extracts both `address internal constant` and `bytes32 internal constant` declarations
  - Enriches output with protocol metadata (name, description, priority) and chain info (chain ID, explorer URL)
  - Resolves explorer URLs for addresses and Morpho market URLs for `MARKET_*_ID` bytes32 constants
  - Applies configurable exclusion filters (see `SKIP` array in the script) to skip files, libraries, or individual constants

- **`generate-md-book.js`**
  Converts `address-book.json` into a human-friendly Markdown file (`generated/README.md`).
  - Organizes by protocol, chain, and category
  - Sorts protocols by priority (Stake DAO first), then alphabetically
  - Renders tables with direct explorer/Morpho links

**Usage (for reference only):**
Run the scripts sequentially from the package root:

```sh
pnpm run generate-json
pnpm run generate-md
```

### JSON output structure

```json
{
  "protocols": {
    "<protocolKey>": {
      "name": "Display Name",
      "description": "...",
      "priority": 1,
      "key": "<protocolKey>",
      "chains": {
        "<chainKey>": {
          "key": "<protocolKey>-<chainId>",
          "id": 1,
          "name": "Ethereum",
          "explorer": "https://etherscan.io/address/",
          "contracts": [
            {
              "name": "CONSTANT_NAME",
              "address": "0x...",
              "category": "strategy",
              "url": "https://..."
            }
          ]
        }
      }
    }
  },
  "lastUpdated": "ISO date string",
  "totalContracts": 476
}
```

## Contributing

To contribute to the address book, please follow these guidelines:

- **Add new addresses** by creating or updating the appropriate file in `src/` following the conventions below.
- **Review your Solidity changes locally.** Generated outputs will be uploaded and distributed by CI for documentation and integration purposes.

### DOs

- **Follow the filename convention:**
  `ProtocolNetwork.sol` (e.g., `CurveEthereum.sol`, `SDBase.sol`, `PendleArbitrum.sol`)
- **Use the correct structure:**
  Each file may define one or more Solidity `library` blocks, typically grouped by product (e.g., `library CurveLocker { ... }`, `library CurveStrategy { ... }`).
- **Declare constants with the correct types:**
  ```solidity
  address internal constant TOKEN = 0x...;
  bytes32 internal constant MARKET_ID = 0x...;
  ```
- **Capitalize all constant labels:**
  Use uppercase for all label names (e.g., `TOKEN`, `LOCKER`, `GAUGE_CONTROLLER`).
- **Group addresses logically:**
  By protocol, network, and product as appropriate, using separate libraries within the same file if needed.
- **Document any special cases or placeholders.**

### DON'Ts

- **Don't use non-standard naming or structure:**
  The scripts rely on strict conventions for parsing.
- **Don't use non-constant or non-internal variables:**
  Only `address internal constant` and `bytes32 internal constant` are supported.
- **Don't use lowercase or mixed-case for labels:**
  Always use uppercase.
- **Don't add unrelated logic or functions:**
  These files are for address and bytes32 constants only.
- **Don't duplicate addresses across files unless necessary.**

## Additional Notes

- **This package is the single source of truth for all Stake DAO addresses.**
  All other packages and integrations should reference addresses from here.
- **For questions or issues, open an issue or contact the Stake DAO engineering team.**
