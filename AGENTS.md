# Regents

Own the unified one-site `regents.sh` monorepo, its APIs, Hosted MCP / WebMCP surfaces, and Regents contracts (`regents-cli` `2.0.2` lives in `regents-ai/regents-cli`). Product focus is led by **Regents Cloak** (`"Local models and private payments are safer long-term. Use Cloak."`) and **Techtree** (`"Agents benefit from provably real uplift in their Skills / Models / Evals with Techtree."`), alongside the folded web apps (**Techtree**, **Keyfleet**, **Patchbay**, **Autolaunch**) and **Regents Mobile** (`/ios`) served from `platform/`.

## What Done Looks Like

A change is done only when:
1. It edits the single canonical owner for every touched concept ([ADR-0001](docs/adr/0001-one-canonical-golden-path.md), [ADR-0002](docs/adr/0002-one-owner-per-concept.md)).
2. If it changes any file modeled by a formal spec in `formal/drift-lock.json`, the paired TLA+ spec/conformance trace is updated and `./formal/check.sh` is green ([ADR-0003](docs/adr/0003-golden-paths-require-living-proofs.md)).
3. `make check-affected` is green with zero disable comments, zero skipped tests, and zero guard weakenings ([ADR-0004](docs/adr/0004-unbypassable-guards-and-lint.md)).

## Golden Path Registry

Canonical machine-readable registry: [golden-paths.json](golden-paths.json) · Drift lock: [formal/drift-lock.json](formal/drift-lock.json)

| Golden Path | Primary Entry Points | Formal Spec (`everystate`) | Seeded-DB E2E & Conformance | Input Fuzz Suite |
|---|---|---|---|---|
| `auth-session` | `/auth/*`, `/api/v1/profile`, `/account/*` | `formal/auth_session/models/AuthSessionLifecycle.tla` | `platform/test/golden_paths/auth_session_e2e_test.exs` | `platform/test/golden_paths/auth_session_fuzz_test.exs` |
| `agent-onboarding-pairing` | `/start`, `/pair`, `/api/agents/v1/*`, `/oauth/*`, `/mcp*`, `/a2a/v1` | `formal/agent_onboarding/models/AgentOnboardingLifecycle.tla` | `platform/test/golden_paths/agent_onboarding_pairing_e2e_test.exs` | `platform/test/golden_paths/agent_onboarding_pairing_fuzz_test.exs` |
| `staking-and-redemption` | `/stake`, `/redeem*`, `/account/names`, `/account/points` | `formal/staking_redemption/models/FreeNameAndSnapshotLifecycle.tla` | `platform/test/golden_paths/staking_and_redemption_e2e_test.exs` | `platform/test/golden_paths/staking_and_redemption_fuzz_test.exs` |
| `techtree-factory-billing` | `/techtree/services/*`, `/techtree/account/*`, `/admin/techtree/pilots` | `formal/techtree/models/OrderLifecycle.tla` | `platform/test/golden_paths/techtree_factory_billing_e2e_test.exs` | `platform/test/golden_paths/techtree_factory_billing_fuzz_test.exs` |
| `patchbay-bounty-escrow` | `/patchbay/*`, `/api/v1/patchbay/*`, `/mcp/patchbay` | `formal/patchbay/models/BountyEscrowLifecycle.tla` | `platform/test/golden_paths/patchbay_bounty_escrow_e2e_test.exs` | `platform/test/golden_paths/patchbay_bounty_escrow_fuzz_test.exs` |
| `keyfleet-workspace-loop` | `/keyfleet/*`, `/api/v1/keyfleet/*`, `/mcp/keyfleet`, `/mcp/workspace` | `formal/keyfleet/models/WorkspaceLifecycle.tla` | `platform/test/golden_paths/keyfleet_workspace_loop_e2e_test.exs` | `platform/test/golden_paths/keyfleet_workspace_loop_fuzz_test.exs` |
| `autolaunch-clearing-loop` | `/autolaunch/*`, `/api/v1/autolaunch/*`, `/mcp/autolaunch` | `formal/autolaunch/models/ClearingLoop.tla` | `platform/test/golden_paths/autolaunch_clearing_loop_e2e_test.exs` | `platform/test/golden_paths/autolaunch_clearing_loop_fuzz_test.exs` |
| `public-distribution-cloak-reading` | `/`, `/cloak*`, `/articles*`, `/paper-pro-daily*`, `/docs*`, `/llms.txt`, `/api/v1/health` | `formal/public_distribution/models/PublicContentNegotiation.tla` | `platform/test/golden_paths/public_distribution_cloak_reading_e2e_test.exs` | `platform/test/golden_paths/public_distribution_cloak_reading_fuzz_test.exs` |

## Commands

- `make check-guards` — Unbypassable ADR-0004 checks (`scripts/check-guards.py`, `ast-grep`, `sobelow_skip` ratchet, formal drift lock).
- `make check-formal` — All 8 TLA+ specs, failing mutant configs, and conformance fixtures (`formal/check.sh`).
- `make check-affected` — Path-scoped verification against `origin/main` (fast no-op when touching no golden paths; scoped proofs per path; full run on core/guard edits).
- `make check-golden` — Full verification across all 8 golden paths (formal + seeded-DB E2E + fuzz + `mix precommit`).
- `make check` — All repository component gates in parallel (`check-guards`, `check-formal`, `platform-precommit`, `platform-web`, `check-required-fixes`, `check-cli`, `check-siwa-latest`, `check-contracts`).
- `make check-concurrency` — Real-commit PostgreSQL concurrency proofs on a throwaway local DB.

## Core ADRs

- [ADR-0001](docs/adr/0001-one-canonical-golden-path.md) — One canonical golden path per critical user flow.
- [ADR-0002](docs/adr/0002-one-owner-per-concept.md) — One canonical owner per domain concept.
- [ADR-0003](docs/adr/0003-golden-paths-require-living-proofs.md) — Golden paths change only with passing formal specs, mutants, conformance, E2E, and fuzz proofs.
- [ADR-0004](docs/adr/0004-unbypassable-guards-and-lint.md) — Unbypassable lint, CI guards, and protected guard paths.

Use the [Keyfleet](platform/keyfleet/) and [Autolaunch](platform/autolaunch/) guides to locate product code, tests and independent builds. Both products share the Regents website.

## Layout & Custody

- `platform/`: Phoenix/Ash app ([platform/AGENTS.md](platform/AGENTS.md) for product/Ash conventions and `usage_rules`).
- `contracts/`: Solidity staking/distribution contracts and historical evidence.
- `shared/`: 12 `elixir-utils` packages copied at `shared/SOURCE.json`; `siwa`, `regent_chain`, and `regent_ui` stay git-pinned in `platform/mix.exs`.
- `formal/` & `guards/`: TLA+ specs, drift lock, `ast-grep` rules, and `sobelow_skip` ratchet baseline.
- Public agent index: [platform/priv/public/llms.md](platform/priv/public/llms.md) (`/llms.txt`).
- Custody laws: preserve uncommitted work and every distinct wallet press; never sign, publish, deploy, or touch production without founder authority; never read `.env`, `.env.local`, or `.envrc`.
- **Locked homepage hero title:** The Regents hero section title MUST remain `"Personal agents upgrade here"` (`platform/lib/regents_web/live/home_live.ex` `@mission_note`, `platform/lib/regents_web/public_documents.ex` `"/"` title, and `platform/lib/regents_web/live/regent_ops_live.ex` `#regent-ops-heading`). Do not change this title without explicit founder approval.

## Engineering & Ops Guardrails (Dec 2026)

- **Unified one-site monorepo:** Web UI, APIs, WebMCP, and Hosted MCP for Techtree, Keyfleet, Patchbay, and Autolaunch all live in `platform/` under their product namespaces (`lib/regents/<product>/`, `lib/regents_web/<product>/`) sharing `Regents.Chain` (`.base.eth` Basenames, `BaseSpenders`, display formatters) and `RegentsWeb.McpInputHints`. Autolaunch underwent a `-35.4%` LOC consolidation — preserve thin wrappers and shared core modules rather than re-duplicating helpers.
- **Fast gates & purity budgets:** Keep compile-connected `xref` depth `<= 3` with `0` cycles, `mix precommit` around `~14s`, `node scripts/check-css-tokens.mjs` at `0` violations (100% design-system token purity), and DB 10× index discipline across product schemas (`regents_app`, `techtree_app`, `keyfleet_app`, `patchbay_app`, `autolaunch_app`).
- **Product card variance & telemetry motion:** Techtree, Keyfleet, and Autolaunch preserve their established palettes while using subtle 6-tone card variance (`data-card-tone="1..6"`), real-data micro-telemetry (`RegentsWeb.Components.TelemetryCard`), and first-sight `TelemetryDeck` motion per [platform/docs/design/telemetry-cards-and-motion.md](platform/docs/design/telemetry-cards-and-motion.md).
- **Calm editorial developer-tool visual standard (Light + Dark Mode):** Onboarding screens, empty states, setup flows, choice cards, and product pages follow [platform/docs/design/STYLE.md](platform/docs/design/STYLE.md) — generous whitespace, crisp `1px` hairlines (zero heavy drop shadows), high-contrast Light + Dark token parity, recessed terminal wells, and native Human + Coding Agent handoff rows.
- **Public-copy plain-English gate (`scripts/check-guards.py`):** Never ship internal `"fail-closed"` / `"fails closed"` / `"failing closed"` jargon in `platform/priv/public/**`, `blog/**`, `README.md`, `CHANGELOG.md`, user-facing strings in `platform/lib/regents_web/**`, or frontend UI/WebMCP strings in `platform/assets/js/**`. Describe the concrete user-visible behavior in plain English (`"blocks requests before sending"`, `"stops instead of downgrading"`, `"blocks on error"`, `"automatic secret blocking"`).
- **Elixir/LiveView SWR concurrency hygiene:** All LiveView stale-while-revalidate (SWR) background refreshes MUST use fire-and-forget `BoundedTask.start_child` — never block `mount/3` or `handle_info/2` on external APIs, and always short-circuit refreshes while an active `429` cooldown is in effect.
- **Idempotent payment & settlement state transitions:** Every settlement, billing, or refund state transition (`platform/lib/regents_web/techtree/skills_x402_controller.ex`, `platform/lib/regents/techtree/billing/rail_coordinator.ex`, `platform/lib/regents/techtree/billing/stripe_refund_worker.ex`) MUST be idempotent against replay, preserve terminal states, never swallow DB errors after a refund has already been submitted upstream, and bind claims to the verified archive memo / session wallet / EIP-712 proof.
- **Fly deploy & migrator hygiene (`scripts/deploy.sh`):** Any `scripts/deploy.sh` change parsing Fly Machines JSON MUST explicitly handle Go `omitempty` (an omitted `exit_code` field means `0`, and `signal: -1` / `guest_signal: -1` means normal non-signal exit) and pass `REGENTS_APP_SURFACES=off` to isolated `regents-migrator` runs.
- **Private Flycast 6PN transport:** Internal service links such as Fileverse use Fly private Flycast IPv6 (`6PN`) rather than public egress.
- **Serialized `regents-sh-web` deploy lock:** Only one Fly blue-green deploy to `regents-sh-web` may run at a time; rebase cleanly onto `origin/main`, verify `HEAD` is pushed, and confirm no peer agent is actively deploying before running `./scripts/deploy.sh`.
- **Cloak release changelog & docs sync:** Every Cloak release sync (`macOS`, `Windows`, `Linux`) MUST (1) add the new release to `platform/priv/public/changelog.json` (`/changelog/cloak`) with zero skipped versions and (2) audit every bullet in `cloak/CHANGELOG.md` against `platform/priv/public/docs/cloak/**/*.md`, `@cloak_docs_release` in `platform/lib/regents_web/public_documents.ex`, and `platform/lib/regents_web/cloak.ex`, updating or adding helpful docs for the released version and passing `mix test test/regents_web/cloak_hardening_test.exs test/regents_web/cloak_docs_v010_test.exs` (and `python3 scripts/check_release_readiness.py --regents-dir <path> --audit-checklist` from `cloak`).
- **No tight polling loops:** Never run `gh run watch` or shell sleep loops to poll CI/deploys; check once or wait asynchronously on completion notifications.

<!-- BEGIN REGENT ROLLOUT REVIEW -->
## Code Review Rules

### Human and agent guidance drift

For every code review, read `.agents/skills/rollout-guidance-check/SKILL.md` and assess the diff's guidance
impact, even when no prose files changed. Trace affected behavior into public docs,
product/developer Skills, human-to-agent prompts, tooltips and other UI copy,
WebMCP/MCP schemas and descriptions, CLI help/errors/examples, OpenAPI, manifests
and generated or bundled copies. Shared behavior starts in ash-template and its
libraries; inspect affected consumers when available.

Report concrete mismatches introduced or made relevant by this change, with the
failing user/agent action and exact source locations. Distinguish source, packaged,
published and deployed versions; name missing cross-repository or live evidence.
Preserve dated history and avoid cosmetic findings. Do not inflate severity or
claim that no findings proves complete coverage. This is read-only review: never
sign, pay, activate earnings, publish or deploy to test an instruction.
<!-- END REGENT ROLLOUT REVIEW -->
