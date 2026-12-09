# Isolated After-Hours Exposure on Base

Status: version 1 ran on Base and worked. No further series will open on version 1, and version 2 of the contract is being built. Existing series stay readable, and their tokens redeem under each series' published terms.

A series splits a Base stock token for a fixed term into two tokens. Version 1 used Amazon (`AMZNc`).

- After-hours carries the stock's moves while the market is closed, from each 16:00 close to the next 09:30 open (New York time).
- Market-hours carries its moves while the market is open, from each 09:30 open to the 16:00 close.

## How a series works

- Prices: each open and close is the latest value of the Coinbase stock's Chainlink feed on Base at 09:30 or 16:00 New York time. These are scheduled feed values, not the exchange's official opening and closing prices.
- Backing: both tokens start at half the stock price. While the series runs, one of each token redeems for one stock token held by the series contract.
- Loss: if a price takes either token's value to zero or below, the series ends at that price and the other token receives all the stock. A series also ends early if a price cannot be recorded within seven days of its time.
- Trading: each token trades against USDC in its own Aerodrome pool on Base.
- Custody: every mint, swap and redemption is prepared unsigned and signed by the owner's wallet.
- Eligibility: available to eligible people outside the US.

## Agent and API access

| Action | HTTP route | Hosted MCP and WebMCP tool | CLI (`regents call --scope autolaunch`) |
| --- | --- | --- | --- |
| List series | `GET /api/v1/autolaunch/after-hour-stocks` | `autolaunch_after_hour_stocks_list` | `regents call autolaunch_after_hour_stocks_list --scope autolaunch` |
| Read one series | `GET /api/v1/autolaunch/after-hour-stocks/{series}` | `autolaunch_after_hour_stocks_series` | `regents call autolaunch_after_hour_stocks_series --scope autolaunch -a series=<series>` |
| Read wallet holdings (paired agent) | `GET /api/agent/v1/autolaunch/after-hour-stocks/{series}/holdings` | `autolaunch_my_after_hour_stocks` | `regents call autolaunch_my_after_hour_stocks --scope autolaunch -a series=<series>` |
| Prepare unsigned steps (paired agent) | `POST /api/agent/v1/autolaunch/after-hour-stocks/{series}/steps` | `autolaunch_after_hour_stocks_prepare` | `regents call autolaunch_after_hour_stocks_prepare --scope autolaunch -a series=<series>` |

Input schemas for each tool: {{origin}}/docs/autolaunch/agents.
