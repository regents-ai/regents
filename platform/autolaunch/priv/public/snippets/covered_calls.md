### Covered calls

Weekly covered calls on Base stock tokens (`CoveredCallsV2`): Friday 21:00 UTC expiries, a 24-hour exercise window and a 1% premium fee to REGENT stakers. Rules: `/autolaunch/stock/covered-call`. `prepare_covered_call` returns unsigned ERC-8021 steps for the owner's wallet to sign. Amounts are integers: stock in raw units, prices in micro-USDC per whole token, `expiry` in Unix seconds.

| Hosted MCP (`/mcp/autolaunch`) | WebMCP | HTTP Route | CLI (`regents call --scope autolaunch`) | Input JSON Schema |
| --- | --- | --- | --- | --- |
| `covered_call_book` | `autolaunch_covered_call_listings` | `GET /api/v1/autolaunch/covered-calls/{symbol}` | `regents call covered_call_book --scope autolaunch` | `{"symbol": "AMZNc"}` |
| `covered_call_quote` | `autolaunch_covered_call_quote` | `POST /api/v1/autolaunch/covered-calls/{symbol}/quote` | `regents call covered_call_quote --scope autolaunch` | `{"symbol": "AMZNc", "expiry": <one of the next four Friday 21:00 UTC expiries>, "amount"?: int, "strike_per_token"?: int, "premium_per_token"?: int}` |
| `covered_call_positions` | `autolaunch_my_covered_calls` | `GET /api/agent/v1/autolaunch/covered-calls/{symbol}/positions` | `regents call covered_call_positions --scope autolaunch` | `{"symbol": "AMZNc"}` |
| `prepare_covered_call` | `autolaunch_covered_call_prepare` | `POST /api/agent/v1/autolaunch/covered-calls/{symbol}/steps` | `regents call prepare_covered_call --scope autolaunch` | `{"symbol": "AMZNc", "kind": "list"\|"fill"\|"cancel"\|"exercise"\|"claim"\|"collect_strike"\|"bid"\|"raise_bid"\|"cancel_bid"\|"refund_bid"\|"sell_to_bid", "listing_id"?: int, "bid_id"?: int, "amount"?: int, "strike_per_token"?: int, "premium_per_token"?: int, "expiry"?: int, "signer"?: "0x..."}` |