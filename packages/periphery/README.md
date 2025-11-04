# Stake DAO Periphery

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
        ######    #####    #####   ####
```

[![Unit Tests](https://github.com/stake-dao/contracts-monorepo/actions/workflows/periphery_tests.yml/badge.svg?branch=main)](https://github.com/stake-dao/contracts-monorepo/actions/workflows/periphery_tests.yml)

## Overview

Periphery hosts Stake DAO’s satellite products that build on top of the core `strategies` and `lockers` packages without creating reverse dependencies. It provides shared tooling, product-level documentation, and deployment workflows for teams that want to integrate Stake DAO positions into broader DeFi flows.

## Contents

- **Router** (`src/router/`) – Universal entrypoint that orchestrates Stake DAO deposits, withdrawals, migrations, claims, and zaps through delegatecall-based modules. See `src/router/README.md` for full architecture, safety guidance, and examples.
- **Lending** (`src/lending/`) – Infrastructure to list Stake DAO vault positions as lending collateral: wrappers, Curve LP oracles, market factories, and liquidation helpers (currently targeting Morpho Blue). Documentation lives in `src/lending/README.md`.

## Working With The Package

1. Browse the product-specific READMEs linked above to understand assumptions, security notes, and integration patterns.
2. Install dependencies from the repository root once with `pnpm install`.
3. Run Periphery tests via `forge test -v`.

Questions or contributions? Reach out at [contact@stakedao.org](mailto:contact@stakedao.org).
