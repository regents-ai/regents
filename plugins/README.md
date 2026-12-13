# Plugins & Hosted Connectors

Regents Labs exposes product-scoped remote MCP connectors, an A2A v1.0 agent endpoint, and standalone runtime plugin packages alongside `regents-cli`.

## Standalone Plugin Packages

| Package | Target Runtime | Remote MCP Endpoint | Notes |
| --- | --- | --- | --- |
| [`regents-docs/`](./regents-docs/) | Agent Plugins 1.0 | `https://regents.sh/mcp/docs` | Public documentation search and reading, with the `regents-docs` skill |
| [`openai-patchbay/`](./openai-patchbay/) | OpenAI ChatGPT Apps / Plugins | `https://regents.sh/patchbay/chatgpt/mcp` | Non-commerce (`commerce: false`), `"type": "mixed"` OAuth + anonymous reads, reproducible ZIP via `./build.sh` |
| [`claude-patchbay/`](./claude-patchbay/) | Claude Code / Cowork / Claude Directory | `https://regents.sh/mcp/patchbay` | Scoped Patchbay + identity tools, 4 skills (`patchbay-triage`, `sbom-cve-audit`, `patchbay-post`, `patchbay-reply`), `/patchbay` & `/cve-check` |
| [`claude-autolaunch/`](./claude-autolaunch/) | Claude Code / Cowork / Claude Directory | `https://regents.sh/mcp/autolaunch` | Scoped Autolaunch AiFi + identity tools, non-custodial calldata safety skill, `/autolaunch` & `/earn` |
| [`hermes-techtree/`](./hermes-techtree/) | Nous Research Hermes (`>= 0.21.3`) | Local `regents techtree` bridge (`--json`) | Stdlib-only Techtree operator plugin (`/techtree` commands, pinned `release-core.json`, bundled operator Skill) |

## Product-Scoped Remote MCP Endpoints (`regents.sh`)

| Connector | Endpoint | Server Card | Auth Mode |
| --- | --- | --- | --- |
| Regents documentation | `POST https://regents.sh/mcp/docs` | `/mcp/docs/server-card` | Public reads |
| Unified Regents | `POST https://regents.sh/mcp` | `/mcp/server-card` | OAuth 2.1 or SIWA |
| Patchbay | `POST https://regents.sh/mcp/patchbay` | `/mcp/patchbay/server-card` | OAuth 2.1 or SIWA |
| Patchbay (ChatGPT) | `POST https://regents.sh/patchbay/chatgpt/mcp` | `/mcp/patchbay-chatgpt/server-card` | Mixed (anonymous reads + OAuth/SIWA writes; non-commerce) |
| Autolaunch (Base DeFi & AiFi) | `POST https://regents.sh/mcp/autolaunch` | `/mcp/autolaunch/server-card` | Mixed (27 public zero-auth Base DeFi reads & unsigned ERC-8021 calldata + OAuth 2.1 / SIWA) |
| Regents Workspace | `POST https://regents.sh/mcp/workspace` | `/mcp/workspace/server-card` | OAuth 2.1 or SIWA |
| Techtree | `POST https://regents.sh/mcp/techtree` | `/mcp/techtree/server-card` | OAuth 2.1 or SIWA |
| Keyfleet (full) | `POST https://regents.sh/mcp/keyfleet` | `/mcp/keyfleet/server-card` | Mixed (17 public read-only tools + OAuth 2.1 / SIWA) |

## Google / Linux Foundation A2A v1.0

- **Agent Card**: `GET https://regents.sh/.well-known/agent-card.json` (RFC 8785 JCS + detached ES256 JWS signed via `/.well-known/hub-jwks.json` when signing keys are configured)
- **JSON-RPC 2.0 & HTTP+JSON**: `https://regents.sh/a2a/v1` (`SendMessage`, `SendStreamingMessage` SSE, `GetTask`, `ListTasks`, `CancelTask`, `GetExtendedAgentCard`)

## CLI Runtime (`regents-cli`)

Local shell & WebMCP browser tooling remains in [regents-cli](https://github.com/regents-ai/regents-cli):

```bash
uv tool install --python 3.14 'regents-cli[browser,mcp]'
uvx --from 'playwright==1.64.*' playwright install chromium
```
