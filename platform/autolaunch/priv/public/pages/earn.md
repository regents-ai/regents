# Earn on Base and Robinhood Chain

Compare lending and vault rates side by side, then deposit or withdraw from your own wallet. Autolaunch charges no fee on Earn deposits or withdrawals and never holds custody.

The displayed rate is annualized before compounding and can change. Open **Market details** for the block and time of a reading.

## Protocols

- Base (`8453`, 23 live vaults): Aave V3 (`USDC`, `WETH`, `EURC`, `cbBTC`, `cbETH`, `wstETH`, `weETH`), Morpho ERC-4626 vaults curated by Gauntlet, Steakhouse, Clearstar, Moonwell and Spark, Spark Savings `sUSDC`, Compound III (Comet) `USDC`/`WETH`/`AERO`, and Fluid `fWETH`.
- Robinhood Chain (`4663`): Morpho ERC-4626 `USDG` vaults (Steakhouse, Yearn and Galaxy).

Rates show Base supply APY and Merkl/Morpho incentive reward APR separately (`base_yearly_percent` and `reward_yearly_percent`), read live from the chain at the latest block on every request. Base WETH vaults support `from_native_eth: true` (prepending `WETH.deposit()` ahead of approve + supply). Prepared transactions are unsigned, carry Regents' ERC-8021 Builder Code, and execute in one click via EIP-5792 atomic batching on smart wallets.

## Agent and API access

| Action | HTTP route | Hosted MCP (`/mcp/autolaunch`) | WebMCP | CLI (`regents call --scope autolaunch`) |
| --- | --- | --- | --- | --- |
| List and rank products | `GET /api/v1/autolaunch/earn/products` | `earn_products` | `autolaunch_earn_products` | `regents call earn_products --scope autolaunch` |
| Preview a deposit or withdrawal (`0x`/`.base.eth`/`.eth` `signer` or paired agent) | `POST /api/v1/autolaunch/earn/quote` | `earn_quote` | `autolaunch_earn_quote` | `regents call earn_quote --scope autolaunch` |
| Read wallet balances (paired agent) | `GET /api/agent/v1/autolaunch/earn/positions` | `earn_positions` | `autolaunch_earn_positions` | `regents call earn_positions --scope autolaunch` |
| Prepare unsigned deposit/withdraw steps (`0x`/`.base.eth`/`.eth` `signer` or paired agent) | `POST /api/v1/autolaunch/earn/steps` | `prepare_earn` | `autolaunch_earn_prepare` | `regents call prepare_earn --scope autolaunch` |
| Prepare 1-click vault rebalance (`[withdraw, approve, supply]`) | `POST /api/v1/autolaunch/earn/rebalance/steps` | `prepare_earn_rebalance` | `autolaunch_earn_rebalance` | `regents call prepare_earn_rebalance --scope autolaunch` |
| Prepare Base Aave V3 debt repayment (`[approve, repay]`) | `POST /api/v1/autolaunch/earn/aave-repay/steps` | `prepare_aave_repay` | `autolaunch_aave_repay` | `regents call prepare_aave_repay --scope autolaunch` |

Input schemas for each tool: {{origin}}/docs/autolaunch/agents. Yield leader changes stream on `GET {{origin}}/api/v1/autolaunch/stream?topics=earn`.
