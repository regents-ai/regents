### Trade

Live Base quotes across Uniswap V3, Aerodrome Slipstream (including the MetaDEX and V3 stock pools) and Aerodrome V2, 24/7 stock routes on Robinhood Chain, and equal-notional Base ↔ Robinhood spreads. Acting on a spread takes two separate single-chain swaps; Autolaunch does not bridge. Rules: `/autolaunch/trade`. `autolaunch_trade_prepare` returns unsigned ERC-8021 steps for the owner's wallet to sign.

| Hosted MCP (`/mcp/autolaunch`) | WebMCP | HTTP Route | CLI (`regents autolaunch`) | Input JSON Schema |
| --- | --- | --- | --- | --- |
| `autolaunch_trade_assets` | `autolaunch_trade_assets` | `GET /api/v1/autolaunch/trade/assets` | `trade assets` | `{"chain"?: "all"\|"base"\|"robinhood"}` |
| `autolaunch_trade_quote` | `autolaunch_trade_quote` | `GET /api/v1/autolaunch/trade/quote` | `trade quote` | `{"chain": "base"\|"robinhood", "sell": "USDC", "buy": "NVDAc", "amount": "100", "slippage_bps"?: 50}` |
| `autolaunch_trade_spreads` | `autolaunch_trade_spreads` | `GET /api/v1/autolaunch/trade/spreads` | `trade spreads` | `{"symbols"?: "NVDA,AAPL", "amount"?: "100"}` |
| `autolaunch_strategy_plan` | `autolaunch_strategy_plan` | `GET /api/v1/autolaunch/strategies/plan` | `strategies plan` | `{"goal": "optimize_yield"\|"best_stock_execution"\|"treasury_park"\|"stock_rotate", "amount": "100", "symbol"?: "NVDA", "chain"?: "base"\|"robinhood", "asset"?: "USDC"}` |
| `autolaunch_trade_prepare` | `autolaunch_trade_prepare` | `POST /api/agent/v1/autolaunch/trade/steps` | `trade prepare` | `{"chain": "base"\|"robinhood", "sell": "USDC", "buy": "NVDAc", "amount": "100", "slippage_bps"?: 50, "signer"?: "0x..."}` |