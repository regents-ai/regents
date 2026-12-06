### Earn

Compare live DeFi yield vaults across **Base** (Aave V3 USDC/WETH/EURC/cbBTC, Morpho ERC-4626 Gauntlet/Steakhouse/Clearstar/Moonwell vaults, Spark Savings sUSDC, Compound III Comet USDC) and **Robinhood Chain** (Morpho ERC-4626 Steakhouse/Yearn/Galaxy USDG vaults) at `/autolaunch/earn`. Zero protocol fee; `prepare_earn` returns unsigned ERC-8021 steps for the owner's wallet to sign.

| Hosted MCP (`/mcp/autolaunch`) | WebMCP | HTTP Route | CLI (`regents autolaunch`) | Input JSON Schema |
| --- | --- | --- | --- | --- |
| `earn_products` | `autolaunch_earn_products` | `GET /api/v1/autolaunch/earn/products` | `earn list` | `{}` |
| `earn_quote` | `autolaunch_earn_quote` | `POST /api/agent/v1/autolaunch/earn/quote` | `earn quote` | `{"product": "morpho-gauntlet-usdc", "kind": "deposit"\|"withdraw", "amount"?: "100000000", "everything"?: true, "signer"?: "0x..."}` |
| `earn_positions` | `autolaunch_earn_positions` | `GET /api/agent/v1/autolaunch/earn/positions` | `earn positions` | `{}` |
| `prepare_earn` | `autolaunch_earn_prepare` | `POST /api/agent/v1/autolaunch/earn/steps` | `earn prepare` | `{"product": "morpho-gauntlet-usdc", "kind": "deposit"\|"withdraw", "amount"?: "100000000", "everything"?: true, "signer"?: "0x..."}` |