# Stake DAO Votemarket Infrastructure

## Overview

Stake DAO Votemarket Infrastructure is the periphery layer that powers cross-chain operations for Votemarket V2. It bundles the L1-to-L2 messaging components, L1 block oracle updates, campaign management tooling, and optional hooks for handling leftovers and downstream incentives.

> [!Important]
> These contracts are privileged infrastructure. Most entrypoints are restricted to governance, whitelisted Votemarket instances, or LaPoste. Integrators should treat them as operational tooling rather than end-user contracts.

## Package Layout

- `bundler/` - Multicall wrapper that batches Votemarket actions, block proof updates, and token bridging through LaPoste.
- `remote/` - L1 governance and campaign management modules that send cross-chain payloads.
- `oracle/` - L1 block broadcast and L2 oracle updater for epoch-level block headers.
- `hooks/` - Optional reward hooks for distributing or bridging leftovers.
- `helpers/` - Convenience contracts for campaign setup and reward distribution (see `helpers/README.md`).
- `interfaces/` - Interfaces for LaPoste, token factory, remotes, and proof verifiers.

## Remote Campaign Management

The `remote/` contracts handle L1-initiated actions that need to execute on L2 Votemarket deployments.

- `CampaignRemoteManager` sends create/manage/close/update-manager payloads to L2, bridging reward tokens through LaPoste and the TokenFactory. The contract enforces L1-only usage, validates chain IDs, and requires whitelisted Votemarket addresses.
- `Remote` is a base module for sending a single payload to multiple destination chains and validating LaPoste callbacks.
- `VMGovernanceHub` uses `Remote` to broadcast governance actions across Votemarket and Oracle deployments (fee settings, protection lists, governance transfers, and destination chain config).

## L1 Block Oracle Updates

The `oracle/` module keeps L2 Votemarket oracles in sync with L1 block data.

- `L1Sender` broadcasts the previous L1 block number, hash, and timestamp through LaPoste after a protection window at the start of each weekly epoch.
- `L1BlockOracleUpdater` receives L1 broadcasts on L2 (or can be called directly) and inserts the epoch block header into each registered oracle.
- During the daily protection window (first two hours of the UTC day), only governance can trigger updates; after that, anyone can.

## Bundler and Proof Utilities

The `bundler/` module provides a single entrypoint for batching common workflows.

- `Bundler` combines Votemarket calls (`updateEpoch`, `claim`), RLP-based proof updates, and cross-chain token bridging under a `multicall` interface.
- `VM` exposes passthroughs to Votemarket updates and claims.
- `RLPVerifier` forwards block/account/point proof submissions to the configured verifier.
- `Bridge` wraps LaPoste token bridging using the TokenFactory's wrapped token mapping.

## Hooks

Hooks can be configured on Votemarket campaigns to handle unspent rewards.

- `LeftoverDistributorHook` forwards leftovers to a per-campaign recipient (defaulting to the campaign manager) and supports governance overrides.
- `IncentiveGaugeHook` collects leftovers on L2 and bridges them to Ethereum mainnet for redistribution via Merkl. It batches incentives by epoch and only accepts tokens that have a mainnet mapping in the TokenFactory.

## Helpers

- `DepositHelper` (see `helpers/README.md`) automates creating multiple campaigns from a single reward deposit. It supports per-gauge weights, exclusion lists, hooks, gas settings, and per-vote limits.

## Operational Notes

- Most contracts require explicit governance setup (whitelists, remotes, or oracle lists) before they can be used safely.
- Cross-chain calls depend on LaPoste and its TokenFactory mappings. Only tokens with L1 mappings can be bridged.
- Treat hooks and helpers as operational tooling. End-user flows should remain in the core Votemarket package [here](../../../votemarket/).

## Contact

[contact@stakedao.org](mailto:contact@stakedao.org)
