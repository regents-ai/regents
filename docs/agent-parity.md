# Agent parity

Sean, 28 Oct 2026: "any action only a human can do" on the site is a bug. An agent may
own a Privy account itself, so everything an account's owner, a staker, a token or
Animata holder or a site admin can do on regents.sh, an agent can do through each of
five surfaces: the website in headless Chromium, WebMCP, hosted MCP at `/mcp` for
signed agents, the Claude connector (the `/mcp` a person adds to their Claude account,
signed in with OAuth), and the regents CLI. This file has one row per action.

## Consolidated site

The four folded products share the Regents SIWA audience, account and hosted `/mcp` entry point. The current public capability records are under `/api/v1/<product>/capabilities`, and the registered hosted tools are in `platform/lib/regents_web/<product>/agent_tools.ex` where that product has a hosted domain. OAuth access depends on the deployment and the connector’s scope. The published CLI and native browser execution need their own verification.

| Action | HTTP / browser | Hosted MCP | Gap |
| --- | --- | --- | --- |
| Patchbay offer market and sealed campaigns | `/patchbay/offers`, `GET /api/v1/patchbay/offers` and the campaign manifest endpoint. Browser tools `patchbay_offers` and `patchbay_read_offer_campaign`. | `patchbay_read_offers` and `patchbay_read_offer_campaign` under the usual MCP authentication | Public HTTP also works from a shell. No dedicated CLI command added. |
| Patchbay public search and thread | Mounted HTTP reads and product WebMCP | `patchbay_search_threads`, `patchbay_get_thread` | Confirm the deployed tool schema after release |
| Patchbay question and reply | Signed HTTP with current pairing | Unavailable in the consolidated registry | Restore through the same authorized forum actions |
| Techtree catalog, publications, comparisons and Wallet Bench | Public product HTTP and WebMCP | Read-only `techtree_*` tools | Verify discovery with a deployed connection after release |
| Keyfleet agent feed | Signed HTTP stream and catch-up | The stream uses HTTP | Confirm reconnect, missed-event read and full sync in a paired session |
| Stock spreads | Trade → Live spreads, `GET /api/v1/autolaunch/trade/spreads`, WebMCP `autolaunch_trade_spreads` | `autolaunch_trade_spreads` on `/mcp/autolaunch` | CLI source command `trade spreads` requires a client release. |
| Strategy preview | Trade → Strategy planner, `GET /api/v1/autolaunch/strategies/plan`, WebMCP `autolaunch_strategy_plan` | `autolaunch_strategy_plan` on `/mcp/autolaunch` | CLI source command `strategies plan` requires a client release. |
| Recurring agent reads | Trade → Automations, `GET /api/v1/autolaunch/automations`, WebMCP `autolaunch_automations` | `autolaunch_automations` on `/mcp/autolaunch` | CLI source command `automations list` requires a client release. Each downloadable skill includes a public HTTP read. |
| Autolaunch markets and launch drafts | Public market reads. Drafts and positions require a signed-in person or paired agent | `autolaunch_auctions`, `autolaunch_auction`, `autolaunch_tokens`, `autolaunch_token`, `autolaunch_treasury`, `autolaunch_bid_quote`, `autolaunch_my_positions` and Revstake and Memestock draft tools | Draft saves follow prelaunch admission. Verify with a deployed paired agent after release |
| Autolaunch Base swap and revenue-payment preparation | Signed HTTP for paired agents when the deployment enables each feature | `prepare_swap` and `prepare_payment` return unsigned wallet steps | Both flags default off. The person signs with their own linked wallet. |

## Account brief and recurring reads

The site contract exposes `regents protocol account brief` at `GET /api/agent/v1/return-brief`. The hosted and browser tool is `regents_return_brief`. Each suggested follow-up identifies the command or tool and its arguments. A current pairing is required. The person can copy a recurring prompt on Account, Points, Stake, Redeem, or Start. The CLI package is released from the separate regents-cli repository.

| Action | CLI after `regents protocol` | Hosted MCP and WebMCP |
| --- | --- | --- |
| Shared profile, verified wallets, verified connections | `account profile`, `account wallets`, `account connections` | `regents_profile`, `regents_account_wallets`, `regents_account_connections` |
| Check a name and remaining free claims | `names check`, `names allowance` | `regents_name_check`, `regents_name_allowance` |
| Reserve a free name | `names claim-free` | `regents_name_claim_free` |
| Read the public staking snapshot | `staking summary` | `regents_stake_summary` |
| Prepare unsigned Base wallet steps | `staking prepare`, `redeem prepare` | `regents_stake_prepare_steps`, `regents_redeem_prepare_steps` |
| Read the paired wallet’s redemption status | `redeem summary` | `regents_redeem_summary` |

Preparing wallet steps returns calldata for review. The owner signs in their own wallet. Reserving a free name writes to the owner’s account and consumes one allowance.

## Historical inventory

Audited on regents main `4948e2d1` (29 Oct 2026), read from the committed tree only.
Credits were removed on 12 Nov 2026: their rows are gone and R7 and R8 are closed.
Sources: `platform/lib/regents_web/router.ex`, `platform/lib/regents_web/endpoint.ex`,
every `handle_event` in `platform/lib/regents_web/live/` and
`platform/lib/regents_web/components/`, the wallet step builders
(`Regents.Stake.Steps` and `Regents.Redeem.Steps`, both sent through
`RegentsWeb.Chain.OnchainSteps`), `platform/priv/tool_manifest.json` (22 tools),
`cli/regents/commands.json` (16 commands),
the shared profile `RegentIdentity.HTTP` (then this repository's `identity/`, now
elixir-utils' `ash_components/identity`) and the shared agents
router from elixir-utils `14013e42` (`RegentAgents.HTTP`: pair, me, whoami). The
local showcase, the Privy showcase and the motion lab (`/showcase`, `/animations`)
were skipped.

## Key

- **Page**: an agent that owns the account can finish it in headless Chromium with its
  own wallet. Every signed-in page row waits on R1. While the site is closed
  (`REGENTS_APP_SURFACES=off`) only the home page, signing out, the legal pages,
  Articles, the AI & SCIFI books, About, the docs, Paper Pro Daily, `/start`, the
  health and docs reads and the Reading reads stay open; the code does not say which
  way production is set.
- **WebMCP**: the tool in `platform/priv/tool_manifest.json`. A signed tool takes only its
  input; the agent's browser host signs the exact request with the agent's own SIWA key, and
  it acts for the agent's paired person. There are no wallet tools.
- **MCP**: hosted `/mcp` for signed agents. regents.sh has none: no route, no plug and
  no MCP library in its dependencies (R2).
- **Connector**: the Claude connector at `/mcp`, signed in with OAuth. regents.sh has
  none: no OAuth routes and no connector code (R3).
- **CLI**: the command in `cli/regents/commands.json`, matched on route and operation id. All
  16 are in released regents-cli 1.10.28 and in regents-cli main
  (`platforms/protocol/commands.json`), so nothing here waits for the next release.
  There are no wallet commands.
- **Protected**: needs Sean's go (sign-in, wallets, money, secrets, personal or
  production data).
- `—` means the surface has no way to do it: a gap, listed under Gaps. "agents only"
  in Page means people have no page for it, which this rule does not count.

## Account

| Action | Page | WebMCP | MCP | Connector | CLI | Protected | Gap |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Sign in / make the account | Privy sign-in window (`POST /auth/privy/session`), untested for agents | — | — | — | — | sign-in | R1 |
| Sign out | account menu Sign out (`DELETE /auth/privy/session`) | — | — | — | — | sign-in | R1 |
| Agent's own identity (whoami, check in) | agents only | `regents_agent_whoami` | — | — | `agents whoami`, `agents status` | no | R2, R3, R4 |
| Read display name and ENS name | `/account` | `regents_account` | — | — | `account show` | no | R2, R3 |
| Read wallets | `/account/wallets` | — | — | — | — | wallet | R11 |
| Read and set display name | `/account` Public Display Name; a paired agent's signed `GET` and `PATCH /api/v1/profile` | — | — | — | — | no | R11 |
| Verified connections (X, GitHub, Farcaster: start, refresh) | `/account/connections` | — | — | — | — | sign-in | R11 |

## Agents

| Action | Page | WebMCP | MCP | Connector | CLI | Protected | Gap |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Make a pairing code, choose the agent | Pair New Agent (Agents page) | — | — | — | — | no (owner only) | R5 |
| Pair with a code | agents only | — | — | — | `agents pair` | no | R2, R3, R4 |
| Open or unpair an agent, read its last actions | account menu Agents, `/account/agents` | — | — | — | — | no (owner only) | R5 |
| Set or remove an agent's picture | `/account/agents` agent window (upload) | — | — | — | — | no | R6 |

Hello cards have no row: they are not an action here. The SIWA service alone asks the
pairing read (`POST /api/agents/v1/pairing`, with its service token), and a card an
agent shows beside a signed request is checked and kept on the request, where nothing
reads it yet. A page that comes to show one says only "paired with a person on
<site>", and never greets or names anyone with its `person`, the profile code.

## Names

| Action | Page | WebMCP | MCP | Connector | CLI | Protected | Gap |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Read claimed Regent Names | `/account/names` (more on scroll) | `regents_claims` | — | — | `account claims` | no | R2, R3 |
| Check a name, see free claims left, claim a free name | `/account/names` Claim | — | — | — | — | no | R12 |

## Points

| Action | Page | WebMCP | MCP | Connector | CLI | Protected | Gap |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Read Points | `/account/points` | `account_points` | — | — | `account points` | no | R2, R3 |

## Stake

| Action | Page | WebMCP | MCP | Connector | CLI | Protected | Gap |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Read the stake (contract and own wallet) | `/stake` (with refresh) | `regents_stake_position` | — | — | `staking position` | no | R2, R3 |
| Stake REGENT (approve, stake; to yourself or another wallet) | `/stake` | — | — | — | — | money, wallet | R9 |
| Unstake REGENT | `/stake` | — | — | — | — | money, wallet | R9 |
| Claim USDC, claim REGENT, or claim and restake | `/stake` | — | — | — | — | money, wallet | R9 |

## Redeem

| Action | Page | WebMCP | MCP | Connector | CLI | Protected | Gap |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Read the redemption and owned Animata and Club passes | `/redeem` (refresh, show more), `/redeem/gallery` My passes | — | — | — | — | no | R10 |
| Redeem an Animata (approve the collection, approve 80 USDC, redeem) | `/redeem` | — | — | — | — | money, wallet | R10 |
| Claim unlocked REGENT | `/redeem` | — | — | — | — | money, wallet | R10 |

## Reading

| Action | Page | WebMCP | MCP | Connector | CLI | Protected | Gap |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Read about Regents and the docs | `/about`, `/docs` and each `/docs/<page>` | `regents_about` (`docs`, `docs-<page>`) | — | — | — (plain fetch) | no | R2, R3 |
| Read other site pages (start, privacy, terms) | `/start`, `/privacy`, `/terms` | `regents_about` | — | — | — (plain fetch, as Markdown) | no | R2, R3 |
| Read Regents Cloak | `/cloak` | — | — | — | — (plain fetch, as Markdown) | no | R2, R3, R13 |
| Read products | `/app`, `/autolaunch`, `/techtree`, `/patchbay`, `/keyfleet` | `regents_products`, `regents_product` | — | — | `products list`, `products get` | no | R2, R3 |
| Search and read Paper Pro Daily | `/paper-pro-daily`, `/paper-pro-daily/map` | `regents_research_list`, `regents_research_paper` | Same tools on connected `/mcp` | Same tools on connected `/mcp` | `research list`, `research show` (new filters in the next CLI source sync) | no | CLI release pending |
| Read topic clusters and related papers | `/paper-pro-daily/map` and `map.md` | `regents_research_map` | Same tool on connected `/mcp` | Same tool on connected `/mcp` | `research map` (site definition) | no | CLI release pending |
| Read Articles | `/articles`, `/articles/:slug` | `regents_articles_list`, `regents_article` | — | — | `articles list`, `articles show` | no | R2, R3 |
| Read literature | `/literature` | `regents_literature` | — | — | `literature list` | no | R2, R3 |
| Read a public Regent profile | `/regents/:slug` | `regents_public_profile` | — | — | `profiles show` | no | R2, R3 |
| List each Regent site's tools, SIWA help | agents only | `list_regents_webmcp_tools` and five more, `get_siwa_connection_help` | — | — | n/a (each site has its own commands) | no | R2, R3 |

## Techtree

| Action | Page | WebMCP | MCP | Connector | CLI | Protected | Gap |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Start a Skills promotion order (upload) | `/techtree/services/skills` Your Skill (upload) | `techtree_orders_create_skills_promo` | `techtree_orders_create_skills_promo` | — | `orders create-skills-promo` (source; CLI release pending) | no | R1, R3 |
| Save an adoption plan (all pilot lanes) | `/techtree/account/orders/:id` Adoption | `techtree_orders_plan_adoption` | `techtree_orders_plan_adoption` | — | `orders plan-adoption <id>` (source; CLI release pending) | no | R1, R3 |
| Report adoption (all pilot lanes) | `/techtree/account/orders/:id` Adoption | `techtree_orders_report_adoption` | `techtree_orders_report_adoption` | — | `orders report-adoption <id>` (source; CLI release pending) | no | R1, R3 |
| Read released order trace | `/techtree/account/orders/:id/trace` | `techtree_orders_trace` | `techtree_orders_trace` | — | `orders trace <id>` (source; CLI release pending) | no | R1, R3 |

## Admin

| Action | Page | WebMCP | MCP | Connector | CLI | Protected | Gap |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Publish an Article (authors, cover picture) | `/admin/articles` | — | — | — | — | production data (public post) | R14 |
| Remove an agent's picture | `/admin/pictures` | — | — | — | — | production data | R15 |
| Saved errors | `/admin/errors` | — | — | — | — | production data | R16 |

## Page check

- No captcha anywhere in the site's code. Sign-in is Privy's window; its sign-in
  methods are set in Privy's dashboard, not in the code, and nothing shows an agent
  finishing it headless with its own wallet (R1).
- Every wallet button goes through Privy's wallet approval screen, which has words and
  buttons; unproven headless for an agent-owned wallet (R1). Each press asks the wallet
  onto Base first.
- Verified connections hand off to X, GitHub or Farcaster sign-in through Privy. Those
  are other companies' pages and may show their own human checks (R11).
- The home page's datascape is a drawn picture flown by pointing, but nothing needs
  it: the glass panel over it holds every link and action, and without scripts or
  WebGPU the server's still picture shows with the panel open.
- The pairing box chooses agents by their pictures, but each choice carries the agent's
  name. Redeem's Animata tiles hide the art from screen readers and carry the type and
  token number in words.
- Unpairing an agent asks in the site's own window, worded by the action, with
  worded buttons headless Chromium can press. Claiming a name and publishing are
  worded buttons.

## Gaps

- **R1. An agent can't own an account yet.** Sign-in is Privy in a browser only, and
  every signed agent read needs pairing to a person ("This agent has no current
  pairing"). Plan: the Privy account whose login wallet is the agent's SIWA wallet is
  the agent's own account, and a request signed by that wallet acts as its owner, as in
  ash-template's G1. Protected (sign-in): waits for Sean's go. Owner: agent-access lane.
- **R2. Hosted MCP was missing in October.** regents.sh has no `/mcp` route or plug, and none of the shared
  MCP libraries is in `platform/mix.exs`. Plan: mount the shared `/mcp` that ash-template
  and Keyfleet use and serve the manifest's 22 tools through it. Not protected for the
  reads; any signed tool keeps its own rule. Owner: agent-access lane.
- **R3. Claude connector was missing in October.** There are no OAuth routes and no connector tools. Plan:
  the shared connector with OAuth sign-in from ash-template, serving the same tools as
  R2. Protected (sign-in: OAuth approval). Owner: agent-access lane.
- **R4. Pairing and check-in have no WebMCP tool.** `agents pair` and `agents status`
  exist in the CLI; the page tools offer only `regents_agent_whoami`. Plan: signed
  `regents_agent_pair` and `regents_agent_status` tools on the existing
  `/api/agents/v1/pair` and `/me` routes. Not protected. Owner: agent-access lane.
- **R5. Owner-only agent controls are page-only.** Making a pairing code, choosing the
  agent, opening and unpairing an agent and reading its last actions run only in the
  account menu and on `/account`. They stay out of reach of a paired helper agent and
  open only to the owner from R1. Not protected (owner only).
- **R6. Agent pictures are page-only.** The person uploads or removes an agent's
  picture in its window on `/account`; the agent has no route to set its own (the shared agents
  router serves only pair, me, whoami and the SIWA service's pairing read). Plan: a signed picture route, tools and
  `agents picture set` and `agents picture remove` commands. Not protected.
- **R7. Closed.** Credits are gone (12 Nov 2026), and agent spending limits with them.
- **R8. Closed.** Credits are gone (12 Nov 2026); there is nothing to buy.
- **R9. Staking is page-only.** Stake, unstake, claim USDC, claim REGENT and claim and
  restake run only from `/stake` with the browser's Privy wallet.
  `Regents.Stake.Steps.steps/3` already takes the signer's address, so the site can
  build the same steps for an agent's own key. Plan: a signed steps route, `staking
  stake`, `unstake` and `claim` commands and matching WebMCP tools. Protected (money,
  wallet).
- **R10. Redeem is page-only, reads included.** The redemption figures and the Animata
  and Club passes a wallet holds have no agent read, and redeeming and claiming run
  only from `/redeem`. `Regents.Redeem.Steps.steps/1` names no sender, so any key
  can sign its steps. Plan: a signed read, a steps route, `redeem` commands and tools.
  Protected (money, wallet) for the steps; the read is not.
- **R11. Account settings are page-only.** Linked wallets are not in
  `regents_account` and verified connections need the Privy session. The display name is
  saved on `/account` with the person's session, and a paired agent reads and sets it with a
  signed request to `GET` and `PATCH /api/v1/profile` (14 Nov,
  `RegentsWeb.Account.ProfileOwner`); no command or browser tool calls it yet. Plan: owner
  reads in `account show`, after R1. Protected (sign-in, wallet).
- **R12. Name claims are page-only.** Checking a name, seeing free claims left and
  claiming a free Regent Name run only on `/account/names`; agents can only read the claims
  made. Plan: a signed route, `regents_name_check` and `regents_name_claim` tools and
  `names check` and `names claim` commands. Not protected (free, no wallet step).
- **R13. `regents_about` does not read Cloak.** `regents_about` reads, as Markdown:
  `/about`, `/docs` and each docs page (`docs-limits` and so on), `/start`, `/privacy`
  and `/terms`. `/cloak` answers as Markdown since 20 Nov, but no browser tool reads it.
  Plan: `regents_about` reads it. Not protected.
- **R14. Publishing Articles is page-only.** `/admin/articles` is for article admins in a
  browser. An admin agent needs the same through the five surfaces. Protected
  (production data, public post); after R1.
- **R15. Removing an agent's picture is page-only.** It runs only on `/admin/pictures`,
  for the site's admins. Protected (production data); after R1.
- **R16. Saved errors are page-only.** `/admin/errors` is for the site's admins in a
  browser. An admin agent needs the same read. Protected (production data); after R1.
- **R17. Closed 5 Dec 2026 (extended across all six pilot lanes 6 Dec 2026).** Paired SIWA agents start Skills promotion orders, read released traces, and save or
  report adoption across all six managed pilot lanes (`skills`, `evals`, `environments`, `models`, `forecasting`, `model_climb`) — including optional `adoption_failure_cost` and `adoption_blocker` fields plus `ADOPTION.md` and `skill_patch` (`SKILL.md.patch`) inspection — on the same `Regents.Techtree.Factory` actions as the browser
  (`open_skills_promo`, `get_released_trace`, `plan_adoption`, `report_adoption`) via
  `POST /api/v1/techtree/account/orders/skills-promo`,
  `GET /api/v1/techtree/account/orders/{id}/trace`,
  `POST /api/v1/techtree/account/orders/{id}/adoption-plan` and
  `POST /api/v1/techtree/account/orders/{id}/adoption-report`, WebMCP and hosted `/mcp`
  tools `techtree_orders_create_skills_promo`, `techtree_orders_trace`, `techtree_orders_plan_adoption` and
  `techtree_orders_report_adoption`, and `cli/techtree/commands.json` commands (`regents-cli`
  package release and R1/R3 remain separate).
