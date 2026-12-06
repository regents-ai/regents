Autolaunch's own Hosted MCP server is `POST {{origin}}/mcp/autolaunch` (Streamable HTTP, `auth_mode: mixed`, server card `{{origin}}/mcp/autolaunch/server-card`). Public reads (Base DEX quotes, Earn APYs, stock spreads, strategy plans, wallet X-Ray, and auction/token markets) plus stateless unsigned ERC-8021 calldata preparation (with an explicit `signer: "0x..."` address) work with zero authentication. Pair via OAuth or SIWA when using account drafts, default paired wallets, or auction launch actions. The unified Regents server at `POST {{origin}}/mcp` (server card `{{origin}}/mcp/server-card`) carries the same tools alongside the other Regents products.

#### Quick setup (Claude Code, Codex, `.mcp.json`, and `regents-cli`)

```bash
# Claude Code
claude mcp add --transport http autolaunch {{origin}}/mcp/autolaunch

# Codex CLI
codex mcp add autolaunch --url {{origin}}/mcp/autolaunch

# Pair your CLI signer once, with a one-time code from {{origin}}/account/agents
regents auth login --site regents
regents protocol agents pair --json < ~/pair.json

# Or run a local stdio server that signs each call to the unified {{origin}}/mcp with your paired SIWA key
regents mcp --site regents
```

Project `.mcp.json`:

```json
{
  "mcpServers": {
    "autolaunch": {
      "type": "http",
      "url": "{{origin}}/mcp/autolaunch"
    }
  }
}
```

Install the recurring cross-chain spread-watch skill directly in Claude Code:

```bash
mkdir -p ~/.claude/skills/cross-chain-stock-spread-watch
curl -fsSL {{origin}}/autolaunch/automations/cross-chain-stock-spread-watch.md -o ~/.claude/skills/cross-chain-stock-spread-watch/SKILL.md
```