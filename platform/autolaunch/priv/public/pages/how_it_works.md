# How Autolaunch works

Every Autolaunch token is sold in a Uniswap Continuous Clearing Auction (CCA). A successful auction graduates into a Uniswap v4 pool whose liquidity is locked for good and whose trading fees go to stakers.

## The auction

- A bidder sets a total budget and a maximum price per token.
- The bid is spread across the remaining blocks. Each block clears at one price, where demand meets the tokens released in that block.
- Every bid above the clearing price pays the clearing price, not its own limit. Arriving early, bundling or timing a block gives no better price.
- From v2 on, an auction opens at the lowest floor the contract accepts, and its minimum raise is the whole sale allocation at that floor. The launcher chooses neither. If the minimum is not met, the Uniswap auction contract refunds every bid in full and every token is retired to the dead address.

## Supply and terms

| Field | Revstake (Base v3) | Memestock (Base v3 and Robinhood v2) |
| --- | --- | --- |
| Quote asset | REGENT on Base | An admitted tokenized stock (USDC or USDG can be converted in the same transaction) |
| Total supply | 100,000,000,000 | 1,000,000,000 |
| Auction allocation | 20% (20B) | 49.75% (497.5M) |
| Locked Uniswap v4 liquidity reserve | Up to 10% (10B) | 49.75% (497.5M) |
| Treasury or creator | 70% vests to the treasury over 1 year | 0.5% (5M) released to the creator ({{memestock_release_base}} on Base, {{memestock_release_robinhood}} on Robinhood Chain) |
| Auction length | {{revstake_auction}} | {{memestock_auction_base}} on Base, {{memestock_auction_robinhood}} on Robinhood Chain |
| Launch fee | None (gas only) | None (gas only) |

The four v1 Memestock launches (`AGI`, `JollyB`, `BITE`, `RDOG`) keep their original 80% / 20% terms. Claims, trading and staking work for them as for every other token.

## Trading fees and staking

Every pool charges the standard 0.30% Uniswap v4 LP fee, which the locked position collects for token stakers, plus a fixed hook fee:

- Revstake (Base v2 and v3): 3.0% hook fee. 2.0% goes to the token's staking splitter and 1.0% to REGENT staking (or to the Regent Safe when it is collected in the launch token). A launcher can also send offchain or x402 stablecoin revenue to the token's payment receiver.
- Memestock (Base v2 and v3, Robinhood v2): 4.3% of gross stock volume. 3.0% goes to the token's staking splitter, 1.0% to REGENT staking (converted to USDC on Base, held as USDG on Robinhood Chain until the transfer to Base is set up) and 0.3% to the launch creator, in stock.
- Staking splitter: each token's splitter keeps 2% for Regent and pays the other 98% to stakers. On Memestock that is pro rata to the staked amount. On Revstake it follows each staker's share of total supply, and the unstaked share goes to the treasury.

## Safety boundaries

- Liquidity is locked in a contract that can only collect trading fees. Anyone can settle those fees into the staking pot from the token's page.
- Trading fees and staking splits are fixed in the contracts.
- Autolaunch never holds keys. Every bid, claim, launch, trade and stake is signed by the person's own wallet.

## Other markets

- Trade and spreads: {{origin}}/autolaunch/trade (`GET /api/v1/autolaunch/trade/quote`, `GET /api/v1/autolaunch/trade/spreads`)
- Covered calls: {{origin}}/autolaunch/stock/covered-call (`GET /api/v1/autolaunch/covered-calls/{symbol}`)
- Isolated After-Hours Exposure: {{origin}}/autolaunch/stock/isolated-afters (`GET /api/v1/autolaunch/after-hour-stocks`)
- Earn: {{origin}}/autolaunch/earn (`GET /api/v1/autolaunch/earn/products`)
- Developer guide and contract ABIs: {{origin}}/docs/autolaunch, {{origin}}/autolaunch/contracts/abi
