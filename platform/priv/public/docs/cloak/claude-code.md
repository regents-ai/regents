> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

This quickstart gets **Claude Code**, **Codex**, **OpenCode**, **Goose**, **Hermes 1.0**, **Prime Agent**, **Grok Build**, or any OpenAI/Anthropic SDK running safely through **Cloak Incognito** (`http://127.0.0.1:8742`, `acceptLocalOnly = true`, cross-site browser `Origin` headers rejected) with **Private Data Mask**, per-app **Spend Guardrails**, and all built-in local and cloud routing rails (`Local ($0)`, `NEAR TEE`, `Venice`, `Boundless / Tempo`, `zkAPI Anon`, plus Cloak `0.10.6`'s expanded cloud providers).

> **Terminology map:** **Local AI** is Cloak's offline chat mode (`⌘1`), **Local ($0)** is the zero-cost Cloak Incognito rail, and **`Local Mac only`** / **`Local only`** is the master Security Profile (**Settings → General → Allowed connections**) that hard-blocks all cloud chat modes, cloud Cloak Incognito rails, wallets, and network serving.

> **How this connects Cloak's five pillars:** Wiring your coding CLI once to `127.0.0.1:8742` ties **Local AI** (`$0` local models), **Private Cloud AI** (multi-provider switching & failover), **Cloak Incognito** (unified tool wiring + Context MCP + Hermes + Yukon), **Security Settings** (instant profile locks + Tor/microVM isolation), and **Private Payments** (`SpendLedger` + `ShieldedGrantLedger`) into one controllable local control point.
>
> **Honest External-Agent Trust Boundary:** Cloak controls inference requests sent through **`http://127.0.0.1:8742`** and workspace calls through **`/v1/context/mcp`**. Your external coding agent's own host shell commands, filesystem access, and direct non-proxy network calls remain **outside Cloak's inference proxy** unless separately confined by the OS or agent.

## Your First 5 Minutes

Verify Cloak Incognito end-to-end before routing real repositories — no wallet, Linux VM, or cloud account required:

1. **01 Connect (`BASE_URL=http://127.0.0.1:8742`):** Copy the 3-line environment snippet (or click **Connect** in **Apps** / **Settings → Connected Apps**) for Claude Code, Codex, OpenCode, Hermes, Grok Build, or Goose.
2. **02 Intercept (`400 secret_blocked · 0 bytes sent`):** Trigger a synthetic Stripe, AWS, or PEM private key leak and watch Cloak hard-block it pre-send with the interactive **Private Data Mask** alert.
3. **03 Inspect (`Original vs. Sent · audit receipt`):** Open **Live Traffic** (`CloudRequestInspectorSheet`) to compare the exact masked outbound prompt (with local PII redaction) against the locally restored reply and exported redacted audit receipt.

Read [Trust Boundaries & Verification]({{origin}}/docs/trust-boundaries) for the full threat-model matrix and evidence taxonomy.

## 1. Prerequisites & Lifecycle

- **App running & unlocked:** Regents Cloak (`{{cloak_docs_release}}`) must be running with your device keystore unlocked for `http://127.0.0.1:8742` to listen (port configurable under **Settings → Developer**).
- **When you do NOT need to press Start Tor:** `Local ($0)`, direct `NEAR TEE`, direct `Venice` HTTPS (Tor off), and direct non-Tor cloud routes work immediately without launching Tor or the Sealed Linux MicroVM.
- **When you DO need to press Start Tor:** Tor-routed `Venice`, `Boundless (Tempo USDC.e)`, and `zkAPI Anon` require clicking **Start Tor** (menu bar / Settings, or `cloak start`) to boot bundled `tor 0.4.9.16`, the NIC-less Sealed Linux MicroVM (`2048 MiB` boot RAM reclaiming to a `512 MiB` idle balloon floor on macOS), and the local `Qwen 3.5 9B` prompt rewriter.
- **Security Profile changes take effect immediately:** Switching **Allowed connections** (`Local only` / `Local Mac only`, `Anon only`, or `All modes`) enforces on the very next Cloak Incognito request inside `Supervisor` with zero restart required.

## 2. Generate, Copy, Rotate, or Revoke an App Key

Open the **Apps** workspace (`⌘⌥4` on macOS, `Ctrl+Alt+4` on Windows/Linux).

### Option A: 1-Click Connect (14+ Auto-Detected Tools)

Cloak `LocalToolDetector` scans installed configurations for **Claude Code, Antigravity, OpenCode, Goose, Grok Build, Codex, Pi, Prime Agent, fx, Hermes, Aider, Cline, Continue, and Zed**:

1. Click **Connect** beside **Claude Code** (or **Hermes**, **OpenCode**, **Goose**, etc.) inside its unified app card.
2. Cloak automatically revokes duplicate same-name keys, issues a scoped `cloak-<64 hex>` key (only its SHA-256 hash is stored on disk), saves a reversible config backup (such as `~/.claude/settings.json`), and merges the localhost URL + disable-telemetry settings without clobbering unrelated config keys.
3. Click **Test** to run a non-polluting loopback probe (`200 OK`, latency in milliseconds, available models, and Privacy Shield readiness) with zero cloud spend.
4. Click **Disconnect** anytime to restore your backed-up configuration and revoke the Cloak key.

### Option B: Manual Key Creation & Tool Presets

1. Click **Connect an app…**, enter a name (or pick a preset chip), and click **Create Key**.
2. Copy your one-time `cloak-<64 hex>` key immediately.
3. Pick a setup preset (`Claude Code`, `OpenCode`, `Goose`, `Hermes`, or `OpenAI / Other`):
   - **Claude Code:** `ANTHROPIC_BASE_URL=http://127.0.0.1:8742 ANTHROPIC_API_KEY=<key> CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 claude`
   - **OpenCode:** `opencode.json` `@ai-sdk/openai-compatible` provider pointing at `http://127.0.0.1:8742/v1`
   - **Goose:** `GOOSE_PROVIDER=openai OPENAI_HOST=http://127.0.0.1:8742 OPENAI_BASE_PATH=v1/chat/completions OPENAI_API_KEY=<key> goose session`
   - **OpenAI / Other SDKs:** `OPENAI_BASE_URL=http://127.0.0.1:8742/v1 OPENAI_API_KEY=<key>`
4. Click **Pause** on any single app to freeze its traffic without deleting keys, or click **Remove** to revoke immediately.

## 3. Auth Environment Variables (`ANTHROPIC_API_KEY` vs `ANTHROPIC_AUTH_TOKEN`)

Cloak Incognito accepts your `cloak-<64 hex>` key in either Anthropic (`x-api-key`) or Bearer (`Authorization: Bearer`) headers:

```bash
# Standard launch (works cleanly when no claude.ai OAuth session takes precedence)
ANTHROPIC_BASE_URL=http://127.0.0.1:8742 \
ANTHROPIC_API_KEY=cloak-<64-hex> \
CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
claude

# Recommended if you already have a saved claude.ai OAuth login in Claude Code:
# setting ANTHROPIC_AUTH_TOKEN guarantees Claude Code sends Bearer auth to Cloak Incognito
# instead of colliding with an existing claude.ai OAuth session.
ANTHROPIC_BASE_URL=http://127.0.0.1:8742 \
ANTHROPIC_AUTH_TOKEN=cloak-<64-hex> \
CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
claude
```

- **Why `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` is set:** Prevents Claude Code background update pings, telemetry, and error uploads from bypassing `http://127.0.0.1:8742`.

## 4. Hermes 1.0 (Phases 1–2), Remote MCP Bridge & Yukon Runner

Release **0.10.6** ships native first-class support inside **Apps** for **Hermes 1.0**, remote MCP leases, and **Yukon** benchmark runs:

- **Hermes 1.0 Integration (Phases 1 & 2):** Syncs portable local memory (`USER.md` / `MEMORY.md`), compacts older context at `$0` locally before cloud escalations, runs **Cloud Migration Audit** checks, creates scrubbed sharing bundles, displays upstream **`Prompt cache preserved`** status where supported, and supports **`$0` Local Aux** helper turns.
- **Remote MCP Bridge (`cloak-rmcp-…`):** Issue time-bounded, capability-scoped leases from **Apps → Hermes / Remote MCP** so authorized remote collaborators invoke opt-in Context (`cloak_get_profile`, `cloak_search_library`, `cloak_get_memory`, `cloak_get_projects`, `cloak_write_draft`) or `cloak_tm_*` Taskmarket tools without exposing raw filesystem paths. Strictly blocked under `Local only` or Offline Session locks.
- **Compete on Yukon:** Toggle the **Compete on Yukon** card in **Apps** to install `regents-yukon/SKILL.md` atomically, enforce Cloak Incognito routing, daily spend caps, Private Data Mask, battery/thermal throttling, and overnight competition windows, and copy the guarded launch command.

## 5. Per-App Routing, Private Data Mask & Model Aliases

- **Independent Rail & Model Override:** Click **Rules…** next to any app to pin **`Local ($0)`** or any cloud provider, override the model, bind a [Project Profile](/docs/cloak/local/projects) for extra Private Words, or set per-request / daily / monthly USD limits. Smart Failover never switches an app off `Local ($0)` onto a cloud rail unless you add cloud fallbacks manually.
- **Private Data Mask & `NewmeanPII`:** Scans outbound JSON pre-send (`Block` → `HTTP 400 secret_blocked` with `0 bytes sent`, `Scrub & Send`, or `Reroute Local ($0)`), applies temporary Rewrite + Rehydration placeholders, and optionally runs on-device Neural PII (`NewmeanPII`, returning `503 neural_pii_unavailable` on error unless you opt into **Degraded (regex-only)** which emits response header `X-Cloak-Privacy-Mode: degraded-regex-only`). See [Private Data Mask & Spend Guardrails](/docs/cloak/firewall) for full rules.
- **Claude Alias Resolution:** On `/v1/messages`, exact Claude IDs work natively on `Boundless (Tempo)` and `zkAPI Anon` (and gateway providers carrying Claude); on `Local ($0)`, `NEAR TEE`, and `Venice`, aliases like `claude-sonnet-4-6` map automatically to that rail's active open-weight model so Claude Code keeps running smoothly.

## 6. Cloak Incognito Limits & Streaming Behavior

| Parameter | Limit / Behavior |
| --- | --- |
| **Bind address & CORS** | `127.0.0.1:8742` (`acceptLocalOnly = true`); cross-origin `Origin` headers rejected |
| **Supported endpoints** | `GET /v1/models`, `POST /v1/messages` (`?beta=true`), `POST /v1/messages/count_tokens` (on-device estimate), `POST /v1/chat/completions`, `POST /v1/context/mcp`. (`POST /v1/responses` → `HTTP 404`) |
| **Max request body** | **`8 MiB`** (`HTTP 413 request_too_large`) |
| **Max messages / transcript** | **`4,096`** messages · **`8 MiB`** rewritten transcript · `256`-byte `model` ID limit |
| **Streaming (`stream: true`)** | **Buffered SSE:** waits for full completion to restore placeholders and settle `SpendLedger` atomically before emitting Anthropic `message_stop` / OpenAI `[DONE]` |
| **In-memory activity log** | Latest `20`–`50` inspected requests (`Original` vs `Sent` + **What Cloak sent** receipts); never written to disk |

## 7. Bundled `cloak` CLI & Verification (`curl` + Secret Block Test)

Symlink the bundled macOS CLI onto your `PATH` (on Windows/Linux, install/run `cloak` from your release binary or package):

```bash
# macOS symlink
sudo ln -sf /Applications/Cloak.app/Contents/MacOS/cloak /usr/local/bin/cloak

# Verify daemon & cryptographic posture
cloak status
cloak crypto-status --json
```

Run `curl` smoke tests against Cloak Incognito (`cloak-...` = key copied from **Apps**):

```bash
# 1. List available models (zero spend)
curl -fsS http://127.0.0.1:8742/v1/models \
  -H "Authorization: Bearer cloak-..."

# 2. Smoke-test Anthropic Messages (/v1/messages)
curl -fsS http://127.0.0.1:8742/v1/messages \
  -H "x-api-key: cloak-..." \
  -H "anthropic-version: 2023-06-01" \
  -H "content-type: application/json" \
  -d '{
    "model": "claude-sonnet-4-6",
    "max_tokens": 64,
    "messages": [{"role": "user", "content": "Reply with exactly: CLOAK_OK"}]
  }'

# 3. Smoke-test OpenAI Chat Completions (/v1/chat/completions)
curl -fsS http://127.0.0.1:8742/v1/chat/completions \
  -H "Authorization: Bearer cloak-..." \
  -H "Content-Type: application/json" \
  -d '{
    "model": "auto",
    "messages": [{"role": "user", "content": "Review PR #418."}]
  }'
```

Confirm Private Data Mask blocks a fake credential pre-send (`HTTP 400 secret_blocked`, `0 bytes sent`):

```bash
curl -i http://127.0.0.1:8742/v1/messages \
  -H "x-api-key: cloak-..." \
  -H "anthropic-version: 2023-06-01" \
  -H "content-type: application/json" \
  -d '{
    "model": "claude-sonnet-4-6",
    "max_tokens": 32,
    "messages": [{"role": "user", "content": "-----BEGIN PRIVATE KEY-----\nMIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQCtest\n-----END PRIVATE KEY-----"}]
  }'
```

> **Windows & Linux Note:** On **Windows 10/11**, install `cloak.exe` from the installer folder or add it to `%PATH%` and configure `%USERPROFILE%\.claude\settings.json` with `1-Click Connect`. On **Linux**, `.deb`/`.rpm` installs `/usr/bin/cloak`, and Cloak Incognito wraps compatible spawned MCP/tool hooks with `bubblewrap` + Landlock LSM.

## Use Cases

### Use Case 1: Guarded Claude Code Refactoring Inside Sensitive Repos
Wire Claude Code in 1 click, set a `$10/day` Spend Guardrail, bind your repo's [Project Profile](/docs/cloak/local/projects), and block `.env` secrets pre-send across all inference requests routed through `http://127.0.0.1:8742` (remembering that Claude Code's own host shell commands and non-proxy network tools remain outside Cloak's inference proxy).

### Use Case 2: Running Hermes 1.0 With `$0` Local Context Compaction
Let Cloak compress long Hermes coding sessions locally on `$0` models and enforce a clean Cloud Migration Audit before any escalation touches a paid cloud API.

### Use Case 3: Automated Overnight Yukon Sweeps Under Hardware & Budget Limits
Enable **Compete on Yukon** in **Apps** so idle-hour model runs execute only when plugged into AC power, within thermal ceilings, and under your `SpendLedger` cap.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — manage app rules, pinning, Smart Failover, and `ShieldedGrantLedger`.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — test custom patterns in the Firewall Test Sheet.
- [Projects](/docs/cloak/local/projects) — maintain per-repository Private Words automatically attached to tool traffic.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Required endpoints & limits:** `http://127.0.0.1:8742` (`POST /v1/messages`, `POST /v1/messages/count_tokens`, `GET /v1/models`, `POST /v1/chat/completions`, `POST /v1/context/mcp`, `cloak mcp-bridge` stdio). `8 MiB` body cap, `4,096` message cap, `256`-byte model cap.
- **Hermes 1.0 + Remote MCP + Yukon:** Native in `0.10.6`. `cloak-rmcp-…` leases enforce explicit allowed tool sets and TTL; `yukonRunnerConfig` persists budget/battery/schedule gates.
- **Response headers & errors:** `400 secret_blocked` (`0 bytes sent`), `403 security_profile_blocked`, `413 request_too_large`, `503 neural_pii_unavailable`, `503 spend_ledger_corrupted`, optional `X-Cloak-Privacy-Mode: degraded-regex-only`.
- **4-state status:** Active across macOS, Windows, and Linux in `0.10.6`.

</details>
