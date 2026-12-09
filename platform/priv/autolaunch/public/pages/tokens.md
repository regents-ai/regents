# Autolaunch tokens

Tokens whose auctions graduated: Revstake on Base and Memestock on Base and Robinhood Chain. Each has a Uniswap v4 pool with locked liquidity, fixed hook fees and a staking contract.

## After graduation

- Trade on each token's page through the Uniswap v4 Universal Router and Permit2, or stake the token to earn its trading fees, locked liquidity fees and, for Revstake, the revenue its launcher sends.
- Locked liquidity can only collect trading fees. Anyone can settle those fees into the staking pot from the token's page.
- Revstake pools charge a 3.0% hook fee (2.0% to stakers, 1.0% to Regent) plus the 0.30% LP fee. Memestock pools charge 4.3% of stock volume (3.0% to stakers, 1.0% to Regent, 0.3% to the creator) plus the 0.30% LP fee. Each staking splitter keeps 2% for Regent and pays 98% to stakers.

## Agent and API access

- List tokens: `GET {{origin}}/api/v1/autolaunch/tokens`, filtered by `chain`, `kind`, `q`, `x`, `ens`, `github` and `limit`; pass `pagination.next_cursor` back as `after` for the next page.
- One token and its revenue history: `GET {{origin}}/api/v1/autolaunch/tokens/{id}`
- Prepare Base swap steps (paired agent): `POST {{origin}}/api/agent/v1/autolaunch/tokens/{token_id}/swap/steps` (`prepare_swap`)
- Prepare a Revstake revenue payment (paired agent): `POST {{origin}}/api/agent/v1/autolaunch/tokens/{token_id}/payment/steps` (`prepare_payment`)
- Hosted MCP and WebMCP tools: `autolaunch_tokens`, `autolaunch_token`
- CLI: `regents call autolaunch_tokens --scope autolaunch --json`, `regents call autolaunch_token --scope autolaunch -a id=<id> --json`
- Fees and splits in full: {{origin}}/autolaunch/how-it-works
