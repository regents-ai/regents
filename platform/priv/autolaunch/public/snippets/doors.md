| Action | Browser (WebMCP) | Hosted MCP (`/mcp/autolaunch`) | API | CLI |
| --- | --- | --- | --- | --- |
| Scan any Base wallet (balances, Earn, Aave HF, approvals) | Yes | Yes (public) | Yes | Yes |
| Quote Base DEXs (ETH, 2-hop, custom ERC-20), Robinhood stocks & spreads | Yes | Yes (public) | Yes | Yes |
| Read 23 Base & Robinhood Earn vaults (base + reward APR), Covered Calls & After-Hours | Yes | Yes (public) | Yes | Yes |
| List auctions, tokens & onchain stocks; estimate bids or plan strategies | Yes | Yes (public) | Yes | Yes |
| Prepare unsigned swaps, Earn deposit/rebalance, Aave repay & ERC-20 revoke | Public (`rebalance`/`aave-repay`/`revoke` with `signer`) / Paired (`trade`/`earn` deposit) | Yes (public with `signer`) / Paired | Public (`rebalance`/`aave-repay`/`revoke` with `signer`) / Paired (`trade/steps`, `earn/steps`) | Public (`rebalance`/`aave-repay`/`revoke` with `--signer`) / Paired (`trade`/`earn` prepare) |
| Subscribe to RSS, JSON Feed, SSE stream & playbooks | Yes | Yes (public) | Yes | Yes |
| Read paired account positions, Earn balances & launch drafts | Signed in | Paired agent / OAuth | Paired agent | Paired agent |
| Prepare Covered Calls, After-Hours, auction bids & save launch drafts | Signed in | Paired agent / OAuth | Paired agent | Paired agent |