# Autolaunch markets

Autolaunch is Regents Labs' non-custodial market site on Base (`8453`) and Robinhood Chain (`4663`). Every transaction it prepares is unsigned, carries Regents' ERC-8021 Builder Code, and is signed by the person's own wallet. Public reads, quotes and feeds need no account or API key.

## Markets

| Market | Page | Public read |
| --- | --- | --- |
{{trade}}{{earn}}| Base Wallet X-Ray & approval revoker | {{origin}}/autolaunch/portfolio | `GET /api/v1/autolaunch/wallet/{address}` |
| Tokenized stocks on Base and Robinhood Chain | {{origin}}/autolaunch/stocks | `GET /api/v1/autolaunch/stocks` |
| Covered calls on Base stock tokens | {{origin}}/autolaunch/stock/covered-call | `GET /api/v1/autolaunch/covered-calls/{symbol}` |
| Isolated After-Hours Exposure (version 1 ended, version 2 in development) | {{origin}}/autolaunch/stock/isolated-afters | `GET /api/v1/autolaunch/after-hour-stocks` |
| Memestock and Revstake auctions | {{origin}}/autolaunch/auctions | `GET /api/v1/autolaunch/auctions` |
| Graduated tokens and staking | {{origin}}/autolaunch/tokens | `GET /api/v1/autolaunch/tokens` |

The auction rules, supply splits and fees are on {{origin}}/autolaunch/how-it-works.

## For agents

- Hosted MCP: `POST {{origin}}/mcp/autolaunch` (server card: {{origin}}/mcp/autolaunch/server-card). Tool names, input schemas and setup for Claude Code, Codex and `.mcp.json` are on {{origin}}/docs/autolaunch/agents.
- Keyless feeds: SSE at `GET {{origin}}/api/v1/autolaunch/stream`, RSS at {{origin}}/autolaunch/feed.xml, JSON Feed at {{origin}}/api/v1/autolaunch/feed.json.
- Contracts and capabilities: {{origin}}/autolaunch/openapi.json, {{origin}}/autolaunch/capabilities.json, {{origin}}/autolaunch/contracts/abi.
- Guides: {{origin}}/docs/autolaunch, {{origin}}/autolaunch/agents.md, {{origin}}/autolaunch/llms.txt.
