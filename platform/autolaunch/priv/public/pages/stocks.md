# Autolaunch stocks

A directory of tokenized US stocks and ETFs on Base (`8453`) and Robinhood Chain (`4663`). Each entry names its issuer, contract address, Chainlink price feed, dated DEX pool observations, its sibling on the other chain, and what Autolaunch supports for it: spot trading, Memestock launches and covered calls.

## Availability

- `available`: admitted for Memestock launches and spot trading.
- `soon`: the stock token, pool and price feed are identified, and route admission is pending. Base stocks with a verified pool already trade on {{origin}}/autolaunch/trade.
- `feed_required`: the token and pool are verified, but launches wait for a verified Chainlink feed on the same chain.

## Agent and API access

- Directory: `GET {{origin}}/api/v1/autolaunch/stocks`, filtered by `chain`, `availability` and `q`. With neither `limit` nor `cursor` it returns the whole directory. Send `limit` (1 to 100) or a `cursor` from `pagination.next_cursor` to read it a page at a time.
- One stock by symbol, such as `NVDAc`, `NVDA` or `AMZNc`: `GET {{origin}}/api/v1/autolaunch/stocks/{symbol}`
- Hosted MCP and WebMCP tools: `autolaunch_stocks`, `autolaunch_stock`
- CLI: `regents call autolaunch_stocks --scope autolaunch --json`, `regents call autolaunch_stock --scope autolaunch -a symbol=NVDAc --json`
- Related reads: `GET {{origin}}/api/v1/autolaunch/trade/spreads`, `GET {{origin}}/api/v1/autolaunch/covered-calls/{symbol}`, `GET {{origin}}/api/v1/autolaunch/after-hour-stocks`
