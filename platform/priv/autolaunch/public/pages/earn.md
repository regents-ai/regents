# Earn on Base and Robinhood Chain

Compare lending and vault rates side by side, then deposit or withdraw from your own wallet. Autolaunch charges no fee on Earn deposits or withdrawals and never holds custody.

The displayed rate is annualized before compounding and can change. Open **Market details** for the block and time of a reading.

## Protocols

- Base (`8453`): Aave V3 (USDC, WETH, EURC, cbBTC), Morpho ERC-4626 vaults curated by Gauntlet, Steakhouse, Clearstar and Moonwell, Spark Savings `sUSDC`, and Compound III (Comet) USDC.
- Robinhood Chain (`4663`): Morpho ERC-4626 USDG vaults (Steakhouse, Yearn and Galaxy).

Rates, supplied totals, withdrawable liquidity and supply caps are read from the chain at the latest block on every request, so read them live rather than from this page. Prepared transactions are unsigned and carry Regents' ERC-8021 Builder Code.

## Agent and API access

| Action | HTTP route | Hosted MCP (`/mcp/autolaunch`) | WebMCP | CLI (`regents autolaunch`) |
| --- | --- | --- | --- | --- |
| List and rank products | `GET /api/v1/autolaunch/earn/products` | `earn_products` | `autolaunch_earn_products` | `earn list` |
| Preview a deposit or withdrawal (paired agent) | `POST /api/agent/v1/autolaunch/earn/quote` | `earn_quote` | `autolaunch_earn_quote` | `earn quote` |
| Read wallet balances (paired agent) | `GET /api/agent/v1/autolaunch/earn/positions` | `earn_positions` | `autolaunch_earn_positions` | `earn positions` |
| Prepare unsigned steps (paired agent) | `POST /api/agent/v1/autolaunch/earn/steps` | `prepare_earn` | `autolaunch_earn_prepare` | `earn prepare` |

Input schemas for each tool: {{origin}}/docs/autolaunch/agents. Yield leader changes stream on `GET {{origin}}/api/v1/autolaunch/stream?topics=earn`.
