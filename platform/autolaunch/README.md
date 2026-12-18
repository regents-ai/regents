# Autolaunch

[Open Autolaunch](https://regents.sh/autolaunch) · [Shared setup](../README.md#quickstart) · [Agent instructions](AGENTS.md)

To trace a bid, start with the [auction page](../lib/regents_web/autolaunch/live/auction_live.ex) and [market answers](../lib/regents_web/autolaunch/controllers/market_answer.ex). A quote is an estimate. Follow [transaction steps](../lib/regents_web/autolaunch/onchain_steps.ex) to see what the user reviews in their wallet.

| Find | Start here |
| --- | --- |
| Core and web boundaries | [Regents.Autolaunch](../lib/regents/autolaunch.ex) and [RegentsWeb.Autolaunch](../lib/regents_web/autolaunch.ex) |
| Markets | [Auction state](../lib/regents/autolaunch/auction.ex) and [trade page](../lib/regents_web/autolaunch/live/trade_live.ex) |
| Browser | [Scripts](../assets/js/autolaunch/) and [styles](../assets/css/autolaunch/) |
| Agent access | [Public market tools](../lib/regents_web/autolaunch/agent_tools/market.ex) and [tool registration](../lib/regents_web/autolaunch/agent_tools.ex) for `/mcp/autolaunch` |
| Product data | [Tool descriptions](../priv/autolaunch/tool_manifest.json), [contract interfaces](../priv/autolaunch/abi/) and [migrations](../priv/autolaunch/migrations/) |
| Shared setup | [Router](../lib/regents_web/router.ex) and [product registry](../lib/regents/products.ex) |

## Verify a change

From the repository root, use the [local setup](../README.md#quickstart) and a disposable PostgreSQL database. Run these checks from `platform/`.

```sh
mix test test/regents_web/autolaunch/human_flow_regression_test.exs
mix test test/golden_paths/autolaunch_clearing_loop_e2e_test.exs
```

Compare the amount, price and chain on the quote and the wallet review using local fixtures. Check a failed auction as well as one that graduates. Do not sign or submit a transaction.

## Contracts and tools

Use the [Autolaunch contract index](https://github.com/regents-ai/autolaunch/blob/main/contracts/README.md) to match a market to its original source and deployment record. [Historical contracts in Regents](../../contracts/src/autolaunch/) cover earlier work. [Regents CLI](https://github.com/regents-ai/regents-cli) discovers the current tools with `regents tools --scope autolaunch`.
