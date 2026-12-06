### Earn

Compare live DeFi yield vaults across **Base** (23 live-RPC-verified vaults: Aave V3 `USDC`/`WETH`/`EURC`/`cbBTC`/`cbETH`/`wstETH`/`weETH`, Morpho ERC-4626 `Gauntlet`/`Steakhouse`/`Clearstar`/`Moonwell`/`Spark` vaults, Spark Savings `sUSDC`, Compound III Comet `USDC`/`WETH`/`AERO`, and Fluid `fWETH`) and **Robinhood Chain** (Morpho ERC-4626 `Steakhouse`/`Yearn`/`Galaxy` `USDG` vaults) at `/autolaunch/earn`, with Base vs Merkl/Morpho reward APR broken out separately. Zero protocol fee; pass `from_native_eth: true` on Base WETH vaults to wrap native ETH ahead of deposit, or use `prepare_earn_rebalance` and `prepare_aave_repay` for 1-click vault switches and Aave V3 debt repayment.

| Hosted MCP (`/mcp/autolaunch`) | WebMCP | HTTP Route | CLI (`regents autolaunch`) | Input JSON Schema |
| --- | --- | --- | --- | --- |
| `earn_products` | `autolaunch_earn_products` | `GET /api/v1/autolaunch/earn/products` | `earn list` | `{}` |
| `earn_quote` | `autolaunch_earn_quote` | `POST /api/agent/v1/autolaunch/earn/quote` | `earn quote` | `{"product": "morpho-gauntlet-usdc", "kind": "deposit"\|"withdraw", "amount"?: "100000000", "everything"?: true, "from_native_eth"?: true, "signer"?: "0x..."}` |
| `earn_positions` | `autolaunch_earn_positions` | `GET /api/agent/v1/autolaunch/earn/positions` | `earn positions` | `{}` |
| `prepare_earn` | `autolaunch_earn_prepare` | `POST /api/agent/v1/autolaunch/earn/steps` | `earn prepare` | `{"product": "morpho-gauntlet-usdc", "kind": "deposit"\|"withdraw", "amount"?: "100000000", "everything"?: true, "from_native_eth"?: true, "signer"?: "0x..."}` |
| `prepare_earn_rebalance` | `autolaunch_earn_rebalance` | `POST /api/v1/autolaunch/earn/rebalance/steps` | `earn rebalance` | `{"from_product": "aave-usdc", "to_product": "morpho-gauntlet-usdc", "amount"?: "100000000", "everything"?: true, "signer": "0x..."}` |
| `prepare_aave_repay` | `autolaunch_aave_repay` | `POST /api/v1/autolaunch/earn/aave-repay/steps` | `earn aave-repay` | `{"asset": "USDC", "amount": "50000000", "signer": "0x..."}` |