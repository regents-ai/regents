| WebMCP Tool | Hosted MCP (`/mcp/autolaunch`) | Access | Purpose |
| --- | --- | --- | --- |
| `autolaunch_auctions` | `autolaunch_auctions` | Public / Paired | List and filter active, ended, and graduated auctions. |
| `autolaunch_auction` | `autolaunch_auction` | Public / Paired | Read one auction's terms, clearing price, and treasury report. |
| `autolaunch_auction_counts` / `autolaunch_bid_quote` | `autolaunch_auction_counts` / `autolaunch_bid_quote` | Public / Paired | Count live and graduated auctions, or estimate a Base bid without placing it. |
| `autolaunch_tokens` | `autolaunch_tokens` | Public / Paired | List graduated tokens on Base and Robinhood Chain. |
| `autolaunch_token` | `autolaunch_token` | Public / Paired | Read one graduated token's stored price and revenue history. |
| `autolaunch_stocks` / `autolaunch_stock` | `autolaunch_stocks` / `autolaunch_stock` | Public / Paired | Search paginated Base/Robinhood stocks (`limit`, `cursor`) or inspect one symbol. |
| `autolaunch_trade_assets` | `autolaunch_trade_assets` | Public / Paired | List tradeable Base DEX assets and Robinhood 24/7 tokenized stocks. |
| `autolaunch_trade_quote` | `autolaunch_trade_quote` | Public / Paired | Compare live multi-venue Base DEX quotes or Robinhood stock swap quotes. |
| `autolaunch_trade_spreads` | `autolaunch_trade_spreads` | Public / Paired | Compare same-size stock buy quotes on Base and Robinhood Chain. |
| `autolaunch_strategy_plan` | `autolaunch_strategy_plan` | Public / Paired | Preview yield, treasury, or stock execution steps for a stated amount. |
| `autolaunch_trade_prepare` | `autolaunch_trade_prepare` | Public (`signer`) / Paired | Prepare unsigned ERC-8021 swap steps (native ETH, 1-hop, 2-hop, custom ERC-20) on Base or Robinhood Chain. |
| `autolaunch_wallet_xray` | `autolaunch_wallet_xray` | Public / Paired | Scan any Base `0x`, `.eth`, or `.base.eth` wallet for spot balances, Earn positions, Aave Health Factor, and ERC-20 approvals. |
| `autolaunch_prepare_revoke` | `autolaunch_prepare_revoke` | Public (`signer`) / Paired | Prepare one unsigned Base ERC-20 `approve(spender, 0)` revoke step with ERC-8021 Builder Code. |
| `autolaunch_covered_call_listings` / `autolaunch_covered_call_quote` | `covered_call_book` / `covered_call_quote` | Public / Paired | Read Base Covered Call order books and quote weekly Friday expiries. |
| `autolaunch_my_covered_calls` / `autolaunch_covered_call_prepare` | `covered_call_positions` / `prepare_covered_call` | Paired agent | Read owner Covered Call positions and prepare unsigned wallet steps. |
| `autolaunch_earn_products` / `autolaunch_earn_quote` | `earn_products` / `earn_quote` | Public / Paired | Rank 23 Base & Robinhood Earn vaults (base + reward APR) and preview deposit/withdrawal terms (supports `from_native_eth`). |
| `autolaunch_earn_positions` / `autolaunch_earn_prepare` | `earn_positions` / `prepare_earn` | Paired (`positions`) / Public (`prepare` + `signer`) | Read owner Earn balances and prepare unsigned ERC-8021 deposit/withdraw steps (native ETH wrap supported for Base WETH vaults). |
| `autolaunch_earn_rebalance` / `autolaunch_aave_repay` | `prepare_earn_rebalance` / `prepare_aave_repay` | Public (`signer`) / Paired | Prepare 1-click `[withdraw, approve, supply]` vault rebalance or `[approve, IPool.repay]` Base Aave V3 debt repayment steps. |
| `autolaunch_after_hour_stocks_list` / `autolaunch_after_hour_stocks_series` | `autolaunch_after_hour_stocks_list` / `autolaunch_after_hour_stocks_series` | Public / Paired | Read Base Isolated After-Hours series (version 1; no new series while version 2 is built). |
| `autolaunch_my_after_hour_stocks` / `autolaunch_after_hour_stocks_prepare` | `autolaunch_my_after_hour_stocks` / `autolaunch_after_hour_stocks_prepare` | Paired agent | Read owner After-Hours holdings and prepare unsigned redeem, swap or mint steps. |
| `autolaunch_opportunities` / `autolaunch_automations` | `autolaunch_opportunities` / `autolaunch_automations` | Public / Paired | Discover live market opportunities, UTC schedules, and SKILL.md playbooks. |