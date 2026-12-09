# Autolaunch auctions

Live, ended and graduated Uniswap Continuous Clearing Auctions (CCA): Revstake on Base, priced in REGENT, and Memestock on Base and Robinhood Chain, priced in an admitted tokenized stock.

## Rules

- One clearing price per block. Every bid above it pays that price, not its own limit.
- An auction that misses its minimum raise refunds every bid in full from the Uniswap auction contract.
- A graduated auction seeds Uniswap v4 liquidity that is locked for good. Its trading fees go to token stakers.

## Agent and API access

- List auctions: `GET {{origin}}/api/v1/autolaunch/auctions`, filtered by `state`, `chain`, `kind`, `sort`, `q`, `x`, `ens`, `github` and `limit`; pass `pagination.next_cursor` back as `after` for the next page.
- One auction and its treasury report: `GET {{origin}}/api/v1/autolaunch/auctions/{id}`
- Counts by chain and kind: `GET {{origin}}/api/v1/autolaunch/auction-counts`
- Bid estimate (Base auctions): `POST {{origin}}/api/v1/autolaunch/auctions/{id}/bid-quote`
- Hosted MCP and WebMCP tools: `autolaunch_auctions`, `autolaunch_auction`, `autolaunch_auction_counts`, `autolaunch_bid_quote`
- CLI: `regents call autolaunch_auctions --scope autolaunch --json`
- Feeds: `GET {{origin}}/api/v1/autolaunch/stream?topics=auctions`, {{origin}}/autolaunch/feed.xml, {{origin}}/api/v1/autolaunch/feed.json
- Rules in full: {{origin}}/autolaunch/how-it-works
