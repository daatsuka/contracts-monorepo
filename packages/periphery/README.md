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
        ######    #####    #####   #### Periphery
```

[![Unit Tests](https://github.com/stake-dao/contracts-monorepo/actions/workflows/periphery_tests.yml/badge.svg?branch=main)](https://github.com/stake-dao/contracts-monorepo/actions/workflows/periphery_tests.yml)

## Overview

Periphery collects lightweight products that extend Stake DAO's core offerings without coupling back to them. Modules rely on `shared`, `strategies`, or `lockers`, while those packages never import from `periphery`.

## Modules

- **Router:** On-chain entry point that composes strategies and lockers for integrators.

## Development

- Foundry project targeting Solidity `0.8.28`.
- Install dependencies once from the repo root with `pnpm install`.
- Lint and format via `make lint`; auto-fix with `make lint-fix`.
- Run package tests with `forge test -v --fail-fast`.

## License

Business Source License (BSL). See `LICENSE` for details.

## Contact

[contact@stakedao.org](mailto:contact@stakedao.org)
