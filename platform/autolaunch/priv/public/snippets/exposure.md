### Isolated After-Hours Exposure

Version 1 series on Base split a stock token into After-hours (16:00 close to 09:30 open, New York time) and Market-hours tokens priced from Chainlink. No further series will open on version 1 while version 2 is built; existing series stay readable and redeemable. Rules: `/autolaunch/stock/isolated-afters`. Prepare returns unsigned ERC-8021 steps for the owner's wallet to sign.

| Hosted MCP and WebMCP tool | HTTP Route | CLI (`regents call --scope autolaunch`) | Input JSON Schema |
| --- | --- | --- | --- |
| `autolaunch_after_hour_stocks_list` | `GET /api/v1/autolaunch/after-hour-stocks` | `regents call autolaunch_after_hour_stocks_list --scope autolaunch` | `{}` |
| `autolaunch_after_hour_stocks_series` | `GET /api/v1/autolaunch/after-hour-stocks/{series}` | `regents call autolaunch_after_hour_stocks_series --scope autolaunch` | `{"series": "0x..."}` |
| `autolaunch_my_after_hour_stocks` | `GET /api/agent/v1/autolaunch/after-hour-stocks/{series}/holdings` | `regents call autolaunch_my_after_hour_stocks --scope autolaunch` | `{"series": "0x..."}` |
| `autolaunch_after_hour_stocks_prepare` | `POST /api/agent/v1/autolaunch/after-hour-stocks/{series}/steps` | `regents call autolaunch_after_hour_stocks_prepare --scope autolaunch` | `{"series": "0x...", "kind": "buy"\|"sell"\|"mint"\|"redeem"\|"update"\|"end", "leg"?: "overnight"\|"session", "amount"?: int, "overnight"?: int, "session"?: int, "signer"?: "0x..."}` |