# Regents platform

[![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)](../LICENSE)
[![Elixir 1.20](https://img.shields.io/badge/elixir-1.20-lightgrey)](https://elixir-lang.org)
[![Phoenix 1.8](https://img.shields.io/badge/phoenix-1.8-lightgrey)](https://www.phoenixframework.org)
[![Ash 3.39](https://img.shields.io/badge/ash-3.39-lightgrey)](https://ash-hq.org)
[![PostgreSQL 17](https://img.shields.io/badge/postgres-17-lightgrey)](https://www.postgresql.org)

The Regents platform is the unified one-site Regent web application, built by Regents Labs on Phoenix, LiveView, and Ash. Centered on **Regents Cloak** (`0.9.3 Beta` download, install, guides, and checksum hubs) and **Techtree** (verifiable uplift for agent Skills, Models, Evals, and Environments), it also hosts **Keyfleet**, **Patchbay**, **Autolaunch**, **Regents Mobile** (`/ios`), Hosted MCP / Official MCP Registry endpoints, and the public HTTP API. From a product's docs, choose **Open** to enter its workspace. The tool dialog lists the names agents use in the browser.

> [!IMPORTANT]
> This is a live, in-development application, not a demo. It runs against PostgreSQL, signs
> people in through Privy, and reads Base mainnet. Product surfaces are closed by default and
> only open when a deployment says so explicitly.

## Shared dependencies

Twelve elixir-utils packages are this repository's own folders under `../shared`, each at
the folder it has in elixir-utils, and `mix.exs` names them by path: `ens`, `privy`,
`ash_components/identity`, `ash_components/payments`, `ash_components/agents`, `blog`,
`agent_access`, `format`, `points`, `http`, `sprites` and `credo_ash`. A change to one is
an ordinary change in this repository. `../shared/SOURCE.json` records the elixir-utils
commit they are copied from; a newer library commit is taken in by copying the packages
again from it and moving that commit. `siwa` and `regent_chain` from elixir-utils, and
`regent_ui` from design-system, stay git dependencies, each pinned to one commit at the
top of `mix.exs`; `mix deps.get` fetches them. To move a pin, change its ref and run
`mix deps.update <name>`.
The shared profile (`regent_identity`) is `../shared/ash_components/identity`; a person's
name on every page is the one saved there.
Do not clone recursive Solidity submodules for a web-only change.

## Quickstart

Run these commands from `platform/`.
You need Erlang, Elixir, Node, and PostgreSQL at the versions pinned in `.tool-versions`.

```bash
createdb regents_dev
cp .env.example .env
touch .env.local
printf '%s\n' 'source_env .env' 'source_env_if_exists .env.local' > .envrc
mix setup
# Put the Privy values in .env.local first (docs/local-privy-auth.md).
direnv allow
mix regents.setup_local_auth
mix phx.server
```

The site is then at `http://localhost:4000`. Sign-in needs real Privy credentials — see
[docs/local-privy-auth.md](docs/local-privy-auth.md) for where they come from and how to load
them. The values are loaded from `.env` and `.env.local` through direnv; put real values
only in the ignored `.env.local`, never in `.env.example`, and commit none of the three.
Without `PRIVY_APP_ID` and `PRIVY_VERIFICATION_KEY` the site refuses to start. A worktree
has no settings files of its own, so start it from the worktree's `platform` folder with
`direnv exec <main checkout>/platform mix phx.server`.

`mix regents.setup_local_auth` creates the shared tables and runs every migration. After
that, `mix ecto.migrate`, `mix ecto.rollback` and `mix ecto.migrations` work on Regents'
own migration ledger, `regents_app.schema_migrations`, the same one the release uses:
`mix.exs` gives each of them `--prefix regents_app`.

> [!NOTE]
> The local flow talks to one loopback PostgreSQL database, `regents_dev`, on
> `127.0.0.1`, and database startup stays off unless it is explicitly enabled. What does
> leave the machine: Privy for sign-in verification, the configured Base RPC endpoint for
> Stake and Redeem reads, and the Sprites API when Formation runtimes are used.

## Product ownership

| Product | Start with |
| --- | --- |
| [Keyfleet](keyfleet/) | Personal Fleet access, tasks, notebooks and Git |
| [Autolaunch](autolaunch/) | Auctions, quotes, wallet review and contract records |

See the [Regents monorepo overview](../README.md) for current components and related products.
Techtree’s Results and Wallet Bench keep the selected view in the page address. A result link can be shared with its filters and task outcome, and a wallet test links back to its originating view.

Each product owns its API and authorization; retained cross-product commands are not
a promise that their old server routes still exist.

## Configuration

Read at runtime by `config/runtime.exs`. Values come from your ignored `.env.local` in
development and from the deployment's secret store in production.

| Variable | Required | What it is for |
| --- | --- | --- |
| `PRIVY_APP_ID` | For sign-in | The Privy application that browser sign-in runs against. |
| `PRIVY_VERIFICATION_KEY` | For sign-in | Privy's PEM-encoded ES256 verification **public** key — not the app secret. The value is the PEM with real line breaks, for example `fly secrets set PRIVY_VERIFICATION_KEY="$(cat privy-verification-key.pem)"`. |
| `SIWA_SERVER_URL` | For signed agent requests | Base URL of the `siwa-server` verification service. |
| `SIWA_AUDIENCE` | For signed agent requests | Audience value required for agent request verification. |
| `SIWA_ACTIVITY_READ_TOKEN` | No | The reader key for the sign-in service's agent activity, which gives the account menu each agent's last active site and the Agents page each agent's sites by day. `Regents.Account.Agents.ActivityReading` keeps each agent's reading for five minutes. Unset means neither shows activity. |
| `SPRITES_TOKEN` | For Formation | Server-only token used to provision and inspect Formation runtimes. |
| `BASE_READ_RPC_URL` | Yes in production | Base mainnet JSON-RPC endpoint for Stake, Redeem and the Patchbay Offers market reader. Development falls back to a public endpoint. |
| `PATCHBAY_OFFERS_MARKET` | No | Patchbay publisher's market address on Base. Leave unset for the free sandbox only. |
| `PATCHBAY_OFFERS_FROM_BLOCK` | With `PATCHBAY_OFFERS_MARKET` | Decimal block number from the factory's `MarketCreated` receipt for this market. The reader includes this block. |
| `PATCHBAY_OFFERS_PUBLISHER_KEY` | Only to open buying | Publisher signing key for purchase admissions. Leave unset to keep buying closed. |
| `REGENTS_APP_SURFACES` | Yes in production | `on` opens the product surfaces. Anything else keeps them closed, so a typo closes rather than opens. Boot fails in production if unset. |
| `PHX_HOST` | Yes in production | Public hostname the endpoint builds URLs from. |
| `SECRET_KEY_BASE` | Yes in production | Session signing secret; must be at least 64 bytes. |
| `PORT` | No | HTTP port. Defaults to `4000`. |
| `REGENTS_DEV_DATABASE` | No | Local only: the loopback database a local copy uses. Defaults to `regents_dev`; the name must end in `_dev`. With `PORT`, a branch runs beside the main checkout. |
| `REGENTS_DEPLOYMENT_ROLE` | Yes in production | `production`, `staging` or `reader`, naming which venue this deployment is. There is no default: boot fails in production if it is unset or anything else. Each role admits only its own database hosts. `reader` is the read-only venue (the one-site preview): it admits production's host only when the address signs in as `regents_preview_reader`, never migrates, and runs the site read-only. Locally, `reader` signs the dev database in as that login. |
| `DATABASE_POOLED_URL` | Yes in production | Pooled Postgres connection string. Rejected unless it is a well-formed PostgreSQL URL for an approved target. |
| `DATABASE_DIRECT_URL` | Only when migrating | Direct Postgres connection string, used by the migration release command. |
| `REGENTS_DATABASE_TARGET_MODE` | When migrating under the `production` role | Must be `production`. Any other value refuses the migration. |
| `REGENTS_DATABASE_CLUSTER_ID` | For a remote target | Must match the approved cluster, in development and when migrating under the `production` role. |
| `REGENTS_DATABASE_CLUSTER_NAME` | For a remote target | Must match the approved cluster name. Set neither this nor the id to stay on the loopback database. |
| `REGENTS_RELEASE_COMMAND` | Set by the release | `migrate` switches the boot into migration mode. |
| `ETHEREUM_READ_RPC_URL` | No | Ethereum mainnet JSON-RPC endpoint for the signed-in wallet's ENS name and picture. Unset, the lookup is skipped. |
| `OPENSEA_API_KEY` | For Redeem holdings | Server-only OpenSea key for the Redeem owned-NFT lookup. Unset, the lookup reports unavailable. Each visitor may start six lookups a minute across all of their pages (`:opensea_lookups_per_minute`), counted by network address: people who share one address (an office, a mobile network) share those six, and past them the page reports the lookup unavailable and offers manual entry. |
| `REGENTS_ADMINS` | No | Comma-separated Privy user ids of the site's admins. Only they can open the saved errors at `/admin/errors`, the messages left for the team at `/admin/messages` and agent pictures at `/admin/pictures`, and publish articles; anyone else gets the not-found page. |
| `TECHTREE_BOOTSTRAP_CHANNEL` | To serve Techtree's catalog | The channel Techtree's catalog is imported on and served from (`Regents.Techtree.Catalog`). Unset, it is `development`; every carried snapshot is `stable`, the channel techtree.sh serves. |
| `TECHTREE_CATALOG_ROOT` | No | A folder holding a generated catalog bundle outside the release. Unset, the bundle in `priv/techtree/catalog` is used. |
| `TECHTREE_CATALOG_CHANNEL` | No | For a staged rehearsal: sets the channel and the bundle in `priv/techtree/catalog` together. `TECHTREE_BOOTSTRAP_CHANNEL` and `TECHTREE_CATALOG_ROOT` win when set. |
| `AUTOLAUNCH_BASE_DEPLOYMENT` | No | Outside production only: absolute path of the file describing Autolaunch's Base deployment. Unset or empty, there is none. Production ignores it and reads `priv/autolaunch/deployment/base.json` from the release, labelled `base-mainnet`, with `base-stocks.json` beside it. |
| `AUTOLAUNCH_BASE_DEPLOYMENT_ID` | With `AUTOLAUNCH_BASE_DEPLOYMENT` | A label for that Base deployment. Boot fails when the Base deployment is set without it. |
| `AUTOLAUNCH_BASE_STOCKS_DEPLOYMENT` | No | Absolute path of the file describing Autolaunch's Base Stocks deployment, which extends the Base one. Boot fails when it is set without `AUTOLAUNCH_BASE_DEPLOYMENT`. |
| `AUTOLAUNCH_ROBINHOOD_DEPLOYMENT` | No | Absolute path of the file describing Autolaunch's Robinhood deployment. Unset or empty, there is none. |

## Public HTTP surface

`contracts/api-contract.openapiv3.yaml` is the source of truth for the API; the table below
is a map, not the contract.

| Route | Method | Purpose |
| --- | --- | --- |
| `/healthz` | GET | Liveness check, used by the Fly health check. |
| `/api/v1/health` | GET | The same check in JSON for Sentinel, agents and the command line, with each product: `{"status": "ok", "migrations_applied": true, "products": {"regents": "ok", "cloak": "ok", "techtree": "ok"}}`. A product that does not answer reads `unavailable` and `status` reads `degraded`; Techtree also reads `unavailable` while no catalog release is active on its channel (`TECHTREE_BOOTSTRAP_CHANNEL`); the answer stays 200 unless the database does not answer (503). |
| `/auth/privy/session` | POST, DELETE | Start and end a browser session. |
| `/` and `/app`, `/stake`, `/redeem` | LiveView | The public home page and the signed-in product shell. |
| `/api/v1/messages/:topic` | POST | A paired agent leaves the team a private message (`leaveMessage`). |
| `/admin/messages` | LiveView | The team reads the messages left for it; the site's admins only. |
| `/admin/pictures` | LiveView | The team removes an agent's picture that breaks the rules; the site's admins only. |

`/healthz` and every `/api` path share one budget of 120 requests a minute per client
address, and pairing also has its own 10 a minute, as in ash-template
(`RegentsWeb.Endpoint`, `RegentAgentAccess.RateLimit`). Every answer carries the
`RateLimit` and `RateLimit-Policy` headers. Request bodies over a megabyte are refused.

## Repository layout

```text
lib/regents/            Ash domains: one folder per product (stake/, redeem/,
                        account/; cloak.ex), chain/ shared by Stake and Redeem,
                        and the site's own domains
lib/regents_web/        Endpoint, router, the shell and site pages; each product's
                        pages, controllers, components and plugs in one folder
                        (stake/, redeem/, cloak/, account/), and chain/
lib/mix/tasks/          Local setup, contract sync, and route-handoff checks
contracts/              The OpenAPI contract, chain-contract manifest, and ABIs
config/                 Compile-time and runtime configuration
assets/                 TypeScript and CSS, built with esbuild
priv/                   Migrations, static assets, generated resource snapshots
docs/                   Local setup guides, operations notes, plans, and specs
scripts/                Techtree's catalog sync (sync_catalog.exs)
rel/                    Release overlays, including the migrate command
```

## Checks

The full platform gate is `make check-platform`, run from the repository root.
`make check-required-fixes` (`scripts/check-required-fixes.exs`, against ash-template's
registry on its main branch) confirms the twelve copied packages load from `../shared` at
their library folders, every other shared library is pinned to a full commit with its
history, every required Hex fix is locked, every required fix to a pinned library is in
its history, and every required fix to a copied package is in the history of the commit
`../shared/SOURCE.json` names, as GitHub answers it. `make check-siwa-latest`
(`scripts/check-siwa-latest.sh`) fails until the site is on the newest SIWA: the Makefile's
`REGENTS_CLI_REV` is the newest regents-cli release's tag commit, the agent guide names
that release, its commit and its wheel's SHA256, every install line names it, the tool
manifest's `cli.release` is it, and the elixir-utils commit `platform/mix.exs` pins
contains the newest change to `siwa/siwa-elixir/apps/siwa`. For focused changes, run the checks that
exercise the changed behavior; retain the full gate for protected changes.

It runs `mix precommit` (`~14s` fast local gate), checks 100% CSS token purity via `node ../scripts/check-css-tokens.mjs .` (`0` violations), builds the assets, then runs the TypeScript typecheck. `mix precommit` compiles with warnings as errors, checks unused dependency locks, audits the Hex packages, checks formatting, runs Credo in strict mode and Sobelow, enforces `xref <= 3` compile-connected depth with `0` cycles, and verifies the Ash codegen, DB 10× index hygiene, usage rules, and route handoff are up to date. Internal service integrations (such as Fileverse) talk over Flycast IPv6 (`6PN`).

## Deployment

> [!WARNING]
> Deploying runs `/app/bin/migrate` as its release command, so a deploy writes database
> migrations. Every deployment must name its venue in `REGENTS_DEPLOYMENT_ROLE`, and
> each role admits only its own database hosts. The `reader` role (the one-site
> preview, `fly.preview.toml`) has no release command and refuses to migrate. Under the `production` role the migration
> path refuses to run unless `REGENTS_DATABASE_TARGET_MODE` is `production`, both
> cluster settings name the approved production cluster, and `FLY_APP_NAME` is not a
> retired application. Production boot
> also fails unless `REGENTS_APP_SURFACES`, `BASE_READ_RPC_URL`, `PHX_HOST`, and a
> 64-byte `SECRET_KEY_BASE` are all set. `/app/bin/pending-migrations` reports what a
> deployed database and the release image disagree about, without applying anything.
> Confirm the target and its secrets before running a deploy.
>
> A deploy never applies a change to the shared Identity, Agents, Points or Payments
> database; it refuses to start while one its shared libraries carry is
> missing. `/app/bin/migrate-shared` applies them and prints each one, or `none`. Every
> site carries this same command; the site whose release first carries a change runs it
> once from the new image, on a one-off machine, before that image's deploy, and only on
> the founder's own named go for each change. `/app/bin/pending-migrations` from the same image lists what it
> would apply under `shared-pending:`, without applying anything.

Autolaunch's paired-agent swap and revenue-payment preparation are off by default.
The site operator can expose them independently with `AUTOLAUNCH_AGENT_SWAPS=true`
and `AUTOLAUNCH_AGENT_PAYMENTS=true` on an open Base deployment. They return unsigned
wallet steps through signed HTTP and hosted MCP. A person's linked wallet signs and
sends each step. The server prepares the review without executing the transaction.

The image is built from `Dockerfile` and the Fly configuration lives in `fly.toml`.
`make deploy` runs `make release` first (the full check, then the image's database commands practised on a throwaway database), then `scripts/deploy.sh` deploys only a commit that is on `origin/main` and sets `SOURCE_COMMIT`; a build without it stops, as in `ash-template`. Deploys to `regents-sh-web` are strictly serialized (never run concurrent Fly deploys against the same app, and never poll CI or builds with `gh run watch` tight loops).

### Techtree's catalog

The generated catalog snapshots ship in `priv/techtree/catalog`. Booting never imports
or publishes one. On the release machine, with `TECHTREE_BOOTSTRAP_CHANNEL` set, each
runs like the other release commands, on the direct database connection:

```sh
REGENTS_RELEASE_COMMAND=migrate /app/bin/regents eval 'Regents.Release.techtree_import_catalog("<full source revision>")'
REGENTS_RELEASE_COMMAND=migrate /app/bin/regents eval 'Regents.Release.techtree_list_bootstrap_releases()'
REGENTS_RELEASE_COMMAND=migrate /app/bin/regents eval 'Regents.Release.techtree_publish_bootstrap("sha256:<64 hex>")'
```

Publishing an earlier staged bootstrap release is the rollback. Locally,
`mix techtree.catalog.verify --source-revision <revision>` checks a snapshot without
the database, `mix techtree.catalog.import --source-revision <revision> --channel stable`
imports one, and `scripts/sync_catalog.exs` adds a newly generated snapshot.

## Related products

Use the [current product directory](../README.md#related-products).

## License

MIT — see [LICENSE](../LICENSE).

## Shared private profile

`/account` is the signed-in person's own page, the same on every Regent site: its tabs are Account, Agents, Points, Wallets, Connections and Names, and the page starts in ash-template. The private `/api/v1/profile` contract,
served by the shared `regent_identity` library, provides `GET` and `PATCH` for the person
signed in on this site (a change carries the session's forms token) or a paired agent's
signed request (`RegentsWeb.Account.ProfileOwner`). A profile is made at sign-in.
Personal X verification comes from signed Privy evidence. Product sessions,
permissions and existing payout identities remain product-owned.

Run `mix assets.build` after changing a shared library. All deployments must use one Privy application and
one PostgreSQL destination before profiles can be shared between sites.
Regents owns the explicit identity migration; consumers do not run it on startup.
Do not repoint existing databases or replay migration histories: legacy identity
mappings, schema collisions and a recovery copy require a separate verified cutover.
See the identity package README and CLI private-profile contract for proof handling.

Historical names on `/account/names` read the preserved `regent_names` tables through Ash.
`GET /api/v1/claims` requires fresh paired Privy proofs and returns only records owned
by verified linked wallets. It is paginated and read-only; private payments and
entitlements are preserved separately. Import these tables through the reviewed
preservation workflow before enabling the display against production records.

## Public reads for agents

Published papers, Articles, the AI & SCIFI book list and public Regent profiles can
be read without sign-in under `/api/v1/reading/*` and `/api/v1/regents/{slug}`. They
use the same publication rules as the pages, so drafts and future-dated posts stay
hidden. The browser WebMCP tools, `cli/regents/commands.json` and
`priv/public/openapi.json` describe the same routes; change all three together.
