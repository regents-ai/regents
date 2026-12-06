### Trade

Live Base quotes across Uniswap V3, Aerodrome Slipstream (including the MetaDEX and V3 stock pools) and Aerodrome V2 — supporting native `ETH` wraps/unwraps, zero-approval `ETH → TOKEN` swaps, 2-hop Base routes (including `ETH → USDC → stock`), 15 Base DeFi tokens plus arbitrary verified Base ERC-20 `0x...` addresses, pre-flight `eth_estimateGas` simulation, and EIP-5792 1-click atomic batching — alongside 24/7 stock routes on Robinhood Chain, equal-notional Base ↔ Robinhood spreads, and zero-login Base Wallet X-Ray + ERC-20 approval revocation. Acting on a spread takes two separate single-chain swaps; Autolaunch does not bridge. Rules: `/autolaunch/trade`.

| Hosted MCP (`/mcp/autolaunch`) | WebMCP | HTTP Route | CLI (`regents autolaunch`) | Input JSON Schema |
| --- | --- | --- | --- | --- |
| `autolaunch_trade_assets` | `autolaunch_trade_assets` | `GET /api/v1/autolaunch/trade/assets` | `trade assets` | `{"chain"?: "all"\|"base"\|"robinhood"}` |
| `autolaunch_trade_quote` | `autolaunch_trade_quote` | `GET /api/v1/autolaunch/trade/quote` | `trade quote` | `{"chain": "base"\|"robinhood", "sell": "ETH", "buy": "USDC", "amount": "1", "slippage_bps"?: 50}` |
| `autolaunch_trade_spreads` | `autolaunch_trade_spreads` | `GET /api/v1/autolaunch/trade/spreads` | `trade spreads` | `{"symbols"?: "NVDA,AAPL", "amount"?: "100"}` |
| `autolaunch_strategy_plan` | `autolaunch_strategy_plan` | `GET /api/v1/autolaunch/strategies/plan` | `strategies plan` | `{"goal": "optimize_yield"\|"best_stock_execution"\|"idle_cash_to_tbill_sgov"\|"stock_rotation", "amount": "100", "symbol"?: "NVDA", "chain"?: "base"\|"robinhood", "asset"?: "USDC"}` |
| `autolaunch_trade_prepare` | `autolaunch_trade_prepare` | `POST /api/agent/v1/autolaunch/trade/steps` | `trade prepare` | `{"chain": "base"\|"robinhood", "sell": "ETH", "buy": "USDC", "amount": "1", "slippage_bps"?: 50, "signer"?: "0x..."}` |
| `autolaunch_wallet_xray` | `autolaunch_wallet_xray` | `GET /api/v1/autolaunch/wallet/{address}` | `wallet xray` | `{"address": "vitalik.eth", "fresh"?: false}` |
| `autolaunch_prepare_revoke` | `autolaunch_prepare_revoke` | `POST /api/v1/autolaunch/wallet/revoke/steps` | `wallet revoke` | `{"token": "0x...", "spender": "0x...", "signer": "0x..."}` |