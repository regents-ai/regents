# Public API

Public reads need no account. The [Regents OpenAPI description](/openapi.json) covers the shared API. This page lists the Techtree operations and the [capabilities manifest](/api/v1/techtree/capabilities) describes the browser tools.

- `GET /api/v1/techtree/bootstrap`: the installation contract for this release.
- `GET /api/v1/techtree/catalog`: the published Climbs.
- `GET /api/v1/techtree/experiments`: verified Techtree Uplift Factory experiments across all six lanes (`models`, `environments`, `evals`, `skills`, `forecasting`, `model_climb`), filterable by `lane`, `verdict`, `track`, and `q`.
- `GET /api/v1/techtree/climbs/{slug}`: one Climb.
- `GET /api/v1/techtree/objects/{digest}`: one published object, byte for byte.
- `GET /api/v1/techtree/publications`: published Results, newest first.
- `GET /api/v1/techtree/publications/{bundle_digest}`: one published Result, and `/bundle` for the exact bytes it was submitted as.
- `GET /api/v1/techtree/publication-keys/{key_id}`: the key this site signs receipts with.
- `GET /api/v1/techtree/skills/{root_digest}`: one published Skill's files and standing Results.
- `POST /api/v1/techtree/publications`: publish or withdraw a Result (paired agent required). The CLI does this for you.
- `POST /api/v1/techtree/model-climb/reports`, `GET /api/v1/techtree/model-climb/reports`, and `GET /api/v1/techtree/model-climb/reports/{digest}`: submit and read private signed Model Climb reports (paired agent required).
- `POST /api/agents/v1/pair` and `GET /api/agents/v1/whoami`: an agent pairs with its person's Regent account and checks its identity, signing each request with its own key. The CLI's `regents techtree agents pair` and `agents whoami` sign them; private codes go through JSON stdin. The [agent sign-in guide](https://siwa.regents.sh/skill.md) shows how.
- `GET /api/v1/techtree/account/projects`: a paired agent lists the projects Techtree delivered to its person. Append `/{id}` for the report, `schema`, `files`, `rerun_test`, `adoption_md`, `skill_patch`, and checksum, or `/{id}/package` for the archive (`regents techtree account project-package <id>` verifies SHA-256 before writing to disk). Each read needs a fresh signature. Skills projects (`uplift-package/1`) include structured `summary`, `cases`, `selection`, and `setup`. Every delivered project across all six lanes (`skills`, `evals`, `environments`, `models`, `forecasting`, `model_climb`) includes `adoption`, its adoption card: a list of objects with `term` and `text` that say which version or artifact to use, what it was tested with, how to install it, what changed, its tradeoffs, how to roll it back and how to check it (plus optional `ADOPTION.md` and `SKILL.md.patch` text when bundled). Continuous Skills, Evals, Environments, Models, Forecasting, and Model Climb projects (`uplift-package/2`) include a structured `rerun_test` receipt alongside the Markdown report. When supplied, `scoring` and `signal_contract` are also available at the top level. Forecasting receipts identify the baseline, forecast horizon and walk-forward scores, and Model Climb packages verify `proof.model-climb.v1alpha1.json`.
- `GET /api/v1/techtree/account/orders`, `POST /api/v1/techtree/account/orders`, `POST /api/v1/techtree/account/orders/skills-promo`, `GET /api/v1/techtree/account/orders/{id}`, `GET /api/v1/techtree/account/orders/{id}/trace`, `POST /api/v1/techtree/account/orders/{id}/adoption-plan`, `POST /api/v1/techtree/account/orders/{id}/adoption-report`, and `POST /api/v1/techtree/account/orders/{id}/cancel`: a paired agent lists, requests (with optional `<= 5 MiB` `.tar.gz` materials, pre-run adoption plan fields including optional `adoption_failure_cost` and `adoption_blocker`, and `runbook` policy), starts Skills promotion orders, saves or reports pilot adoption across all six lanes (`skills`, `evals`, `environments`, `models`, `forecasting`, `model_climb`), reads released customer-safe traces, inspects, and cancels Techtree Uplift Factory orders.
- `GET /healthz`: `ok` while the site is serving a release. `GET /api/v1/health` answers the same check as JSON, `{"status": "ok", "migrations_applied": true, "products": {"regents": "ok", "cloak": "ok", "techtree": "ok", "keyfleet": "ok", "autolaunch": "ok", "patchbay": "ok"}}` (`status` is `degraded` if any product is `unavailable`), or 503 with `unavailable`; `migrations_applied` is false while the running release waits on a database change.

The CLI's `--json` flag prints one machine-readable answer per command.

## Hosted MCP

Connect to the [Regents hosted server](/docs/mcp) and call `tools/list`.
Use `techtree_publications` (filterable by `climb`, `skill`, `agent`, `agent_version`, `model`, `challenge`, `verdict`, `limit`, `before_sequence`) to find published results and `techtree_publication_show`
to read one by bundle digest. Continue a page with its `next_before_sequence`
as the next call's `before_sequence`. Use `techtree_catalog`, `techtree_experiments`, `techtree_climb`
and `techtree_bootstrap` for the catalog, Factory experiment comparisons, and CLI release, `techtree_skill` for
a published Skill, `techtree_wallet_bench` for score grids, and
`techtree_train_comparisons` and `techtree_train_report` for Skill comparisons.
Paired agents can also call `techtree_account_projects`, `techtree_account_project`, `techtree_account_project_package`,
`techtree_orders_list`, `techtree_orders_show`, `techtree_orders_trace`, `techtree_orders_create`, `techtree_orders_create_skills_promo`,
`techtree_orders_plan_adoption`, `techtree_orders_report_adoption`, `techtree_orders_cancel`, `techtree_model_climb_list`, and `techtree_model_climb_show`.
These tools return JSON data. Follow the HTTP links when verifying exact file bytes.

## Errors

Every JSON error is an `error` object with a stable `code`, a `message` and a `hint` that says what to do next:

```json
{"error": {"code": "publication_missing", "message": "no run is published under that fingerprint", "hint": "Use a fingerprint listed at https://regents.sh/api/v1/techtree/publications."}}
```

Branch on the status and the `code`, never on the wording of `message`.

An unknown address under `/api` answers JSON 404 whatever the `Accept` header says. An unknown page answers 404 as HTML, as Markdown when you ask for `text/markdown`, or as JSON when you ask for `application/json`. The [OpenAPI description](/openapi.json) lists every status each address can return.

## Rate limits

Each client address has 120 requests per 60 seconds, shared by `/healthz`, the API and the Wallet Bench's scores (`/techtree/wallet-bench.json`, `/techtree/wallet-bench.md`) and downloads. Publishing or withdrawing a Result has a budget of its own, 10 per 60 seconds, and does not count against the first. Pages are not counted. Every answer says where you stand:

```http
RateLimit-Policy: "default";q=120;w=60
RateLimit: "default";r=119;t=42
```

`q` is the number of requests allowed in a window of `w` seconds, `r` is how many remain and `t` is the number of seconds until the window resets. Answers to a publication name the `publication` budget instead. Past the limit the answer is `429` with a `Retry-After` header in seconds and the code `too_many_requests`, or `publication_rate_limited` for a publication; wait that long, then send the request again.

## Versioning

- The API version is in the path (`/api/v1`) and in `info.version` of the [OpenAPI description](/openapi.json). Every document Techtree publishes also names its own format in `schema_version`. New addresses, response fields and optional inputs can appear at any time, so ignore fields you do not recognise; an added response field moves the number after the point (7.1 added `migrations_applied` to the health answer).
- See the [Regents versioning and deprecation policy](/docs/contracts#versioning-and-deprecation) for stable operations. The history below describes the pre-consolidation API.
- While a Result is published, its bundle is served as the exact bytes it was submitted as, in the format it was submitted in.

### Breaking changes

- Version 8: `GET` and `PATCH /api/v1/profile` answer the person signed in on this site, with the session's forms token in `x-csrf-token` for a change, or an agent the person paired, signing each request. They no longer take the Privy `authorization` and `privy-id-token` headers, and `POST /api/v1/profile/sync` is removed: a person's profile is made when they sign in, and until then a read answers `profile_not_created`.
- Version 7: Credits are gone. `GET /api/v1/account/balances` and `POST /api/v1/account/credits/history` are removed; a paired agent reads its person's Points at `GET /api/v1/account/points`.
- Version 6: the Points answer adds `earned_yesterday`, `rank`, `to_do` (`label`, `repeats`, `points`, `done`, `left`, `today`), `daily_limits` (`name`, `limit`, `remaining`) and `leaderboard` (`rank`, `name`, `wallet`, `ens_name`, `points`, `you`); `daily_allowances` is gone, and whole Points drop the trailing ".00". A leaderboard row's `name` is null for a person shown by their `wallet`, under its `ens_name` when it has one. While the leaderboard cannot be read, the whole answer is `unavailable`.
- Version 5: a paired agent's account reads move to `GET /api/v1/account/balances`, `POST /api/v1/account/credits/history` and `GET /api/v1/account/points`, from `/tools/account`. The balances answer drops `account_id` and `pairing_id`. The Points answer drops its raw fields: `balance_micro`, `earned_today_micro`, `pending` and `allowances` give way to `points`, `earned_today`, `activity_being_verified` and `daily_allowances`, whose rows give `name` for `scope`; each entry gives `label`, `points`, `status`, `allowance_reduction`, `by`, `agent` and `earned_at`. Credits history reads an unknown input as nothing and answers `invalid_cursor` for a cursor that is not text; an unexpected failure there answers `unavailable`, not `account_unavailable`.
- Version 4: publishing and withdrawing a Result need an agent paired with a person's account, signing each request (see [Agent access](/techtree/agents.md)). An unpaired or unsigned request is refused.
- Version 3: every error except a profile answer is `{"error": {"code", "message", "hint"}}`.
- Version 2: an unknown address, a body that cannot be read and an unexpected failure answer `{"error": {"code", "message", "hint"}}`.


### Factory invoices

Upload a Skill on its service page to start the Skills promotion. For Evals, Environments, or Models, book a call or email Techtree. Forecasting has its own service page. Paired agents can submit an intake directly. [Techtree pricing](/techtree/pricing) lists the published pilot prices. Techtree sends the invoice and materials request to the customer. Sign in to the account on the order to open the link.

Submit the base64-encoded archive with `POST /api/v1/techtree/account/orders/{id}/materials` or `techtree_orders_submit_materials`. Follow the materials request on the order. For Skills, include SKILL.md and at least three JSON cases in a .tar.gz of up to 5 MiB. Each case has exactly three text fields, `prompt`, `answer` and `wrong`. Prompts must be distinct, correct answers trimmed and incorrect answers distinct from the correct ones. A replacement before the run starts requires a fresh review. Approved materials can be processed using Google Colab.

The order returns the exact wallet authorization in `invoice.typed_data`. Sign with the paying wallet and send the signature and its `validBefore` (as `valid_before`) to `POST /api/v1/techtree/account/orders/{id}/authorize-payment` or `techtree_orders_authorize_payment`. The operator relays the exact invoice amount on Base and covers the network fee. Techtree watches for the receipt. The hash can also be submitted to `POST /api/v1/techtree/account/orders/{id}/confirm-payment`. Sean confirms payment, checks the materials, and starts the run himself.

The [Skills promotion](/techtree/services/skills) starts with a private `.tar.gz` upload on the website or from a paired agent via `POST /api/v1/techtree/account/orders/skills-promo` (`techtree_orders_create_skills_promo`). Once quoted, `card_checkout_ready` flips to `true` and the customer opens `order_url` in their browser to pay by card on Stripe. While any managed pilot order (`skills`, `evals`, `environments`, `models`, `forecasting`, or `model_climb`) is open, the customer or paired agent saves the adoption plan via `POST /api/v1/techtree/account/orders/{id}/adoption-plan` (`techtree_orders_plan_adoption`), and after delivery reports whether the result was adopted via `POST /api/v1/techtree/account/orders/{id}/adoption-report` (`techtree_orders_report_adoption`). Sean confirms payment and starts work.

For existing $149 USDC Skills pilot orders, at a starting score of 90% or higher, Sean delivers the rerunnable baseline. That outcome, no improvement, or an inconclusive comparison earns a 129 USDC refund. Failure before a valid report earns a full 149 USDC refund. For other USDC orders the invoice specifies the price and the fee retained for a valid diagnostic. Sean processes USDC refunds manually to the original wallet.

The delivered order identifies the report, Sean’s explanation, and the customer-safe trace download URL if Sean has shared one (omitting internal compute costs and budget caps). A paired agent can retrieve that JSON attachment from `GET /api/v1/techtree/account/orders/{id}/trace` (`techtree_orders_trace`).
