# regent-contracts

For product builds, open [Autolaunch](AUTOLAUNCH.md) or [Keyfleet](keyfleet/README.md).
Each has separate compiler settings and library revisions. Run the commands below for the shared Regents project only.

To check Keyfleet, run these commands in a clean Regents checkout with Foundry 1.8.6 and Solidity 0.8.26.

```sh
git submodule update --init -- contracts/keyfleet/lib/forge-std contracts/keyfleet/lib/openzeppelin-contracts
cd contracts/keyfleet
forge fmt --check
forge build
script/check_bytecode.sh
forge test --offline
```

The [October 6 Revstake v2 record](revstake-v2/deployments/base-mainnet/README.md)
explains the factory used by [Keyfleet treasuries](keyfleet/src/KeyfleetTreasury.sol).
Check the matching deployment record before interpreting an address. A preparation packet alone does not establish deployment.

[![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)](LICENSE)
[![Solidity ^0.8.26](https://img.shields.io/badge/solidity-%5E0.8.26-lightgrey)](https://soliditylang.org)
[![Built with Foundry](https://img.shields.io/badge/built%20with-foundry-lightgrey)](https://getfoundry.sh)
[![Chain: Base](https://img.shields.io/badge/chain-base-lightgrey)](https://base.org)

The canonical home for Regent Solidity: contract source, Foundry tests, deployment scripts,
verified deployment records, canonical ABIs, and the chain-contract manifest. It is maintained
by Regents Labs and covers the shared, staking, and Autolaunch contract families.

> [!IMPORTANT]
> No release is currently admitted by this repository's chain manifest. Some historical
> contracts represented here are already live on Base; the empty manifest means this checkout
> has not admitted a new deployment from the current tree. Files under `deployments/` remain
> historical reconstructions rather than records of a release made from this tree.

## Quickstart

You need [mise](https://mise.jdx.dev), which runs the Foundry version pinned in `mise.toml`
(the formatter's layout changes between versions). Clone with submodules, then build:

```bash
mise install
git submodule update --init --recursive
forge build
```

Formatting and static analysis:

```bash
forge fmt --check
slither .
```

## Where this sits

This directory is one component of the Regents monorepo:

```text
  platform/     regents.sh: Phoenix, LiveView and Ash web app and HTTP API
  contracts/    Solidity, ABIs, deployment records and the chain manifest   ◀ this directory
  blog/         the site's blog posts
  plugins/      home for standalone runtime plugin packages (none yet)
```

## Stack

| Layer | What | Pin |
| --- | --- | --- |
| Language | Solidity | `^0.8.26` across `src/`, with two files pinned to `0.8.28` |
| Toolchain | Foundry (`forge`) 1.8.3, pinned in `mise.toml` | `auto_detect_solc`, optimizer on at 200 runs, `via_ir` |
| Static analysis | Slither | configured by `slither.config.json` |
| Dependencies | git submodules under `lib/` | exact revisions recorded in `foundry.lock` |
| Target chains | Base mainnet (`8453`) and Base Sepolia | RPC endpoints supplied by environment variables |

Dependencies include forge-std, OpenZeppelin Contracts, Solady, Solmate, Permit2, Safe smart
account, Uniswap v4 core and periphery, and the UERC20 factory. `foundry.lock` records the
exact commit of each; treat it as the source of truth over any version written in prose.

## Repository layout

```text
src/shared/       Shared auth, libraries, and interfaces
src/staking/      RegentRevenueStaking
src/autolaunch/   Autolaunch factory, CCA, launch fees, vesting, revenue split
script/           Deployment and example scripts
contracts/        chain-contracts.yaml manifest and draft economics manifests
deployments/      Per-network deployment records (base-mainnet, base-sepolia)
docs/             Security notes, migration inventory
reference/        Read-only reference copies of prior implementations
bin/gate.sh       The repository gate script
```

## The live REGENT staking contract

`RegentRevenueStaking` runs on Base at `0xb027Dc261636E30Cbc0fE25b2F8e1ed273354AB5`, owned by
the Safe `0x9fa152B0EAdbFe9A7c5C0a8e1D11784f22669a3e`, which is also its treasury recipient.
`src/staking/RegentRevenueStaking.sol` is its verified source.

- Each `depositUSDC` pays stakers by their share of all REGENT (the supply figure the
  contract was deployed with), not by their share of what is staked. The rest goes to the
  treasury pot, which the Safe can withdraw.
- Unstaking has no lock-up, so a holder can stake, trigger a deposit, unstake and claim in
  one transaction. What they gain comes out of the treasury pot, not from other stakers.
- Contracts that pay this staking contract at an address fixed when they were deployed:
  the Patchbay escrow `0x170FA3C1bD90220AF4c4609078a1016d01be7681`, and the Patchbay Offers
  escrow once it is deployed. **Before this staking contract is ever paused or retired,
  push the revenue owed in each of them first**: a paused contract refuses their deposits,
  and they can never point at a new one. Any new staking contract needs new escrows with it.

## Treasury steps

Two rules for the Safe when it moves money in or out of the staking contract:

1. **Never withdraw the whole USDC treasury residual.** Leave at least 1 USDC (1,000,000
   units) in `treasuryResidualUsdc`. A USDC claim's rounding overage is paid from it, and
   `claimUSDC` reverts when the residual cannot cover that overage.
2. **Keep the REGENT reward pool funded ahead of emissions.** Check that
   `regentRewardShortfall()` is 0. When it is not, fund the pool with `fundRegentRewards`
   or lower the rate with `setEmissionAprBps`. Claims pay all or nothing, so early claimers
   drain a short pool and later claimers are left waiting.

## Boundaries

This repository owns Solidity source, Foundry tests, deployment scripts, verified deployment
records, canonical ABIs, the chain-contract manifest, and contract version history. It does
not own HTTP or CLI contracts, Ash resources, workflow logic, UI, or projection workers —
those live in the other components of this monorepo and in the separate product repositories.

Archived Autolaunch contracts are not promoted here automatically. A contract family moves in
only through an explicit source-of-truth and deployment migration, decided by the founder.

## Configuration

| Variable | Required | What it is for |
| --- | --- | --- |
| `BASE_MAINNET_RPC_URL` | For the `base` RPC alias | Base mainnet JSON-RPC endpoint used by fork tests and scripts. |
| `BASE_SEPOLIA_RPC_URL` | For the `base_sepolia` RPC alias | Base Sepolia JSON-RPC endpoint. |

> [!WARNING]
> Deployment is founder-gated. Deployment scripts are prepared here and run only with explicit
> founder authorisation. Nothing in this repository authorises you to broadcast a transaction,
> and none of the scripts should be pointed at a funded key without that authorisation.

> [!WARNING]
> Never put a private key, mnemonic, or keystore password in this repository, in an
> environment file, or on a command line. Deployment signing happens outside this tree.

## Checks

These must pass before a change is proposed:

| Command | What it does |
| --- | --- |
| `forge build` | Compiles every contract. |
| `forge fmt --check` | Fails on any formatting drift. |
| `slither .` | Static analysis against `slither.config.json`. |

`bin/gate.sh` runs the repository's own combined gate.

## The rest of the monorepo

| Directory | What it is | What it deliberately does not do |
| --- | --- | --- |
| `platform/` | The Phoenix, LiveView, and Ash application behind regents.sh: public pages, the signed-in shell, the HTTP API, $REGENT staking and Animata pass redemption. | It does not hold Solidity source or user signing keys; wallet actions remain browser-signed. |
| `blog/` | The site's blog posts, rendered by `platform/`. | It holds content only. |
| `plugins/` | The home for standalone runtime plugin packages; none exist yet. | Agent-runtime integrations live in the separate regents-cli repository until a package moves here. |

The shared design system and the Elixir libraries, the shared profile among them, stay
separate sibling repositories, and Autolaunch keeps its own repository.

## License

MIT — see [LICENSE](LICENSE). Dependencies under `lib/` keep their own licenses.
