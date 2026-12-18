# Trade on Base and Robinhood Chain

Open [Trade]({{origin}}/autolaunch/trade) to browse stock strategies, markets and launches. Use [Swap]({{origin}}/autolaunch/trade?tab=swap) or [Spreads & Planner]({{origin}}/autolaunch/trade?tab=spreads) to compare live swap quotes on Base (`8453`) and Robinhood Chain (`4663`), and compare the price of the same stock on both chains.

## Venues

- Base: one Multicall3 read quotes Uniswap V3 (0.01%, 0.05%, 0.30% and 1.00% pools), Aerodrome Slipstream concentrated liquidity (tick spacings 1, 10, 50, 100 and 200), the Slipstream MetaDEX and Slipstream V3 stock pools, and Aerodrome V2 volatile and stable pools — covering native `ETH` wraps/unwraps, zero-approval `ETH → TOKEN` swaps, 2-hop Base paths (such as `ETH → USDC → stock` and `cbBTC → WETH → AERO`), 15 Base DeFi tokens, and any valid Base ERC-20 `0x...` address. Every venue that answers is ranked by exact output and pre-flight simulated via `eth_estimateGas`.
- Robinhood Chain: direct `USDG ↔ stock` swaps and two-hop `stock → USDG → stock` rotations, around the clock, across Robinhood's tokenized US stocks and ETFs. `GET /api/v1/autolaunch/trade/assets?chain=robinhood` lists them.
- Spreads: the scanner quotes a buy of the same dollar amount of a dual-listed stock on each chain. Positive basis points mean Base is more expensive. Acting on a spread takes two separate swaps, one on each chain, each paid from inventory already on that chain. Autolaunch does not bridge assets between the chains.
- Execution: a prepared swap is unsigned ERC-20 approval and swap calldata with Regents' ERC-8021 Builder Code appended, supporting EIP-5792 1-click atomic batching on smart wallets and direct browser-wallet signing without Privy login. The wallet owner signs every step. Requote each leg before preparing it.

## Agent and API access

| Action | HTTP route | Hosted MCP and WebMCP tool | CLI (`regents call --scope autolaunch`) |
| --- | --- | --- | --- |
| List tradeable assets | `GET /api/v1/autolaunch/trade/assets` | `autolaunch_trade_assets` | `regents call autolaunch_trade_assets --scope autolaunch -a chain=robinhood` |
| Quote a swap | `GET /api/v1/autolaunch/trade/quote` | `autolaunch_trade_quote` | `regents call autolaunch_trade_quote --scope autolaunch -a chain=base -a sell=USDC -a buy=NVDAc -a amount=100` |
| Scan Base ↔ Robinhood spreads | `GET /api/v1/autolaunch/trade/spreads` | `autolaunch_trade_spreads` | `regents call autolaunch_trade_spreads --scope autolaunch -a symbols=NVDA,AAPL -a amount=100` |
| Plan a strategy | `GET /api/v1/autolaunch/strategies/plan` | `autolaunch_strategy_plan` | `regents call autolaunch_strategy_plan --scope autolaunch -a goal=best_stock_execution -a symbol=NVDA -a amount=100` |
| Prepare unsigned swap steps (`0x`/`.base.eth`/`.eth` `signer` or paired agent) | `POST /api/v1/autolaunch/trade/steps` | `autolaunch_trade_prepare` | `regents call autolaunch_trade_prepare --scope autolaunch -a chain=base -a sell=USDC -a buy=WETH -a amount=100` |
| Scan a Base wallet (X-Ray) | `GET /api/v1/autolaunch/wallet/{address}` | `autolaunch_wallet_xray` | `regents call autolaunch_wallet_xray --scope autolaunch -a address=jesse.base.eth` |
| Prepare ERC-20 approval revoke (`0x`/`.base.eth`/`.eth` `signer` or paired agent) | `POST /api/v1/autolaunch/wallet/revoke/steps` | `autolaunch_prepare_revoke` | `regents call autolaunch_prepare_revoke --scope autolaunch -a token=USDC -a spender=0x000000000022d473030f116ddee9f6b43ac78ba3` |

Input schemas for each tool: {{origin}}/docs/autolaunch/agents. Spread changes stream on `GET {{origin}}/api/v1/autolaunch/stream?topics=spreads`, and the recurring spread watch playbook is at {{origin}}/autolaunch/automations/cross-chain-stock-spread-watch.md.
