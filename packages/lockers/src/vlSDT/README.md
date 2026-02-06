# vlSDT migration

This document lists important details about the migration from veSDT to the vlSDT model.

## Outdated compiler version

The veSDT contract is built with Vyper v0.2.16, which is outdated and deprecated. That version is not aligned with our other Vyper contracts and contains a serious bug. The bug does not affect the current contract (neither v1 nor v2); it is described below. Take care when updating the contract.

Because this older contract breaks our compilation toolchain, it has been excluded from Forge’s automatic build. After the v2 implementation was frozen, it was compiled and the output was stored in [veSDT.json](./veSDT.json). The bytecode in that file is the source of truth: it is used by both the migration tests and scripts. Any change to the implementation requires recompiling and updating the JSON. Use these commands to generate the ABI, bytecode, runtime bytecode, and method identifiers:

```sh
docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/vlSDT/veSDT.vy -f abi
docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/vlSDT/veSDT.vy -f bytecode
docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/vlSDT/veSDT.vy -f bytecode_runtime
docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/vlSDT/veSDT.vy -f method_identifiers
```

Vyper 0.2.16 also lacks features such as immutable variables and the ability to expose a constant as public without writing a getter manually.

## Storage layout shift

In Vyper 0.2.16, each `@nonreentrant('lock')` decorator allocates its own storage slot (this is the known reentrancy bug fixed in v0.3.1). Our contract is not affected thanks to its minimal logic and adherence to the checks–effects–interactions pattern. Adding `@nonreentrant` to a new function would, however, shift the storage layout and break upgrades. Do not add or change `@nonreentrant` usage in future updates.

To generate the storage layout with the correct compiler version:

```sh
docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/vlSDT/veSDT.vy -f layout
```

Always verify the layout before upgrading, especially given this bug.

Upgrading the compiler has not been pursued because 0.3.0 introduced a type error that would require code changes. Those changes could introduce arithmetic inconsistencies and severe production issues.

### Sources

- [GitHub](https://github.com/vyperlang/vyper/pull/2391)
- [Hackmd](https://hackmd.io/@vyperlang/HJUgNMhs2)
