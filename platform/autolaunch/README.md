# Autolaunch

[Open Autolaunch](https://regents.sh/autolaunch) · [Report an issue](https://github.com/regents-ai/regents/issues) · [Shared setup](../README.md#quickstart) · [Agent instructions](AGENTS.md)

To trace a bid, start with the [auction page](lib/regents_web/autolaunch/live/auction_live.ex) and [market answers](lib/regents_web/autolaunch/controllers/market_answer.ex). A quote is an estimate. Follow [transaction steps](lib/regents_web/autolaunch/onchain_steps.ex) to see what the user reviews in their wallet.

| Find | Start here |
| --- | --- |
| Core and web boundaries | [Regents.Autolaunch](lib/regents/autolaunch.ex) and [RegentsWeb.Autolaunch](lib/regents_web/autolaunch.ex) |
| Markets | [Auction state](lib/regents/autolaunch/auction.ex) and [trade page](lib/regents_web/autolaunch/live/trade_live.ex) |
| Browser | [Scripts](assets/js/) and [styles](assets/css/) |
| Agent access | [Public market tools](lib/regents_web/autolaunch/agent_tools/market.ex) and [tool registration](lib/regents_web/autolaunch/agent_tools.ex) for `/mcp/autolaunch` |
| Product data | [Tool descriptions](priv/tool_manifest.json), [contract interfaces](priv/abi/) and [migrations](priv/migrations/) |
| Shared setup | [Router](../lib/regents_web/router.ex) and [product registry](../lib/regents/products.ex) |

## Verify a change

From the repository root, use the [local setup](../README.md#quickstart) and a disposable PostgreSQL database. Run these checks from `platform/`.

```sh
mix test autolaunch/test/regents_web/autolaunch/human_flow_regression_test.exs
mix test test/golden_paths/autolaunch_clearing_loop_e2e_test.exs
```

Compare the amount, price and chain on the quote and the wallet review using local fixtures. Check a failed auction as well as one that graduates. Do not sign or submit a transaction.

## Contracts and tools

Use the [Autolaunch contract index](../../contracts/AUTOLAUNCH.md) to match a market to its original source and deployment record. [Historical contracts in Regents](../../contracts/src/autolaunch/) cover earlier work. [Regents CLI](https://github.com/regents-ai/regents-cli) discovers the current tools with `regents tools --scope autolaunch`.

## Move scripts to Regents CLI

With Regents CLI 2.0.2, run `regents tools --scope autolaunch` to discover the available inputs. The seven public reads below need no account or wallet. Replace the old `autolaunch` command with `regents call TOOL --scope autolaunch --json` and add `--input` with the JSON object shown. Substitute actual IDs and addresses.

| Old command | TOOL | Example input |
| --- | --- | --- |
| `auctions list` | `autolaunch_auctions` | `{"chain":"base","limit":2}` |
| `auction <id>` | `autolaunch_auction` | `{"id":"<id>"}` |
| `auctions counts` | `autolaunch_auction_counts` | `{}` |
| `bids quote` | `autolaunch_bid_quote` | `{"id":"<auction>","amount":"10.00","max_price":"0.000000000000000123"}` |
| `tokens list` | `autolaunch_tokens` | `{"q":"abc","limit":3}` |
| `token <id>` | `autolaunch_token` | `{"id":"<id>"}` |
| `treasury security <address>` | `autolaunch_treasury` | `{"address":"<address>"}` |

```sh
regents call autolaunch_auctions --scope autolaunch --input '{"chain":"base","limit":2}' --json
```

Keep `amount` and `max_price` as decimal strings. Pass the previous page's cursor as `after` without changing it. The quote is unsigned. Check the exit code before reading results. Regents exposes the result directly and can add `next_steps`. Remove the old `.body` lookup in scripts and handle missing records explicitly.
