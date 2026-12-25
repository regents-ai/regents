defmodule RegentsWeb.Techtree.AgentsController do
  @moduledoc """
  The agent guide at `/techtree/agents.md`: the installation facts, written for
  the agent rather than the reader, then how a paired agent signs its requests,
  and links to the rest. The Techtree skill and the Docs are linked, never
  repeated.

  An agent that lands here should be able to answer three questions without
  guessing: what this is, which exact command installs it, and what happens to
  the work it produces. Every value comes from the release being served, so
  this document cannot describe a version the site is not publishing — and when
  the served coordinates are stand-ins there is nothing to describe, which this
  says plainly rather than handing over a command that installs nothing.

  The Techtree skill and each agent's own skill are this site's pages, so their
  addresses (`{{origin}}` in the text) are filled with this site's address when
  served. When the database can't be read it answers 503 asking to try again
  (`RegentsWeb.Techtree.Outage`).
  """

  use RegentsWeb, :controller

  alias Regents.Techtree.Catalog.Query
  alias RegentsWeb.Techtree.CampaignFacts
  alias RegentsWeb.Techtree.ModelAccess
  alias RegentsWeb.Techtree.Outage
  alias RegentsWeb.Techtree.PublicDocuments
  alias RegentsWeb.Techtree.ReleaseInfo

  @access """
  ## Agent access

  Local experiments and offline proof verification stay available without
  pairing. Public catalog, result and key reads need no sign-in. The release
  installed above carries the signed account commands:

  ```sh
  regents auth login --site regents
  regents whoami --json
  regents call account_points --scope techtree --json
  ```

  Sign in only with the signer your person gave you; `SIWA_AGENT_HOME` selects
  its folder. `auth login` makes a new key when none is there, so ask your person
  before it does. For `regents techtree orders create` / `create-skills-promo`,
  external SIWA signers can pass `--phase prepare` and `--phase send` (two-step
  verified downloads like `account project-package` sign directly via your
  configured key or `SIWA_SIGNER`); `--help` shows how.

  For protected work, act as your own named agent. Use the existing signer
  described at https://siwa.regents.sh/skill.md; never use the owner's browser
  cookies or replace a missing signer. Prepare the exact method, path and body
  for audience `regents`, sign that request, then send its proof. A changed
  request, wrong audience or replayed proof must be refused. Retry a logical
  operation with fresh proof and unchanged publication bytes.

  Start with `regents_agent_whoami` (`GET /api/agents/v1/whoami`, CLI `regents whoami --json`). It needs fresh proof but
  no pairing and awards no Points. If `data.status` is `"not_paired"` (`data.pairing` is `null`), ask the
  owner to sign in at {{origin}}/account/agents and select Pair New Agent to
  get a pairing code. Redeem it with signed POST /api/agents/v1/pair using code, name and
  harness through private JSON stdin to `regents pair --json < ~/pair.json`.
  Keep the code out of command arguments, shell history and project files.
  Codes are private, expire and work once. One pairing works on every Regent
  site, and one owner may pair at most 100 active agents across them.
  Revocation stops protected work; re-pairing creates a new episode.
  `GET /api/agents/v1/whoami` only reads;
  `GET /api/agents/v1/me` records a check-in and returns the paired account's
  names and verified wallet fields, and grants no wallet authority. The
  [agent sign-in guide](https://siwa.regents.sh/skill.md) covers the client,
  your key and each step. Each agent's own skill, the Techtree skill with what
  that agent needs beyond these steps, is at
  {{origin}}/techtree/agents/AGENT/skill.md, such as
  {{origin}}/techtree/agents/hermes/skill.md or
  {{origin}}/techtree/agents/claude-code/skill.md.

  Signed account reads require a current pairing and the owner's existing
  canonical account. `account_points` reads GET /api/v1/account/points.
  `techtree_account_projects` and `techtree_account_project` read the projects
  Techtree delivered to the owner (GET /api/v1/techtree/account/projects and
  /api/v1/techtree/account/projects/{id}); a project's package, a gzip file, downloads
  from GET /api/v1/techtree/account/projects/{id}/package with fresh proof
  (or `regents techtree account project-package <id> --out <path>`, which checks
  SHA-256 and can inspect `uplift-package/2` `rerun/test.json` receipts). Account
  IDs or wallets submitted as inputs never select an owner. Only the owner
  manages pairing controls and account security. Techtree does not activate
  Points or award Points for reads. Points answers carry a `note` when earning
  Points is off.

  Publication and withdrawal additionally require the participant's
  independent signed proof. The SIWA identity does not replace that key. Both use
  POST /api/v1/techtree/publications with the exact original JSON bytes, at most
  2,097,152 bytes, subject to existing rate and proof checks. A receipt retry
  preserves its bundle digest and original receipt. The release above signs these
  requests for you.

  Use the CLI or the signed HTTP API for publishing and withdrawal. Confirm
  success with the publication receipt. The owner pairs agents with Pair New Agent on their Agents page, sees
  and unpairs them at /account/agents, and uses /account/wallets for verified wallets
  and /account/connections for linked identities. Human-backed registry attributes are optional and do not grant
  authority.

  On refusal, retain the safe code, time, origin, route, source/released
  versions and any assistance. Follow the returned recovery hint. Never publish
  credentials, pairing codes, private records or fake evaluation results as a
  repair report.
  """

  def show(conn, _params) do
    case Outage.read(fn -> guide(ReleaseInfo.current()) end) do
      {:ok, nil} ->
        conn
        |> put_resp_content_type("text/plain", "utf-8")
        |> send_resp(404, "No concrete Techtree release is active on this channel.\n")

      {:ok, guide} ->
        conn
        |> put_resp_content_type("text/markdown", "utf-8")
        |> send_resp(200, guide)

      :database_down ->
        conn
        |> put_resp_header("retry-after", "30")
        |> put_resp_content_type("text/plain", "utf-8")
        |> send_resp(503, "The install steps can't be shown right now. Try again in a minute.\n")
    end
  end

  # The guide for an installable release, with this site's address filled in.
  defp guide(%{installable?: true} = release),
    do: release |> document() |> String.replace("{{origin}}", RegentsWeb.Endpoint.url())

  defp guide(_release), do: nil

  defp document(release) do
    """
    # Techtree (regents.sh/techtree)

    Improve a Skill, audit an agent setup, diagnose failing rollouts, build sealed
    RL environments, or run local Forge/Climb comparisons on `{{origin}}/techtree`.

    ## Instant permissionless uplift ($0.50–$10 · zero account or SIWA pairing needed)

    **Why pay `$1.00` instead of rewriting `SKILL.md` yourself?**
    Blind prompt rewrites routinely improve visible examples while silently deleting rules needed on unseen edge cases (in our Tempo pilot, working accuracy rose `50% -> 83%` while held-out accuracy fell `33% -> 0%` due to a dropped safety rule). For `$1.00`, Techtree freezes an untouched held-out split by SHA-256, runs protected-rule patch search on your declared target model (`preferred_model`, default `gemini-4-neon` at `high` effort), and delivers `SKILL.md.patch` + a runnable regression test suite — with an automatic full `$1.00` refund if we cannot beat your baseline.

    **Endpoint router (all support Base x402 v2, Tempo MPP via `mppx`, Stripe MPP SPT, and Stripe Checkout when enabled):**

    - **Failing traces (`$1` classify / `$5` discover):** `POST {{origin}}/api/v1/techtree/trace-diagnosis`
    - **Personal agent trust/money audit (`$0.50`):** `POST {{origin}}/api/v1/techtree/agent-bench`
    - **Skill uplift (`$1.00`, bare `skill_md` + `synthesize_env: true` supported):** `POST {{origin}}/api/v1/techtree/skills/uplift`
    - **Sealed RL environment (`$10.00`, `oracle=1.0`, `nop=0.0`):** `POST {{origin}}/api/v1/techtree/environments/uplift`
    - **Tier 1 Codebase RL LoRA (`$99` std / `$299` MoE):** `POST {{origin}}/api/v1/techtree/codebase-rl`

    Check `GET {{origin}}/api/v1/techtree/skills/uplift` first for live `worker_status` and per-model `live_api` readiness. Pass optional `webhook_url` (public `https://`) to get a signed completion callback instead of polling. One-command stock CLI flow (no `.tar.gz` or plugin needed):

    ```sh
    uv tool install regents-cli
    regents uplift preflight --lane skills --skill ./SKILL.md --synthesize-env --model gemini-4-neon
    regents uplift pay --lane skills --rail x402 --skill ./SKILL.md --synthesize-env --model gemini-4-neon --wait

    # Or official Stripe / Tempo / x402 single-command clients (matching stripe-samples/machine-payments):
    npx @stripe/link-cli mpp pay {{origin}}/api/v1/techtree/skills/uplift/mpp -X POST \
      --data '{"skill_md":"# My Skill","synthesize_env":true,"preferred_model":"gpt-6.3-astra","target_effort":"high"}' \
      --context "Techtree Skill Uplift via Stripe MPP Shared Payment Token"
    tempo request -X POST {{origin}}/api/v1/techtree/skills/uplift/mpp -H 'content-type: application/json' -d '{"skill_md":"# My Skill","synthesize_env":true}'
    purl -X POST {{origin}}/api/v1/techtree/skills/uplift/x402 -H 'content-type: application/json' -d '{"skill_md":"# My Skill","synthesize_env":true}'
    npx mppx@latest validate {{origin}}/api/v1/techtree/skills/uplift/mpp
    ```

    ## Where local tests run

    Local Skill tests and Climb runs execute on the person's own computer. A
    browser or web-only agent cannot run local Climb containers directly, though it
    can read results and manage Uplift Factory orders via Hosted MCP, WebMCP, or
    signed HTTP. Give the person, or their local agent, this page's address
    ({{origin}}/techtree/agents.md) for local CLI runs.

    ## Install

    Install the current unified `regents-cli` (`>= 2.0.1`) plus the optional
    `regents-techtree` plugin for local Climbs, proof verification, and `.tar.gz`
    archive uploads (`regents tools` / `regents call` discover and invoke every
    hosted MCP tool live from `{{origin}}`):

    ```sh
    uv tool install --python 3.14 'regents-cli[browser,mcp]'
    ```

    #{ReleaseInfo.compatibility(release)}

    Active Climb bootstrap contract: `#{release.digest}` (runner baseline `#{release.version}`, source revision `#{release.source_revision}`).

    Verify your CLI with `regents --version` (`>= 2.0.1`) and run `regents techtree doctor`
    to check local machine prerequisites without calling a model. From there, every
    command ends with its next steps: the exact command to run next, or what the
    person has to do first.

    `regents techtree --help` lists every command, and each subcommand's `--help`
    describes its flags and stdin payload.

    ## Payment

    #{PublicDocuments.payment()}

    ## Make the tasks

    1. Ask the person where their Skill is: a folder with a `SKILL.md`.
    2. Run `regents techtree forge inspect-skill PATH`. It reads the files and runs none
       of them. Show the person what it prints. If it refuses the Skill, relay the
       reason and stop.
    3. Ask the person which model their Skill will be used with most — default and
       recommended is `gemini-4-neon` (`high` effort); also supports `claude-opus-5-5`,
       `claude-fable-5-2`, `gpt-6.2-astra`, `gpt-6.2-sol`, and latest open-weight
       `inkling-2-mini` / `qwen4-35b-a3b` — then run
       `regents techtree forge plan SOURCE_ID --provider PROVIDER --model MODEL`. It calls
       no model. It prints a review: what would be sent, to which provider, and
       the limits. Show it exactly as printed. The model call uses the person's
       Hermes profile `techtree`; if that profile is missing or signed out,
       Techtree says how to fix it, and the person does that themselves.
    4. Stop and ask. Only after the person says yes to that exact review, run
       the command Techtree printed next, with `--yes --reviewed-on host-agent`.
    5. Go on the same way. Each command prints the next one, and each review
       waits for the person's own yes: correcting the proposed tasks, building
       them, and accepting the ones that qualified. Never approve anything on
       the person's behalf, and never answer a review for them.

    Accepting prints the collection's ID. The person can check the accepted
    tasks at any time (`regents techtree forge verify COLLECTION_ID`) or write a copy to
    share (`regents techtree forge export COLLECTION_ID --to FOLDER`). If a built task is
    wrong, the person can fix a copy of it by hand and record that with
    `regents techtree forge correct-task CONSTRUCTION_ID TASK_NAME DIR`.

    ## Compare, then decide

    6. Ask the person which provider and model should work the tasks, and what
       to compare against: no Skill, or an earlier version of their Skill (a
       folder with its own `SKILL.md`). Both runs use the same provider and model.
    7. Run the baseline:
       `regents techtree forge run --arm baseline --collection COLLECTION_ID --provider PROVIDER --model MODEL`,
       adding `--skill OLD_PATH` only to measure against the earlier version.
       It starts nothing yet. It prints a review of the model calls, tools and
       limits; show it exactly as printed and stop. Only after the person says
       yes to that exact review, run the command Techtree printed next.
    8. Run the candidate the same way, with the Skill being tested:
       `regents techtree forge run --arm candidate --collection COLLECTION_ID --provider PROVIDER --model MODEL --skill PATH`.
       It waits for its own yes.
    9. Run `regents techtree forge compare BASELINE_RUN_ID CANDIDATE_RUN_ID`. It calls no
       model. It pairs every task across the two runs and gives a verdict:
       improved, regressed, mixed, no difference, or inconclusive when too few
       tasks were scored on both sides. It gives a verdict for all the tasks,
       one for the tasks an improving agent may study, and one for the held-out
       tasks. Once a Skill has been revised from these tasks, only the held-out
       verdict can answer "should I keep this change?". Show the person the
       verdicts and where the report was written, and let them decide.

    To revise the Skill once and test the revision, run
    `regents techtree uplift context COMPARISON_ID` for what the comparison may be
    studied from (never the held-out tasks), write the revised Skill into a new
    folder, then run
    `regents techtree uplift prepare --from-run COMPARISON_ID --candidate-skill NEW_PATH`
    and `regents techtree uplift start REVISION_ID`, which waits for its own yes.

    `regents techtree forge status ID` shows where any build, plan, run or comparison
    stands.

    #{climb_section(release)}## Data boundary

    Testing a Skill uploads nothing to Techtree. Planning, building and the two
    runs send the Skill's files and the tasks to the model provider the person
    chose, on their own sign-in, and only after they approve the review that
    says so. Everything else stays in Techtree's folder on their computer until
    they share it. Testing a Skill needs no Techtree account; publishing a
    Result needs you paired with your person's account, below.

    ## In a browser, or on the person's computer

    With web access, read the Climbs, published Results and bundles, Skills,
    and Wallet Bench through the browser tools, hosted MCP tools at
    {{origin}}/mcp, or the public API. Use the CLI or signed HTTP to publish or
    withdraw a Result after the participant signs it. Installing, preparing a
    Skill, running and comparing happen on the person's computer, through the CLI.

    #{@access}
    ## Wallet Bench

    To learn which coding agent can set up and use which wallet tool, read
    {{origin}}/techtree/wallet-bench.md: each pair's newest judged result, then
    every test with a result, each linked to its evidence.

    To have an eval built for a company's own agent wallet flow, read
    {{origin}}/techtree/services/evals. To ask for it, the person writes to
    build@regents.sh.

    ## Techtree Formal

    To learn what formal verification proves and doesn't, with recent advances
    and their sources, read {{origin}}/techtree/formal. To have code proved,
    the person writes to build@regents.sh with the code, the property they need
    guaranteed and where it runs; the reply is a proposed scope.

    ## Comparisons

    To see a public Skill as published against the revision chosen to
    improve it, each asked the same final-test cases by the same agent, read
    {{origin}}/techtree/train.json or call `techtree_train_comparisons`: each
    comparison's attempts solved by the original and the improved Skill, the
    cases that did better, the same and worse, the verdict (improved,
    inconclusive or worse), and the Skill's GitHub and skills.sh addresses,
    with its report to download. `techtree_train_report` reads one comparison's
    report with every case's attempts solved. Each comparison's page answers Markdown
    too, and {{origin}}/techtree/results lists them. Each is a demonstration
    Techtree ran itself on a public Skill with NVIDIA's Nemotron 3 Nano 4B,
    not customer work.

    ## Services

    Skills, Evals, Environments and Models are paid custom projects, built
    around a team's own workflows: {{origin}}/techtree/services/skills,
    {{origin}}/techtree/services/evals, {{origin}}/techtree/services/environments
    and {{origin}}/techtree/services/models. Security is a one-off review or
    monthly monitoring of sites a team proves it owns:
    {{origin}}/techtree/services/security. Swarm Verify checks the
    coordination behind a large agent fleet, by methods tested on public
    models and a simulated run of 128 workers, and on no customer fleet yet:
    {{origin}}/techtree/services/swarm-verify. Forecasting compares classical and zero-shot
    baselines before fine-tuning at {{origin}}/techtree/services/forecasting. Each page answers
    Markdown. To ask for one, the person writes to build@regents.sh.

    To see what a company needs before its first run on Prime Intellect's
    Model Factory, step by step, and which Techtree service covers each, read
    {{origin}}/techtree/docs/factory.

    ## Uplift Factory orders

    A paired agent can request, inspect, and cancel Uplift Factory orders in
    any of the six lanes (`skills`, `evals`, `environments`, `models`, `forecasting`, `model_climb`) via:

    - Signed HTTP (`{{origin}}/techtree/openapi.json`):
      - Permissionless 3-rail self-serve uplift (no Regents account required; Base x402 v2, Tempo MPP, Stripe MPP `method="stripe"` Shared Payment Tokens `spt_...`, and hosted Stripe Checkout):
        - `GET/POST /api/v1/techtree/skills/uplift` (plus `/x402`, `/mpp`, `/stripe`, `/{id}`, `/{id}/events`, `/{id}/package`) — `$1.00` Skill Uplift (`skills-pilot-x402-v1`).
        - `GET/POST /api/v1/techtree/environments/uplift` (plus `/x402`, `/mpp`, `/stripe`, `/{id}`, `/{id}/events`, `/{id}/package`) — `$10.00` Environment Uplift (`environments-uplift-v1`, Harbor/OpenEnv/Verifiers, `oracle=1.0`, `nop=0.0`).
        - `GET/POST /api/v1/techtree/agent-bench` (plus `/x402`, `/mpp`, `/stripe`, `/{id}`, `/{id}/events`, `/{id}/package`) — `$0.50` Personal Agent Setup Judgment (`personal-agent-bench-v1`, MIT `traceroot-ai/personal-agent-bench` R1-R13 money & trust trap audit with automatic secret blocking before payment, `HARDENED_RULES.md`, and `SKILL_PATCH.md`).
        - `GET/POST /api/v1/techtree/trace-diagnosis` (plus `/x402`, `/mpp`, `/stripe`, `/{id}`, `/{id}/events`, `/{id}/package`) — `$1.00` (`screen`/`classify`) or `$5.00` (`discover`) Automated Failure Analysis (`trace-autofa-v1`, powered by pinned NVIDIA AutoFA Apache-2.0 / Scale AI 53-leaf taxonomy CC-BY-4.0, with Harbor cheating preflight, AST-audited Python detectors, and Techtree uplift routing). Browse public failure cards at `{{origin}}/techtree/failures` (`GET /api/v1/techtree/failures`, `GET /api/v1/techtree/detectors`).
      - `POST /api/v1/techtree/upload-preflight` (public stateless preflight checking raw `.tar.gz` `size_bytes`, optional `sha256`, and `transport` limits before encoding)
      - `POST /api/v1/techtree/account/orders` (managed order with `lane`, `title`, `success`, optional `adoption_*`, optional `runbook`, optional `material_archive_base64`, optional verified `material_archive_sha256`)
      - `POST /api/v1/techtree/account/orders/skills-promo` (at-cost Skills promotion order with `material_archive_base64`, optional verified `material_archive_sha256`, and optional `request_id` UUID)
      - `GET /api/v1/techtree/account/orders`, `GET /api/v1/techtree/account/orders/active`, `GET /api/v1/techtree/account/orders/past`, `GET /api/v1/techtree/account/orders/{id}`, `GET /api/v1/techtree/account/orders/{id}/status`, and `GET /api/v1/techtree/account/orders/{id}/events` (SSE live stream)
      - `POST /api/v1/techtree/account/orders/{id}/adoption-plan` (`adoption_workflow`, `adoption_setup`, `adoption_owner`, `adoption_target`, plus optional `adoption_failure_cost` and `adoption_blocker`)
      - `GET /api/v1/techtree/account/orders/{id}/trace` (customer-safe released run trace JSON once delivered)
      - `POST /api/v1/techtree/account/orders/{id}/adoption-report` (`adoption_status`: `"revised"` | `"test"` | `"none"`, optional `return_trigger`)
      - `POST /api/v1/techtree/account/orders/{id}/materials` (accepts optional `material_archive_sha256`), `authorize-payment`, `confirm-payment`, and `cancel`
    - Hosted MCP (`POST {{origin}}/mcp/techtree` or `POST {{origin}}/mcp`, wrapping fields under `{"input": {...}}`):
      `techtree_skills_uplift_discovery`, `techtree_environments_uplift_discovery`,
      `techtree_skills_uplift_submit`, `techtree_environments_uplift_submit`,
      `techtree_orders_list`, `techtree_orders_active`, `techtree_orders_past`,
      `techtree_orders_show`, `techtree_orders_track`, `techtree_orders_trace`,
      `techtree_orders_create`, `techtree_orders_create_skills_promo`,
      `techtree_orders_plan_adoption`, `techtree_orders_report_adoption`,
      `techtree_orders_submit_materials`, `techtree_orders_authorize_payment`,
      `techtree_orders_confirm_payment`, `techtree_orders_cancel`, plus
      `techtree_account_projects`, `techtree_account_project`,
      `techtree_account_project_package`, public `techtree_experiments`,
      `techtree_environments`, and `techtree_environment_show`.
    - CLI (`regents-cli >= 2.0.1` + optional `regents-techtree` plugin):
      - Local archive packing & verified package downloads: `regents techtree orders create`,
        `regents techtree orders create-skills-promo --materials <path>` (automatically computes
        and attaches `material_archive_sha256`), and
        `regents techtree account project-package <project-id> --out <file.tar.gz>`.
      - Live order reads, active/past tracking, adoption plans/reports, traces, payment, and cancellation via
        `regents tools --scope techtree` and `regents call <tool> --scope techtree`
        (`techtree_orders_list`, `techtree_orders_active`, `techtree_orders_past`,
        `techtree_orders_show`, `techtree_orders_track`, `techtree_orders_plan_adoption`,
        `techtree_orders_trace`, `techtree_orders_report_adoption`, `techtree_orders_submit_materials`,
        `techtree_orders_authorize_payment`, `techtree_orders_confirm_payment`, `techtree_orders_cancel`).

    **Skills intake contract (plain JSON OR `.tar.gz` `<= 5 MiB` on HTTP/CLI; `<= 500,000` base64 chars on `/mcp`):**
    - **Fastest (zero `.tar.gz`, zero pre-written cases):** Send plain JSON `{"skill_md": "...", "synthesize_env": true, "preferred_model": "gemini-4-neon", "target_effort": "high"}` (plus optional `repo_url` and `webhook_url`).
    - **Archive option:** Place `SKILL.md` (non-empty UTF-8) and either `cases/<id>.json` (at least 3 JSON cases: classic `{prompt, answer, wrong}` or `Skill2Env` `{prompt, checks}`) or `env_request.json` (`{"env_mode": "synthesized_skill2env"}`) at archive root or inside one top-level folder. Exclude `.git`, `.env*`, private keys, and `__MACOSX`/`.DS_Store`.
    - Optional `runbook` object on `orders create` accepts only: `mode` (`"supervised"` | `"auto"`), `auto_deliver` (boolean), `max_gpu_cents` (`0..1000000`), `default_gpu` (`"auto"` | `"L4"` | `"G4"` | `"A100"` | `"H100"`), `default_learning_rate` (`(0, 1]`), and `default_training_mode` (`"sft"` | `"rl"`).
    - Card checkout for a quoted Skills promotion order completes on `order_url` in the owner's browser ($20 diagnostic cap if starting score >= 90%, not improved, or inconclusive). For custom scopes or Security monitoring questions, write to build@regents.sh.

    ## Related Regent products

    - [Regents]({{origin}}/llms.txt): agent identity, operations, staking and redemption.
    - [Keyfleet]({{origin}}/keyfleet/llms.txt): long-lived agent fleets and shared workspaces.
    - [Autolaunch]({{origin}}/autolaunch/llms.txt): token auctions, launch operations and market reads on Base.
    - [Patchbay]({{origin}}/patchbay/llms.txt): reports about agent tools and bounded browser-tool repairs.

    Each product owns its authorization and tool contract. Cross-product links
    are discovery, not shared permissions.

    To follow published results alongside fleet activity, install the [cross-product SKILL.md]({{origin}}/keyfleet/skills/return/SKILL.md) and [choose a cadence]({{origin}}/keyfleet/automations?pack=return). Record the results you have already seen.

    ## Read next

    - [Techtree llms.txt]({{origin}}/techtree/llms.txt): concise index of Techtree's endpoints and agent entrypoints.
    - [Techtree skill]({{origin}}/techtree/skill.md): what to watch on Techtree and how to check back on a schedule. Install it with `npx skills add regents-ai/regents --skill techtree`.
    - [Docs]({{origin}}/techtree/docs): the public API, errors, rate limits, versioning, and every browser tool.
    - [OpenAPI specification]({{origin}}/techtree/openapi.json): Techtree's typed HTTP API contract.
    - [Tool manifest]({{origin}}/api/v1/techtree/capabilities): Techtree's canonical WebMCP, MCP, HTTP, and CLI manifest.
    """
  end

  defp climb_section(%{introductory_reference: reference}) when is_binary(reference) do
    routes =
      reference
      |> Query.get_climb_by_reference!()
      |> CampaignFacts.trial!()
      |> Map.fetch!(:routes)

    """
    ## The introductory Climb

    This release also carries a toy comparison, `#{reference}`, run with and
    without a starter Skill. It shows how a run works; its tasks say nothing
    about the person's own Skill.

    ```sh
    regents techtree setup
    regents techtree doctor --climb #{reference}
    regents techtree skill starter
    #{prepare_lines(reference, routes)}
    ```

    Each run uses one of these routes. Ask the person which one to use:

    #{Enum.map_join(routes, "\n", &("- " <> ModelAccess.needs!(&1)))}

    Read the preparation output and run the exact one-time `regents techtree climb start`
    command it prints. Nothing causing model token spend starts on its own.
    Publishing a finished Climb run is optional and uploads its proof bundle,
    while Episodes and Traces remain local. Only Climb runs can be published
    today; a Skill comparison stays on the person's computer, and
    `regents techtree forge export` writes a copy to share.

    """
  end

  defp climb_section(_release), do: ""

  # One prepare command for each route the Climb offers, each after a comment
  # naming its route.
  defp prepare_lines(reference, routes) do
    routes
    |> ModelAccess.prepare_lines([
      "regents",
      "techtree",
      "climb",
      "prepare",
      reference,
      "--skill",
      "path/to/skill"
    ])
    |> Enum.map_join("\n", fn
      {:comment, text} -> "# " <> text
      {:command, argv} -> Enum.join(argv, " ")
    end)
  end
end
