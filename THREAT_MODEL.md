# Regents Platform Threat Model

> **Living security specification for `regents-ai/regents` (`https://regents.sh`).**
> Every pull request modifying authentication, payments/settlements, Ash policies, database migrations, `platform/fly.toml`, or `platform/Dockerfile` must either update this document or explicitly record `Threat-Model: reviewed` in the pull request description or commit trailer (enforced by `.github/workflows/security-review.yml`).

---

## 1. System Overview & Trust Boundaries

`regents` is the unified monorepo serving `https://regents.sh`, folding Techtree, Keyfleet, Patchbay, Autolaunch, Regents Cloak distribution/docs, SIWA Console, Hosted MCP (`/mcp*`), and A2A (`/a2a/v1`) into one Phoenix + Ash + LiveView application (`platform/`), alongside Solidity contracts (`contracts/`) and machine-checked formal specifications (`formal/`).

### Deployment & Edge Transport Boundary (`platform/fly.toml`, `platform/Dockerfile`)
- **Edge & Transport:** Served behind Fly.io's HTTPS proxy (`force_https = true`, `regents-sh-web`). Edge TLS negotiates TLS 1.3 with hybrid post-quantum key exchange (`X25519MLKEM768`, `TLS_AES_256_GCM_SHA384`).
- **Compute & Clustering:** Two HA Fly machines in `iad` (`2 shared CPUs`, `2560 MB RAM`, `MALLOC_ARENA_MAX=2`, Bandit HTTP/1.1 & HTTP/2 concurrency `soft_limit = 2000` / `hard_limit = 2500`, rolling deploy with `SIGTERM` + `60s` drain), connected via distributed Erlang over Fly private `6PN`. Internal service links (e.g., `PATCHBAY_SHOTS_URL = http://patchbay-shots.flycast` and Fileverse) stay on Fly private Flycast `6PN` rather than public egress.
- **Container & Supply-Chain Hardening (`platform/Dockerfile`):**
  - All four base images (`gcc`, `hexpm/elixir` 1.20.5 / OTP 29.1.2, `node` 26.13.1, `debian:trixie-slim`) are pinned by SHA-256 digest.
  - Runtime builds fail immediately if builder and runtime Debian codenames diverge before copying `libcrypto.so.3`, if `mix.lock` disagrees with `mix.exs` (`mix deps.get --only prod --check-locked`), or if `SOURCE_COMMIT` is omitted.
  - Asset dependencies install via `npm ci --omit=dev --ignore-scripts --no-audit --no-fund`.
  - Share-video `ffmpeg` is compiled from Debian signed source with `--disable-everything --disable-network` (only rawvideo pipe input + `libx264` MP4 output).
  - Runtime executes as unprivileged `USER app` (UID/GID `1001`).
- **HTTP Security Headers (`RegentsWeb.Endpoint`):** Every response receives a restrictive baseline CSP, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, and `Referrer-Policy: no-referrer`. Static assets carry `default-src 'none'; frame-ancestors 'none'`, with narrowly scoped exceptions only for same-origin media, math PDFs, and the Swarm Verify WASM worker (`everystate_worker.mjs`).

---

## 2. Edge Guards: `ScannerTarpit`, `MalformedUtf8` & Bounded Parsers

- **Edge Tarpit (`RegentsWeb.Plugs.ScannerTarpit`):**
  - Runs in `RegentsWeb.Endpoint` before rate limits, parsers, sessions, and routing to shed scanners and recon traffic in ETS before touching PostgreSQL or Oban.
  - Keys callers by a 16-byte SHA-256 prefix of normalized `Fly-Client-IP` (`/64` for IPv6, never `X-Forwarded-For`, never logged or persisted).
  - **Malformed UTF-8 Guard:** Immediately rejects invalid UTF-8 in request paths, decoded query strings, or any `x-siwa-*` header (`401 malformed_utf8` on `/api/*`, `404` elsewhere) and adds a heavy strike. `RegentAgents.Broker` and `RegentsWeb.Patchbay.Plugs.WalletAuthor` independently enforce `valid_utf8_term?/1` before forwarding payloads to `siwa-server`.
  - **Recon & SQLi Probe Detection:** Immediately blocks NUL bytes, path traversal (`../`, `..%2f`), secret/CMS probes (`/.env`, `/.git/`, `/wp-login.php`, `/phpmyadmin`, `/etc/passwd`), and SQLi probe patterns (`pg_sleep`, `waitfor delay`, `union select`, etc.).
  - **Dual Thresholds:** `6` heavy strikes in `60s` or `90` `400`/`401`/`404`/`422` responses in `60s` place the IP in a `120s` `429 Too Many Requests` tarpit (exempting `/healthz`, `/status`, and `/api/v1/techtree/stripe/webhook`).
- **Bounded Request Parsing (`RegentsWeb.Plugs.Parsers`):**
  - Caps request bodies per route via `AgentBodyReader` (capturing exact raw bytes for SIWA digest verification).
  - For oversized bodies up to `1 MiB`, drains cleanly before returning HTTP `413` with full security headers (preventing proxy TCP RST races); bodies above `1 MiB` close the connection immediately to prevent DoS amplification.

---

## 3. Identity, Sessions & SIWA v2 / v3 Verification

### Human Sessions (`auth-session` Golden Path)
- Privy-backed authentication verified via `Regents.Account.Accounts.SessionAuthority` and `VerifiedSession`, backed by machine-checked TLA+ invariants (`formal/auth_session/models/AuthSessionLifecycle.tla`: `NoStaleLeaseAfterRevoke`, `NoCrossAccountLineageReuse`, `NoLapsedAdvanceOrWrite`, `NoPostRevocationWrite`).
- Browser cookies never confer agent authority on SIWA or MCP endpoints.

### SIWA v2 / v3 Verifier Forwarding & Local Read Leases
- **Canonical Verifier Pipeline:** All SIWA-protected endpoints (`RegentsWeb.Account.PairedAgent`, `RegentAgents.HTTP`, `RegentsWeb.Patchbay.Plugs.{WalletAuthor,PairedAgent,SiwaTestProof,HelloProof}`, `RegentsWeb.Plugs.{McpAgent,A2AAuth}`) route through `Siwa.AgentAuthPlug` (pinned to `elixir-utils @ a5afa2b96ac2535c6414cc37081f69264b3c9956`).
- **Complete SIWA v3 Header Forwarding:** `Siwa.AgentAuthPlug` uses `Siwa.ContractV3.forwarded_headers()`, which rejects duplicate proof headers and forwards `x-siwa-pq-key-id` alongside all base RFC 9421 headers (`x-siwa-signature`, `x-siwa-signature-input`, `x-siwa-receipt`, `x-key-id`, `x-timestamp`, `x-agent-wallet-address`, `x-agent-chain-id`, `content-digest`) to `POST https://siwa.regents.sh/api/shared/siwa/http-verify`.
- **Authenticated Broker Transport:** `RegentAgents.Broker` and `WalletAuthor` authenticate to `siwa-server` with `Authorization: Bearer $SIWA_SERVER_KEY` and `x-siwa-audience: regents`, disabling retries and HTTP redirects (`retry: false, redirect: false`) because verification consumes single-use replay state.
- **Pairing & Episode Re-verification (`agent-onboarding-pairing` Golden Path):**
  - Protected actions require an active pairing resolved via `Regents.Account.Actors.Agent.with_pairing/1`.
  - `RegentsWeb.Account.PairedAgent.recheck_before_response/2` re-verifies the exact `{pairing_id, privy_user_id}` episode before sending private responses (replacing any revoked response with `403` and stripping headers such as `content-disposition`).
  - Mutating Ash actions lock the pairing row inside the write transaction (`RegentAgents.RequirePairing` / `Agent.lock_pairing/1`).
- **Cryptographically Verified 60-Second Local Read Leases (`Regents.Siwa.LocalReadVerifier`):**
  - Strictly scoped to bodyless `GET`/`HEAD` requests; writes and smart wallets (`erc1271`/`erc6492`) always bypass cache to remote `http-verify`.
  - Re-verifies every leased read cryptographically (classical `secp256k1` via `Siwa.RequestAuth.verify_leased_request/3`, or `ML-DSA-65` + `evm-eip191` monotonic policy check via `Siwa.HybridRequestAuth.verify_request/2`) with bounded local replay protection (`50,000` entries; falls back to remote `http-verify` when full instead of evicting unexpired replays).
  - `Regents.Siwa.LeaseStateSync` (AshOban + PubSub across nodes) syncs `GET /api/shared/siwa/lease-state` into `Regents.Siwa.SiteLeasePolicy`, immediately refusing blocked subjects/humans (`403 agent_blocked`) and evicting leases on any `policy_version` change.
- **Tracked PQ-Only Compatibility Note:** `hybrid_both` agents verify end-to-end across all endpoints (returning classical `verificationMethod` alongside `effectivePolicy: "hybrid_both"` and `pqKeyId`). Supporting future `pq_only` agents (where `siwa-server` returns `"verificationMethod": "mldsa65"`) requires adding `:mldsa65` alongside the formal spec update for `RegentsWeb.Account.PairedAgent`, `Regents.Account.Actors.Agent`, and `Regents.Keyfleet.Graph.ActorRef`.

---

## 4. Payments, Escrow & Pluggable Operational Signer (`Q3a`)

### Multi-Rail USDC Payments (`x402` & `MPP`)
- **Skill Uplift Multi-Rail Controller (`RegentsWeb.Techtree.SkillsX402Controller`):**
  - Supports Base Mainnet `x402` v2 USDC, Tempo Mainnet `MPP` USDC.e (HMAC-bound `WWW-Authenticate: Payment`), and Circle Arc Mainnet USDC.
  - **Zero-Cost Input Validation First:** Always validates `skill_md` + `cases` or `.tar.gz` intake (`<= 5 MiB` raw) and rejects malformed payloads (`422`) before touching payment facilitators or RPCs.
  - **Idempotent Settlement & Replay Protection:** Atomic replay cache (`SkillsX402ReplayCache`), `RailCoordinator`, and `StripeRefundWorker` prevent double-credit, preserve terminal order states, bind claims to verified archive memos / wallet / EIP-712 proofs, and never discard DB errors after an upstream refund succeeds. Order status and package downloads require an order-scoped signed `status_token` (`Phoenix.Token`).
- **Patchbay Wallet-Author Payment Intents (`WalletAuthor`):** Accepts `payment_signature` solely inside the SIWA-signed JSON body (any unsigned `payment-signature` header is stripped before controller dispatch).

### Pluggable Operational EVM Signer (`Regents.Chain.Signer` & `SignerPolicy`)
- Governs all five operational EVM roles: `:autolaunch_finisher`, `:keyfleet_presence_timer`, `:patchbay_escrow`, `:patchbay_fee_forward`, and `:patchbay_offers_publisher`.
- Supports per-role dispatch between `:local` (secp256k1 key) and `:cdp` (`Regents.Chain.Signer.CdpServerWallet`, Coinbase CDP Server Wallet v2 TEE).
- **Mandatory Pre-Dispatch Policy Enforcement:** `Regents.Chain.SignerPolicy` runs unconditionally **before** inspecting backend credentials or invoking either signer backend — validating chain ID, target contract allowlists, calldata selectors, gas bounds, and zero unintended value transfer so neither backend ever receives an unauthorized transaction or typed-data payload.

---

## 5. Authorization, Formal Proofs & Database Immutability

- **Ash Policy Authorization:** Domain resources declare explicit `Ash.Policy.Authorizer` policies (combining `Human`, `Agent`, `ConnectedApp`, and `System` actor checks). Cross-product isolation is enforced at compile time via `Boundary` (`use Boundary` per product root).
- **Unbypassable Guards & Formal Proofs (`ADR-0001`..`ADR-0004`):**
  - `scripts/check-guards.py` blocks `# credo:disable`, `@dialyzer :nowarn_function`, `@tag :skip`, TS/JS lint suppressions, CI bypass flags, `sobelow_skip` regressions (`guards/sobelow-allowlist.json`), `ast-grep` structural violations, and public-copy jargon leaks.
  - `scripts/check-formal-drift.py` + `formal/check.sh` lock all 8 golden paths (`auth-session`, `agent-onboarding-pairing`, `staking-and-redemption`, `techtree-factory-billing`, `patchbay-bounty-escrow`, `keyfleet-workspace-loop`, `autolaunch-clearing-loop`, `public-distribution-cloak-reading`) against TLA+ models, mutant configs, and conformance traces.
- **PostgreSQL `regent_guard` Immutability & Role Isolation:**
  - Production database enforces `regent_guard` immutability across **91 protected tables** via **155 triggers**, preventing unauthorized `DELETE`/`TRUNCATE`/drop operations across `regents_app`, `techtree_app`, `keyfleet_app`, `patchbay_app`, and `autolaunch_app`.
  - **Role Separation:** Runtime `regents-sh-web` connects exclusively as least-privilege `regents-runtime` and holds **zero** `schema_admin` secrets. Schema migrations run ephemerally on the isolated zero-machine `regents-migrator` app (`REGENTS_APP_SURFACES=off`) via `scripts/deploy.sh` using `schema_admin` credentials.
  - **Read-Only Venue Isolation:** Read-only deployments (`Regents.read_only?/0`) run with restricted DB grants (no `regents_app.public_links` access), disable Oban writes and sessions, and refuse MCP mutations via `RegentsWeb.Plugs.ReadOnly`.

---

## 6. Hosted MCP (`/mcp*`) & A2A (`/a2a/v1`) Surfaces

- **Connectors (`RegentsWeb.McpConnectors` & `RegentsWeb.Plugs.McpAgent`):** Serves `/mcp` (unified), `/mcp/keyfleet`, `/mcp/patchbay`, `/mcp/techtree`, `/mcp/autolaunch`, `/mcp/workspace`, and `/patchbay/chatgpt/mcp` (mixed-auth non-commerce connector).
- **Strict Protocol & Origin Checks:** Requires `POST` to the exact connector path, `application/json`, single JSON-RPC call (no batching), empty query string, and either no `Origin` header or `https://regents.sh`. Cookies are never read; every response sets `cache-control: private, no-store`.
- **Unambiguous Authentication (`RegentsWeb.Plugs.AgentCaller`):** Rejects requests presenting both SIWA headers and an `Authorization` header (`401 ambiguous_credentials`). Protected tools require either a SIWA-verified paired agent or a `RegentOAuth` Bearer token scoped to this resource; missing/invalid credentials receive an RFC 9728 `WWW-Authenticate` challenge.
- **Non-Commerce Isolation:** `/patchbay/chatgpt/mcp` restricts public reads and paired-agent writes to an explicit non-commerce allowlist, excluding all x402/MPP commerce, offers, bounties, payments, and wallet tools.
- **Per-IP & Per-Account Rate Budgets:** `120/min` unverified address limit (charged even on early parse/413 exits via `settle_unverified_address/1`), `600/min` connected address limit, and `120/min` per-account MCP budget.
- **A2A Isolation (`RegentsWeb.Plugs.A2AAuth`):** Anonymous public A2A calls receive an IP-derived `anon:` task owner key so tasks cannot be read or mutated across callers; authenticated calls bind to `acct:` or `wallet:` owner keys with terminal task immutability proven in `AgentOnboardingLifecycle.tla`.

---

## 7. Bounded Media Rendering (`ShareMedia` / `Vix`), Keyfleet, Patchbay & Autolaunch Runtime Bounds & `/status` Privacy

- **Patchbay Runtime Bounds, State-Machine Locks & Plane Isolation:**
  - **Idempotent Supervision & Bounded ETS:** `Regents.Patchbay.OperatorWallet.attach/0` handles `{:error, :already_exists}` cleanly across `:rest_for_one` restarts. `CatalogStore`, `AgenticMarketStore`, `Catalog`, and `TelemetryBoard` keep ETS tables owned by `Regents.EtsOwner`, and all background cache warmups (`CatalogStore`, `AgenticMarketStore`, `Reviews402Store`, `CveIndex`, `Forum.CatalogSync`) run under `Regents.Patchbay.Commerce.Tasks` with single-flight deduplication so `SIGTERM` drains cleanly before `Regents.Repo` stops. `RegentsWeb.Patchbay.FixCheckLimit` uses O(1) per-visitor miss maps (capped at 4 URLs per visitor), sweeps all three expired tuple shapes, and enforces a bounded `max_entries` cap (`10,000`, shedding load with `{:wait, 60}`).
  - **Atomic Locks, Owner-Scoped Policies & Serialized Nonces:** `Regents.Patchbay.Assist.Decision` acquires `FOR UPDATE` row locks (`get_and_lock_for_update/0`) before `NotReported` and scopes `:read`/`:report` policies to the owning paired agent/beneficiary or matching `:fix_page` decision id. `Forum.moderate/4` bulk-invalidates derived `SolutionCard` rows on `%Report{}` `:quarantine`/`:redact` inside the same transaction. `CreditEscrowWorker` runs on the concurrency-1 `:patchbay_fees` queue alongside payout and fee-forward workers to avoid Base operator EOA nonce races.
  - **Read-Only Replica Safety & Domain Isolation:** `Regents.Patchbay.Offers.Serving` skips database delivery inserts when `Regents.read_only?/0` is true (emitting deterministic `"ro:..."` delivery IDs), and `Regents.Patchbay.Offers.Receipt` resolves its HMAC key without any static `RegentsWeb.*` reference in `lib/regents/patchbay/`.
- **Keyfleet ETS Bounds, Multi-Node HA & Flight Control Isolation:**
  - **Bounded & Supervised ETS Ownership:** Every Keyfleet ETS cache is owned by a supervised long-lived process and strictly bounded: `Regents.Keyfleet.YukonScoreboard` (`Regents.EtsOwner`, `256` cap, fixing transient task-owned ETS loss), `Regents.Keyfleet.Onboarding.Guard` (`50,000` cap + shed-on-saturation + cross-node `Regents.PubSub` revocation/abuse-lock sync), `Regents.Keyfleet.AccessCache` (`5,000` cap + synchronous local eviction before `PubSub` broadcast + coalesced trim), `Regents.Keyfleet.Chain.RewardsWaiting` (`5,000` cap + 60s expiry sweep), and `Regents.Keyfleet.Influencer` (`10,000` cap). LiveView background refreshes (`PersonalFleetsLive`, `ShellLive`) use `Regents.BoundedTask.start_child/1`.
  - **Atomic Flight Leases & HA Wakeups:** `Regents.Keyfleet.Flight.WorkUnit` `:claim` and `:renew` acquire PostgreSQL `FOR UPDATE` row locks inside Ash write transactions so concurrent agents cannot double-claim leases or lose retry/cost deltas. `Flight.spawn_fanout/2` runs inside a single transaction and broadcasts `Flight.WaitBroker` wakeups over `Regents.PubSub` (`@max_waiters = 500`) strictly after commit. `Flight.LeaseReaper` skips writes on read-only venues (`Regents.read_only?/0`).
  - **Bounded, Expiring Flight SSE Streams (`AgentFlightController.stream/2`):** Enforces a `Registry` max-open stream cap (`256`, `503 feed_full`), disconnects automatically when a SIWA `receipt_expires_at` passes (`authentication_required`) or when an agent is unpaired on `RegentAgents.topic/1` (`pairing_changed`), flushes stale mailbox messages on exit, and returns the real `Plug.Conn` on client disconnect.
- **Techtree Share Media (`RegentsWeb.Techtree.ShareMedia`):**
  - Renders 1200×630 PNG (`Vix`/`libvips`), 1080×1350 H.264 MP4, and 480×600 animated GIF behind a **concurrency-1 single-flight GenServer queue** (`@max_queue_depth = 4`, `@sync_timeout_ms = 45_000`).
  - ETS cache is strictly bounded at `48 MB` LRU with a `24h` TTL.
  - Per-IP uncached render budget (`4` renders per `300s`, `@max_rate_entries = 4,096`) and crawler policy prevent automated bots or uncached traffic spikes from exhausting CPU or RAM.
  - LiveView share dialogs poll via `:async` mode (`{:waiting, ahead}`) and never block sockets on external or CPU-heavy work.
- **Autolaunch Share Cards, Bounded Read Caches & RPC Isolation (`RegentsWeb.Autolaunch.ShareCard`, `Regents.Autolaunch.ReadCache`):**
  - `RegentsWeb.Autolaunch.ShareCard.Cache` stores rendered `Vix`/`libvips` PNG binaries in a `:protected` ETS table with lock-free reads and GenServer-serialized writes strictly bounded at `256` entries / `24 MB` (FIFO eviction via `:gb_trees`; single payloads exceeding the byte budget are never stored). `auction_png/2`, `token_png/3`, and `market_png/3` all coalesce concurrent draws single-flight through `ShareCard.MarketPictures`.
  - Every `Cachex` table supervised by `Regents.Autolaunch.Supervisor` (including `Regents.Autolaunch.ReadCache` `:autolaunch_read_cache`, `DexScreener`, `CcaLists`, `Earn.SharedTerms`, `Stocks.MarketData`, `Options.Adapters.GreekHoldings`, `Stocks.Assets`, and `:autolaunch_market_intelligence`) enforces explicit `Cachex.Limit.Scheduled` caps and expiration sweeps. `ReadCache` coalesces concurrent `WalletXray` and `Trade.Catalog` ERC-20 lookups via `Cachex.fetch/3` with Cachex 4.x `expire:` TTLs and skips caching incomplete scans (`:no_cache`; `WalletController` responds `cache-control: no-store` on `fresh=true` or incomplete reads).
  - Hot Autolaunch RPC and DeFi fan-outs (`Chain.Multicall`, `Chain.LogScanner`, `Earn.Product`, `Options.Adapters.V2`, `Stocks.MarketData`, `WalletXray.ChainReader`, `CoveredCalls.PriceLine`, and `RegentLive`) run through unlinked `Regents.BoundedTask.async_stream/3` so single-batch RPC crashes return clean degraded errors without crashing the calling controller, LiveView, or GenServer.
- **Public Status Privacy (`RegentsWeb.StatusFeed` for `regents.sh/status`):**
  - Fetches sanitized aggregate JSON from the independent mirror `https://sentinel.regents.sh/status.json` using SWR caching (`20s` fresh, `10m` stale fallback, non-blocking refresh throttled to `8s`).
  - Validates every field against strict allowlists (`@allowed_statuses`, `@allowed_service_ids`, `@allowed_product_ids`, `@allowed_tones`, 40-char git SHA regex) so upstream anomalies cannot inject HTML, error traces, internal hostnames, or user PII onto `regents.sh/status`.

---

## 8. Residual Risks & Operational Invariants

| Threat | Mitigation | Residual Risk / Operational Control |
| --- | --- | --- |
| LiveView SWR thundering herd or upstream `429` storms | Fire-and-forget `BoundedTask.start_child` + active `429` cooldown short-circuit | Enforce SWR guidelines during code review; never call upstream APIs synchronously in `mount/3` |
| Concurrent deploys racing migrations or machines | Serialized `regents-sh-web` deploy lock + isolated `regents-migrator` | Never run parallel `./scripts/deploy.sh` executions; always verify `HEAD` is on `origin/main` first |
| Transitive dependency advisories (`ethers`, `semver`) | `mix hex.audit`, `npm audit --omit=dev --audit-level=high`, `security/required-fixes.json` | `ethers 0.8.0` (retired for SIWE/TypedData APIs not called by Regents) and transitive `semver` ReDoS in WalletConnect/Privy are tracked for upstream major/minor upgrades |
| Formal spec vs. code drift on critical flows | `scripts/check-formal-drift.py` + `formal/check.sh` in CI and `make check` | Keep `formal/drift-lock.json` updated whenever modeled files change |

---

## 9. Security Review & Update Policy

1. Any PR modifying authentication plugs/sessions, SIWA verification, x402/MPP/Stripe billing, `Regents.Chain.Signer*`, Ash authorization policies, database migrations, `platform/fly.toml`, or `platform/Dockerfile` must review this threat model and update affected sections (or include `Threat-Model: reviewed` when existing invariants remain unchanged).
2. Always run `make check-guards` (`GUARDS_OK` + `DRIFT_LOCK_OK`) and `make check-affected` before pushing.
3. Never introduce internal systems-security jargon in public-facing copy, docs, or UI strings (enforced automatically by `scripts/check-guards.py`); always describe concrete user-visible behavior in plain English.
