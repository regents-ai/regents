# Covered calls on Base

List a Base stock token you own as a weekly covered call, buy a call, post a standing USDC bid, or sell straight into a bid. The contract is `CoveredCallsV2` on Base (`8453`). Covered calls are available to eligible people outside the US.

## Rules

- Collateral: the seller locks the stock token itself, such as `AMZNc`, in the contract. Each call is covered one for one, and exercise delivers that stock to the buyer.
- Money: premiums, bids and strike payments are USDC (6 decimals).
- Expiries: Fridays at 21:00 UTC. A quote offers the next four. Fridays when the US stock market is shut or closes early are left out.
- Exercise: the buyer exercises with their own transaction within 24 hours after expiry, paying the strike in USDC for the stock. Nothing exercises automatically. An unexercised call expires and the seller claims the stock back. Strike payments wait in the contract until the seller collects them.
- Standing bids: a buyer escrows the full USDC premium as a bid. A holder sells into it (`sell_to_bid`), which locks their stock and pays them the premium less the fee.
- Fee: 1% of each premium goes to REGENT stakers when a call changes hands. Listing, bidding and cancelling an unfilled order cost only gas.
- Custody: every approval, listing, bid, fill, exercise, cancel and claim is signed by the owner's wallet. The prepare tool returns unsigned ERC-8021 steps.

## Agent and API access

| Action | HTTP route | Hosted MCP (`/mcp/autolaunch`) | WebMCP | CLI (`regents call --scope autolaunch`) |
| --- | --- | --- | --- | --- |
| Read the order book | `GET /api/v1/autolaunch/covered-calls/{symbol}` | `covered_call_book` | `autolaunch_covered_call_listings` | `regents call covered_call_book --scope autolaunch -a symbol=AMZNc` |
| Quote a strike and premium | `POST /api/v1/autolaunch/covered-calls/{symbol}/quote` | `covered_call_quote` | `autolaunch_covered_call_quote` | `regents call covered_call_quote --scope autolaunch -a symbol=AMZNc -a expiry=<unix>` |
| Read wallet positions (paired agent) | `GET /api/agent/v1/autolaunch/covered-calls/{symbol}/positions` | `covered_call_positions` | `autolaunch_my_covered_calls` | `regents call covered_call_positions --scope autolaunch -a symbol=AMZNc` |
| Prepare unsigned steps (paired agent) | `POST /api/agent/v1/autolaunch/covered-calls/{symbol}/steps` | `prepare_covered_call` | `autolaunch_covered_call_prepare` | `regents call prepare_covered_call --scope autolaunch -a symbol=AMZNc` |

Input schemas for each tool: {{origin}}/docs/autolaunch/agents. Live order book changes also arrive on `GET {{origin}}/api/v1/autolaunch/stream?topics=covered_calls`.
