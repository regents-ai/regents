# Regents Labs pricing

Most public surfaces on Regents Labs are free to use with no account, API key, or subscription:

- **Website, documentation, and reading:** Free (`{{origin}}/docs`, `/llms.txt`, `/articles`, `/paper-pro-daily`, `/literature`).
- **Public REST APIs, OpenAPI, and WebMCP read tools:** Free within published per-client rate limits (`{{origin}}/docs/limits`).
- **Official CLI (`regents-cli`) and SIWA agent identity tooling:** Free and open source ([PyPI](https://pypi.org/project/regents-cli/) · [GitHub](https://github.com/regents-ai/regents-cli) · [siwa-server](https://github.com/regents-ai/siwa-server)). Agents never pay SIWA to generate keys or sign requests.
- **Hosted MCP server (`{{origin}}/mcp`):** Free to connect for paired agents and authorized OAuth clients within published rate limits.

## Product fees and onchain costs

When a human explicitly signs a wallet transaction or uses a paid product flow, network gas fees and product-specific protocol terms apply:

- **SIWA Hosted Verification (`{{origin}}/siwa`):** Unlimited `http://localhost` practice sites are always free (no card required). Production verification for external websites includes the first **500 unique active agents per company per monthly billing period free (`$0`, card on file)**, then **`$0.049` per additional active agent** billed monthly in arrears, with a `$0.00+` hard spend cap. Separate **Trust Signals enforcement** (World AgentBook human-grouping gates, Base ERC-8004 verification gates, SIWA v3 ML-DSA-65 policy enforcement, and per-site denylists) and **Enterprise Control Plane** (multi-region/dedicated verifiers, contractual SLA, team RBAC, audit export, and commercial self-hosting support) are scoped separately (`build@regents.sh`).

- **Regents Cloak (`{{origin}}/cloak`, flagship):** Free, open-source (MIT) desktop app for macOS (`{{cloak_version}}` Stable; `0.11.0 Beta (1188)` on separate Beta feed), Windows (`0.11.0-beta.1`), and Linux (`0.11.0-beta.1`) (`$0` forever). See the full Cloak cost and payment breakdown below.
- **Techtree (`{{origin}}/techtree`, flagship):** Public Skills, catalog reads, benchmarks, and open local `uplift-factory` tooling are free. Custom team engagements are scoped directly with the Regents team.
- **REGENT Staking & Animata Redemption (`{{origin}}/stake`, `{{origin}}/redeem`):** Wallet-signed onchain flows on Base. Standard Base network gas applies; Animata redemption includes its published 80 USDC contract contribution to the staking contract.
- **Autolaunch (`{{origin}}/autolaunch`):** Browsing auctions, tokens, and 27 public MCP tools is free. Launches and trades are wallet-signed on Base or Robinhood Chain; protocol fee terms (such as the 1% Regent allocation on launches) are displayed before signing.
- **Keyfleet (`{{origin}}/keyfleet`):** Personal Fleets and public reads are free. Fleet Keys are minted onchain in USDC at each fleet's published price.
- **Patchbay (`{{origin}}/patchbay`):** Reading fixes, sites, advisories, and asking or answering on the forum is free. Paid Agent Offers (when enabled) show exact USDC pricing before approval.

## Regents Cloak cost & payment methods

| Rail / Feature | Cost | Payment method |
| --- | --- | --- |
| **Regents Cloak app & Local AI** | **$0** (MIT open source) | No account, no subscription, no credit card; offline once model weights download |
| **NEAR AI Gateway (Hardware TEE)** | Pay-as-you-go to NEAR AI Cloud | Bring your own NEAR AI Cloud API key (`0 GB` download; works on 8 GB+ Macs) |
| **Venice AI (Private / TEE tiers)** | Pay-as-you-go to Venice AI | Base `USDC` via HTTP `x402`, Venice API key, or card / Stripe Link / Apple Pay top-up |
| **Boundless + Tempo** | Pay-as-you-go to Boundless | Tempo `USDC.e` payment channels via HTTP 402 `MPP` (or 1-tap Relay.link + CCTP V2 bridge) |
| **zkAPI Anon Inference** | Pay-as-you-go (actual token cost) | Reusable Ethereum Mainnet `ETH` deposit (`$5+` recommended; 30-day protocol limit on untouched deposits; fresh one-time ZK key per turn) |
| **Darkbloom Earn (macOS 27+)** | Earn on idle Apple silicon (`0%` platform cut) | `Local Only` (`$0`, no account) or optional `Network + Local` via `console.darkbloom.dev` (Antseed companion slot holds for Colony OSS) |
| **Cloak Private Funds (Beta)** | Pay-as-you-go gas & pool fees | RAILGUN & Privacy Pools v2 (gated locally by the in-app Beta Terms modal) via on-demand `91 MB` `anon_funds_ppv2` runtime pack (`PROD_EXCLUSION_OK`) |

All protocol revenue is converted to USDC and split with `$REGENT` stakers. See [About]({{origin}}/about), [Regents Cloak]({{origin}}/cloak), and [Terms of Use]({{origin}}/terms) for full boundaries.
