# Autolaunch changes

Read the [product map](README.md), [platform conventions](../AGENTS.md) and [repository instructions](../../AGENTS.md). Run Mix from `platform/` with the shared project.

- Keep market and authorization rules in the existing domain. Compare public reads, browser tools and hosted commands against the same data. Preserve decimal strings and pagination.
- Preserve the distinction between a quote, an unsigned request, a wallet decision and a confirmed receipt. Every distinct wallet press reaches the wallet. Never replay a pending transaction.
- Run the focused checks in the product map. For browser tools, run `mix assets.build` before `npm run test:webmcp`. Check both HTTP prefixes and the market links Cloak uses.
- Keep contract builds outside the web release. Preserve historical sources, claims instructions and deployment records. No signing, claims, wallet actions, publishing or deployment without explicit approval.
