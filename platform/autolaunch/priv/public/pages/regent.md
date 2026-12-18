# REGENT and Autolaunch

`$REGENT` (`0x6f89bcA4eA5931EdFCB09786267b251DeE752b07` on Base) is the shared token across Regents Labs products.

- Revstake quote asset: every Revstake auction on Base is priced in REGENT and locks REGENT liquidity in Uniswap v4.
- Fee routing: Autolaunch routes 1% of Revstake swap volume, 1% of Base Memestock stock swap volume (converted to USDC) and 2% of token staking splitter inflows toward REGENT staking (`0xb027Dc261636E30Cbc0fE25b2F8e1ed273354AB5` on Base). Covered calls add 1% of each premium.
- Stake REGENT: {{origin}}/stake
- Convert accumulated fees: {{origin}}/autolaunch/convert
- How Autolaunch works: {{origin}}/autolaunch/how-it-works
