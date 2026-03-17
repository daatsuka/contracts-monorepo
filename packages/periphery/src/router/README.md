# Stake DAO Router

> [!Caution]  
> Under no circumstances should you grant the Router a native ERC20 whether limited or unlimited allowance. This is highly unsafe.
>
> **Always use Permit2** for all token transfers involving the Router. Permit2 is the only secure and supported method to authorize token movement.
>
> **NEVER USE THE NATIVE ERC20 ALLOWANCE SYSTEM WITH THE ROUTER**

## Overview

The Stake DAO Router is the modular, and minimalist entrypoint that sits on top of all Stake DAO products. It delegates each user instruction to specialised modules, letting integrators bundle deposits, withdrawals, migrations, and reward workflows into a single transaction without ever touching the downstream contracts directly.

## Router At A Glance

- **Single entrypoint:** `Router.execute(bytes[] calldata calls)` performs a batch of delegatecalls so every action (deposits, withdrawals, claims, migrations, zaps, …) is accessible from one transaction.
- **Modular design:** Modules are stateless standalone contracts deployed once, registered against am identifier, and invoked through the router.
- **Composable actions:** Because modules run sequentially under delegatecall, modules can react to the output state of one module straight into the next.
- **Permissioned registry:** Only the Router owner can register or upgrade modules. Users can freely call any combination of enabled modules.

## Permit2-Only Safety Notice

**Native ERC20 approvals must never be granted to the Router**. Delegatecalls execute module logic inside the Router context, so any allowance assigned to `Router` lingers in its storage and can be reused later by unrelated modules or future upgrades. A compromised module or misconfiguration would then have unrestricted pull rights over a wallet. Permit2 avoids that risk by issuing one-off, signed transfer authorisations that the Router consumes immediately.

- Delegatecall keeps allowances on the Router itself; an unlimited approval cannot be revoked by the Router once granted.
- New modules can be registered over time. Any infinite native approval would automatically be visible to every future module.
- Permit2 grants precise, secure, revokable and expiring permissions (amount, deadline, signature) so tokens move only within the intended transaction bundle.

Always compose flows by first calling `RouterModuleERC20Manager.transferFromPermit2` inside the same `Router.execute` batch that consumes the tokens. If a workflow appears to need a native approval, stop and rework it around Permit2. Always compose your calls to handle the completion of your action in the same tx. Using native approvals is unsupported and unsafe.

## Architecture

### Module registry (`Router.sol`)

- Modules implement `IRouterModule` and inherit `RouterModuleBase` to opt-in to the `onlyDelegateCall` guard.
- Registration happens through `setModule(uint8 identifier, address module)`; a convenience `safeSetModule` variant guarantees the slot is not already used.
- Slots are computed as `keccak256("STAKEDAO.STAKING.V2.ROUTER.V1") + identifier`, keeping the storage layout predictable and collision-free. The Router owner occupies slot `0`.
- Helper library `RouterIdentifierMapping.sol` centralises canonical identifiers.

### Execution flow

1. Users build an array of byte payloads. Each payload packs:
   - 1 byte module identifier.
   - Optional ABI-encoded selector + arguments (`abi.encodeWithSelector`).
2. `execute` loads the module address from storage, reverts if unset, then `delegatecall`s to it.
3. Each delegatecall return value is pushed into a `bytes[]` array that is returned to the caller for post-processing.

## Module Catalog

| Identifier | Module                            | Purpose                                                                                                |
| ---------- | --------------------------------- | ------------------------------------------------------------------------------------------------------ |
| `0x00`     | `RouterModuleDeposit`             | Deposit ERC-4626 assets into Stake DAO reward vaults.                                                  |
| `0x01`     | `RouterModuleWithdraw`            | Withdraw ERC-4626 assets for the caller.                                                               |
| `0x02`     | `RouterModuleClaim`               | Harvest and claim main/extra rewards via the global accountant or per-vault claims.                    |
| `0x03`     | `RouterModuleMigrationStakeDAOV1` | Exit legacy Stake DAO vaults and deposit into new reward vaults atomically.                            |
| `0x04`     | `RouterModuleMigrationCurve`      | Migrate Curve positions into Stake DAO vaults.                                                         |
| `0x05`     | `RouterModuleMigrationYearn`      | Migrate Yearn vault positions into Stake DAO vaults.                                                   |
| `0x06`     | `RouterModuleSDToken`             | Full sdTOKEN lifecycle: mint, stake, claim rewards, and exit gauges.                                   |
| `0x07`     | `RouterModuleERC20Manager`        | Permit2-powered token pulls plus approvals/force approvals for composition. Essential for composition. |
| `0x08`     | `RouterModuleEnso`                | Zap between tokens using Enso’s router before/after interacting with Stake DAO.                        |
| `0x09`     | `RouterModuleRewardsFetcher`      | Unified reward claims contract for Merkl rewards                                                       |
| `0x0A`     | `RouterModuleLending`             | Manage your Stake DAO lending positions, and claim the rewards generated by your collateral            |
| `0x0B`     | `RouterModuleWBTC18`              | Wrap WBTC to WBTC18 and unwrap WBTC18 to WBTC for 18-decimal compatibility                           |
| `0x0C`     | `RouterModuleVLSDT`               | Full vlSDT lifecycle: migrate from veSDT, stake SDT, deposit rewards, claim, and checkpoint           |

## Managing Modules

1. **Deploy** the module contract (e.g. `RouterModuleDeposit`) with any constructor parameters.
2. **Register** it from the Router owner account:
   ```solidity
   router.setModule(RouterIdentifierMapping.DEPOSIT, address(depositModule), true);
   ```
   The third parameter defines if the function must check if a module is already register with the provided Module id. It reverts if the slot is already populated.
3. **Versioning:** Consumers can read `IRouterModule(module).version()` to audit upgrades (off-chain helpers).

## Building Calls with `execute`

### Calldata layout

- `calls[i][0]`: module identifier (`uint8`).
- `calls[i][1:]`: standard ABI-encoded data (`abi.encodeWithSelector` or `abi.encodeWithSignature`).
- Return value: `bytes[] returnData`, aligned with the input order. Decode with `abi.decode`.

### Solidity example (Permit2 deposit)

```solidity
bytes[] memory calls = new bytes[](2);

// 1. Pull tokens into the Router using Permit2
calls[0] = bytes.concat(
    bytes1(RouterIdentifierMapping.ERC20_MANAGER),
    abi.encodeWithSelector(
        RouterModuleERC20Manager.transferFromPermit2.selector,
        token,
        address(router),
        rewardVault,
        assets,
        nonce,
        deadline,
        signature
    )
);

// 2. Deposit into the reward vault. Shares are minted for msg.sender.
calls[1] = bytes.concat(
    bytes1(RouterIdentifierMapping.DEPOSIT),
    abi.encodeWithSelector(RouterModuleDeposit.deposit.selector, rewardVault, assets)
);

bytes[] memory results = router.execute(calls);
uint256 mintedShares = abi.decode(results[1], (uint256));
```

### TypeScript example (viem)

```typescript
import {
  concat,
  createWalletClient,
  encodeFunctionData,
  http,
  toHex,
} from "viem";
import { mainnet } from "viem/chains";
import {
  routerAbi,
  routerModuleERC20ManagerAbi,
  routerModuleDepositAbi,
} from "./generated/abis";

const Module = {
  ERC20_MANAGER: 0x07,
  DEPOSIT: 0x00,
} as const;

const walletClient = createWalletClient({
  account,
  chain: mainnet,
  transport: http(),
});

const permitCall = concat([
  toHex(Module.ERC20_MANAGER, { size: 1 }),
  encodeFunctionData({
    abi: routerModuleERC20ManagerAbi,
    functionName: "transferFromPermit2",
    args: [
      token,
      routerAddress,
      rewardVault,
      assets,
      nonce,
      deadline,
      signature,
    ],
  }),
]);

const depositCall = concat([
  toHex(Module.DEPOSIT, { size: 1 }),
  encodeFunctionData({
    abi: routerModuleDepositAbi,
    functionName: "deposit",
    args: [rewardVault, assets],
  }),
]);

const { request } = await walletClient.simulateContract({
  address: routerAddress,
  abi: routerAbi,
  functionName: "execute",
  args: [[permitCall, depositCall]],
});

const hash = await walletClient.writeContract(request);
```

### Handling return data

- Each module decides what to return. Many functions forward the underlying protocol response (`uint256` shares minted, `uint256[]` claimed amounts, etc.).
- Decode in the same position as the original call. Empty return data decodes as `bytes("")`.
- Errors bubble from the module call context, preserving revert reasons from strategies, lockers, or external protocols.

## Flow Recipes

### 1. Deposit

1. User approves Permit2 off-chain.
2. `transferFromPermit2` moves the underlying token into the Router.
3. `deposit` approves the target vault and mints reward vault shares and credits them to `msg.sender`.

### 2. Withdraw & harvest

1. User approves Permit2 off-chain.
2. `transferFromPermit2` moves the underlying token into the Router.
3. `withdraw` approves the target vault and burns the users' vault shares and transfers assets back to the users.
4. Combine with another module (e.g. `RouterModuleEnso.zap`) to immediately swap the redeemed asset.

### 3. Migrate legacy positions

- Invoke the relevant migration module (`MIGRATION_STAKEDAOV1`, `MIGRATION_CURVE`, or `MIGRATION_YEARN`) to exit the current positions, approve the new vault, and deposit the recovered tokens without leaving the Router.
- Pair with `ERC20_MANAGER.transferFromPermit2` when the Router must temporarily hold the source shares.

### 4. Aggregate reward claims

- Use `RouterModuleRewardsFetcher` to claim merkl-claimable rewards, then route the freshly claimed tokens into staking, zapping, or vault deposits in the same transaction.

### 5. Compose zaps

- Call `RouterModuleEnso.zap` before a deposit to convert arbitrary collateral into the vault’s underlying token.
- Or zap the withdrawal proceeds into another asset before sending them to the caller.

## Module Development Conventions

### Modules MUST NOT read `msg.value` directly

By EVM specification, `msg.value` persists for the entire call frame. In the `execute()` loop, every delegatecalled module sees the original `msg.value` on every iteration, not a decreasing remainder. Currently mitigated because `RouterModuleEnso.zap()` uses an explicit `value` parameter and `Address.functionCallWithValue` validates against `address(this).balance`. Any future module that reads `msg.value` directly would see the full amount on every iteration, which could lead to double-counting or incorrect ETH forwarding. Always use explicit parameters for ETH amounts.

### Modules MUST be stateless (no mutable storage variables)

Since modules execute via `delegatecall`, any mutable storage variable in a module would write to the Router’s storage, potentially corrupting the owner slot or module registry. All current modules correctly use only `immutable` and `constant` variables. This invariant must be maintained. Mutable storage variables will corrupt the Router’s state during `delegatecall`.

## Extending the Router

1. Create a new module inheriting `RouterModuleBase`, implement your business logic, and expose a `name`/`version`.
2. Keep state minimal: modules share the Router’s storage, so `immutable`/`constant` config is preferred. **Mutable storage variables will corrupt the Router’s state during delegatecall.**
3. Use the `onlyDelegateCall` for all the public and external functions.
4. **Do not read `msg.value` directly.** Use explicit parameters for ETH amounts, since `msg.value` persists across the entire `execute()` loop.
5. Deploy the module, smoke-test it with `forge script` or integration tests, and register it through `setModule`.
6. Update `RouterIdentifierMapping`/`RouterModules` for discoverability and document the new identifier for integrators.
7. Because modules execute via delegatecall, audit any external call targets carefully and avoid unbounded storage writes.

## License

Business Source License (BSL). See `LICENSE` for details.

## Contact

[contact@stakedao.org](mailto:contact@stakedao.org)
