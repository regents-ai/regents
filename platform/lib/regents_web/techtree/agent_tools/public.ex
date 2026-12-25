defmodule RegentsWeb.Techtree.AgentTools.Public do
  @moduledoc """
  Read-only hosted MCP tool actions for Techtree at `/mcp`. Every refusal
  follows Regents' shared `%{error: %{code, message, hint}}` envelope.
  """

  use Ash.Resource,
    domain: RegentsWeb.Techtree.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Techtree.Billing.{SelfServe, StripeConfig}
  alias Regents.Techtree.Catalog.Digest
  alias Regents.Techtree.Catalog.Query, as: CatalogQuery
  alias Regents.Techtree.Experiments
  alias Regents.Techtree.Factory.{Fileverse, PilotInvoice, SkillsX402Promo}
  alias Regents.Techtree.Network.{Projection, Query}
  alias Regents.Techtree.PostMath.Registry, as: FormalRegistry
  alias Regents.Techtree.Train.Comparisons
  alias Regents.Techtree.WalletBench.Reading

  alias RegentsWeb.Techtree.{
    ClimbController,
    FailureLibraryController,
    FrontierExchange,
    McpUpliftDispatch,
    Outage,
    PublicDocuments,
    TrainController,
    WalletBenchEvidenceController,
    WalletBenchScores
  }

  defmodule Refused do
    @moduledoc false
    use Splode.Error, fields: [:body], class: :invalid

    def message(%{body: %{error: %{message: message}}}), do: message
  end

  actions do
    action :catalog, :map do
      description "Read the active Techtree catalog of published Climbs and Skills."

      run fn _input, _context ->
        case Outage.read(&CatalogQuery.catalog_bytes/0) do
          {:ok, {:ok, bytes, _digest}} ->
            {:ok, Jason.decode!(bytes)}

          {:ok, {:error, error}} ->
            refused(error.code, error.message, "Retry or check /api/v1/health.")

          :database_down ->
            refused("unavailable", "Techtree catalog is unavailable.", "Try again in a moment.")
        end
      end
    end

    action :experiments, :map do
      description "List verified Techtree Uplift Factory experiments across all six lanes (models, environments, evals, skills, forecasting, model_climb) with structured condition, diff, result, and rerun comparisons."

      argument :lane, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :verdict, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :track, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :q, :string, allow_nil?: true, constraints: [max_length: 200]

      run fn %{arguments: args}, _context ->
        {:ok, Experiments.api_payload(args, RegentsWeb.Endpoint.url())}
      end
    end

    action :environments, :map do
      description "List red-team-certified Techtree Frontier RL Environment Exchange packs (optional category filter: all, frontier_self_play, trace_refinery, harness_uplift)."

      argument :category, :string, allow_nil?: true, constraints: [max_length: 32]

      run fn %{arguments: args}, _context ->
        {:ok, FrontierExchange.api_catalog(Map.get(args, :category))}
      end
    end

    action :environment_show, :map do
      description "Read one certified Techtree Frontier RL Environment Exchange pack by ID, including verbatim representative instruction.md, per-task Wilson 95% CIs, lineage, 4-stage Red-Team checks, and offline rerun commands."

      argument :id, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 120]

      run fn %{arguments: %{id: id}}, _context ->
        with {:ok, pack} <- FrontierExchange.fetch_pack(id),
             {:ok, sha} <- FrontierExchange.pack_sha256(id) do
          {:ok, Map.put(pack, "pack_sha256", sha)}
        else
          :error ->
            refused(
              "pack_not_found",
              "No certified Frontier RL Environment Exchange pack exists with that id.",
              "Call techtree_environments to list published Exchange pack IDs."
            )
        end
      end
    end

    action :skills_uplift_discovery, :map do
      description "Inspect permissionless Skill Uplift pricing, rails, coupled Skill + Initial/Final Env deliverable contract, and target model catalog (default & recommended: gemini-4-neon at high effort)."

      run fn _input, _context ->
        origin = RegentsWeb.Endpoint.url()

        {:ok,
         %{
           offer: "skills-pilot-x402-v1",
           lane: "skills",
           price_usdc: SkillsX402Promo.price_usdc(),
           default_model: SkillsX402Promo.default_model_id(),
           recommended_model: SkillsX402Promo.default_model_id(),
           recommended_effort: SkillsX402Promo.default_effort(),
           guidance:
             "Ask which model and effort level this Skill will be used with most and pass preferred_model + target_effort (none|default|low|medium|high|xhigh|persistent). Default and recommended: gemini-4-neon (high effort). Supports frontier targets (gemini-4-neon, claude-opus-5-5, claude-fable-5-2, gpt-6.3-astra, gpt-6.2-sol) and open-weight checkpoints (nemotron-3-nano:4b, inkling-2-mini, qwen3-4b, qwen3-14b, qwen4-35b-a3b / qwen4). Billing tiers follow the model strictly (small_model $1, mid_level $2, frontier $5; 50% off extra effort variants on the same model and frozen suite).",
           effort_levels: ["none", "default", "low", "medium", "high", "xhigh", "persistent"],
           input_modes: %{
             json_inline:
               "POST JSON with skill_md + cases[] (>= 3 classic {prompt, answer, wrong} or Skill2Env rubric {prompt, checks}) + preferred_model + optional target_effort, repo_url (Repo2RLEnv), traces (NeMo-Relay), collateral_urls.",
             skill_only_skill2env:
               "POST JSON with bare skill_md + synthesize_env: true (+ optional repo_url / traces) so Techtree auto-synthesizes and qualifies Initial Env via Skill2Env (oracle=1.0, nop=0.0) and freezes frozen_final before optimization.",
             adoption_gate_inline:
               "POST JSON to /api/v1/techtree/skills/check (dry_run: true at $0 first, or dry_run: false to run) with current_skill_md, proposed_skill_md, target_model, target_effort, target_harness, optional target_tiers, and optional cases (kind: \"intervene\" | \"back_off\"). Returns honest adoption_gate_v1 verdict, worst-case regression beside average gain, rollback command, and skill_variant_bundle_v1 deliverables.",
             tar_gz_base64:
               "POST JSON with material_archive_base64 (.tar.gz <= 5 MiB) containing SKILL.md + cases/*.json (or env_request.json / PROPOSED_SKILL.md + adoption_gate_request.json) + optional traces/*.jsonl and references/."
           },
           adoption_gate: %{
             schema_version: Regents.Techtree.Factory.AdoptionGate.schema_version(),
             verdicts: Regents.Techtree.Factory.AdoptionGate.valid_verdicts(),
             pricing_tiers: %{
               small_model: "$1.00",
               mid_level: "$2.00",
               frontier: "$5.00"
             },
             extra_effort_same_model_discount: "50%",
             effort_never_downgrades_tier: true,
             check_endpoint: origin <> "/api/v1/techtree/skills/check",
             audit_endpoint: origin <> "/api/v1/techtree/skills/audit",
             supported_harnesses: Regents.Techtree.Factory.AdoptionGate.supported_harnesses()
           },
           coupled_env_deliverables: %{
             initial_env:
               "env/initial/ (env_manifest.json, skillevaluator_report.json, frozen_final/ SHA-256)",
             final_env:
               "env/final/ (env_manifest.json, skillevaluator_report.json, byte-identical frozen_final/, regression_probes/*.json)",
             frozen_final_immutability:
               "Enforced strictly at package staging (rejected on mismatch): frozen_final_sha256 must match across Initial Env and Final Env with frozen_final_untouched: true."
           },
           deliverables: [
             "improved SKILL.md + SKILL.md.patch",
             "coupled env/initial/ and env/final/ evaluation suites (frozen held-out split + targeted boundary regression probes)",
             "held-out statistical proof report (paired permutation + McNemar + CMH) and ADOPTION.md"
           ],
           endpoints: %{
             dual: origin <> "/api/v1/techtree/skills/uplift",
             base_x402: origin <> "/api/v1/techtree/skills/uplift/x402",
             tempo_mpp: origin <> "/api/v1/techtree/skills/uplift/mpp",
             stripe_mpp: origin <> "/api/v1/techtree/skills/uplift/mpp",
             stripe: origin <> "/api/v1/techtree/skills/uplift/stripe"
           },
           stripe_configured: StripeConfig.configured?(),
           stripe_mpp_enabled: StripeConfig.mpp_enabled?(),
           environments_uplift: %{
             offer: SelfServe.offer_for_lane(:environments),
             lane: "environments",
             price_usdc: SelfServe.price_usdc(:environments),
             stripe_configured: StripeConfig.configured?(),
             stripe_mpp_enabled: StripeConfig.mpp_enabled?(),
             endpoints: %{
               dual: origin <> "/api/v1/techtree/environments/uplift",
               base_x402: origin <> "/api/v1/techtree/environments/uplift/x402",
               tempo_mpp: origin <> "/api/v1/techtree/environments/uplift/mpp",
               stripe_mpp: origin <> "/api/v1/techtree/environments/uplift/mpp",
               stripe: origin <> "/api/v1/techtree/environments/uplift/stripe"
             },
             input_modes: %{
               inline_json:
                 "POST JSON with repo_url, harbor_tasks, description_md, or skill_md + target_harness (harbor|openenv|verifiers) + expected_nop_reward: 0.0.",
               tar_gz_base64:
                 "POST JSON with material_archive_base64 (<= 5 MiB .tar.gz Harbor/OpenEnv/Verifiers pack) + optional repo_url and target_harness."
             },
             target_harnesses: ["harbor", "openenv", "verifiers"],
             soundness_contract: %{
               oracle_reward: 1.0,
               nop_reward: 0.0,
               max_tamper_passes: 0
             }
           },
           personal_agent_bench: %{
             offer: SelfServe.offer_for_lane(:evals),
             lane: "evals",
             price_usdc: SelfServe.price_usdc(:evals),
             benchmark: "personal-agent-bench",
             upstream_repo: "https://github.com/traceroot-ai/personal-agent-bench",
             license: "MIT",
             stripe_configured: StripeConfig.configured?(),
             stripe_mpp_enabled: StripeConfig.mpp_enabled?(),
             endpoints: %{
               dual: origin <> "/api/v1/techtree/agent-bench",
               base_x402: origin <> "/api/v1/techtree/agent-bench/x402",
               tempo_mpp: origin <> "/api/v1/techtree/agent-bench/mpp",
               stripe_mpp: origin <> "/api/v1/techtree/agent-bench/mpp",
               stripe: origin <> "/api/v1/techtree/agent-bench/stripe"
             },
             packs: ["quick_5", "public_14", "full_20"],
             harnesses: [
               "claude-code",
               "codex",
               "pi",
               "openclaw",
               "hermes",
               "nanobot",
               "cloak",
               "custom"
             ],
             secret_blocking:
               "Blocks live API keys, private keys, and wallet seed phrases at $0 before payment."
           },
           trace_autofa: %{
             offer: SelfServe.offer_for_lane(:trace_autofa),
             lane: "evals",
             price_usdc: SelfServe.price_usdc(:trace_autofa),
             discover_price_usdc:
               SelfServe.price_usdc(
                 :trace_autofa,
                 SelfServe.price_cents_for_mode(:trace_autofa, "discover")
               ),
             engine: "NVIDIA AutoFA (Apache-2.0) + Scale AI 53-leaf taxonomy (CC-BY-4.0)",
             endpoints: %{
               dual: origin <> "/api/v1/techtree/trace-diagnosis",
               base_x402: origin <> "/api/v1/techtree/trace-diagnosis/x402",
               tempo_mpp: origin <> "/api/v1/techtree/trace-diagnosis/mpp",
               stripe_mpp: origin <> "/api/v1/techtree/trace-diagnosis/mpp",
               stripe: origin <> "/api/v1/techtree/trace-diagnosis/stripe",
               failure_library: origin <> "/techtree/failures"
             },
             modes: ["screen", "classify", "discover"],
             secret_blocking:
               "Blocks live API keys, private keys, and wallet seed phrases at $0 before payment (opt in with scrub_secrets: true to redact automatically)."
           },
           pay_to: PilotInvoice.treasury(),
           fileverse_enabled: Fileverse.configured?(),
           worker_status: Regents.Techtree.Factory.WorkerStatus.snapshot(),
           why_pay:
             "Blindly rewriting a SKILL.md often improves visible examples while silently deleting rules needed on unseen edge cases. Techtree freezes unseen tests by SHA-256 and refunds $1.00 if it cannot beat your baseline.",
           cli_one_liner:
             "regents uplift pay --lane skills --rail x402 --skill ./SKILL.md --synthesize-env --model gemini-4-neon --wait",
           supported_models:
             Regents.Techtree.Factory.WorkerStatus.annotate_models(
               SkillsX402Promo.supported_models()
             )
         }}
      end
    end

    action :environments_uplift_discovery, :map do
      description "Inspect permissionless Environment Uplift pricing, 3-rail endpoints (Base x402, Tempo MPP, Stripe MPP SPT, Stripe Checkout), target harnesses (harbor, openenv, verifiers), soundness contract (oracle=1.0, nop=0.0), and refund policy."

      run fn _input, _context ->
        McpUpliftDispatch.discovery(:environments)
      end
    end

    action :skills_uplift_submit, :map do
      description "Preflight ($0 -> HTTP 402 challenges) or submit a paid 3-rail Skill Uplift or Paired-Contrast Skill Adoption Gate ($1-$5) order across Base x402, Tempo MPP, Stripe MPP SPT, or Stripe Checkout."

      argument :rail, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :mode, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :gate_tier, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :skill_md, :string, allow_nil?: true
      argument :current_skill_md, :string, allow_nil?: true
      argument :proposed_skill_md, :string, allow_nil?: true
      argument :cases, {:array, :map}, allow_nil?: true
      argument :synthesize_env, :boolean, allow_nil?: true
      argument :material_archive_base64, :string, allow_nil?: true
      argument :material_sha256, :string, allow_nil?: true, constraints: [max_length: 64]
      argument :preferred_model, :string, allow_nil?: true, constraints: [max_length: 120]
      argument :target_model, :string, allow_nil?: true, constraints: [max_length: 120]
      argument :target_harness, :string, allow_nil?: true, constraints: [max_length: 64]
      argument :target_effort, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :repo_url, :string, allow_nil?: true, constraints: [max_length: 500]
      argument :webhook_url, :string, allow_nil?: true, constraints: [max_length: 2048]
      argument :title, :string, allow_nil?: true, constraints: [max_length: 200]
      argument :success, :string, allow_nil?: true, constraints: [max_length: 2000]
      argument :request_id, :string, allow_nil?: true, constraints: [max_length: 128]
      argument :payment_signature, :string, allow_nil?: true
      argument :mpp_credential, :string, allow_nil?: true
      argument :success_url, :string, allow_nil?: true, constraints: [max_length: 1000]
      argument :cancel_url, :string, allow_nil?: true, constraints: [max_length: 1000]

      run fn %{arguments: args}, context ->
        case McpUpliftDispatch.submit(:skills, args, context) do
          {:ok, result} -> {:ok, result}
          {:error, %{code: code, message: msg, hint: hint}} -> refused(code, msg, hint)
        end
      end
    end

    action :check_skill, :map do
      description "Check a proposed SKILL.md edit against your current SKILL.md in one call for one or more (model, effort, harness) profiles across the 3 model billing tiers (frontier, mid_level, small_model). Effort never downgrades a model's billing tier; multi-profile runs return separate per-(model, effort) Skill variants (e.g. media-use_Astra_6_3_high and media-use_Astra_6_3_low). Defaults to a $0 instant diff, secret scan, and paired-case preflight (dry_run: true)."

      argument :skill_name, :string, allow_nil?: true, constraints: [max_length: 80]
      argument :current_skill_md, :string, allow_nil?: false
      argument :proposed_skill_md, :string, allow_nil?: false
      argument :cases, {:array, :map}, allow_nil?: true
      argument :target_model, :string, allow_nil?: true, constraints: [max_length: 120]
      argument :target_effort, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :target_tiers, {:array, :string}, allow_nil?: true
      argument :target_profiles, {:array, :map}, allow_nil?: true
      argument :target_harness, :string, allow_nil?: true, constraints: [max_length: 64]
      argument :depth, :string, allow_nil?: true, constraints: [max_length: 16]
      argument :dry_run, :boolean, allow_nil?: true
      argument :rail, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :payment_signature, :string, allow_nil?: true
      argument :mpp_credential, :string, allow_nil?: true
      argument :repo_url, :string, allow_nil?: true, constraints: [max_length: 500]
      argument :webhook_url, :string, allow_nil?: true, constraints: [max_length: 2048]
      argument :request_id, :string, allow_nil?: true, constraints: [max_length: 128]
      argument :success_url, :string, allow_nil?: true, constraints: [max_length: 1000]
      argument :cancel_url, :string, allow_nil?: true, constraints: [max_length: 1000]

      run fn %{arguments: args}, context ->
        case McpUpliftDispatch.check_skill(args, context) do
          {:ok, result} -> {:ok, result}
          {:error, %{code: code, message: msg, hint: hint}} -> refused(code, msg, hint)
        end
      end
    end

    action :environments_uplift_submit, :map do
      description "Preflight ($0 -> HTTP 402 challenges) or submit a paid 3-rail Environment Uplift order across Base x402, Tempo MPP, Stripe MPP SPT, or Stripe Checkout."

      argument :rail, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :repo_url, :string, allow_nil?: true, constraints: [max_length: 500]
      argument :target_harness, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :description_md, :string, allow_nil?: true
      argument :skill_md, :string, allow_nil?: true
      argument :harbor_tasks, {:array, :map}, allow_nil?: true
      argument :wanted_tasks, :integer, allow_nil?: true, constraints: [min: 1, max: 100]
      argument :expected_nop_reward, :float, allow_nil?: true
      argument :material_archive_base64, :string, allow_nil?: true
      argument :material_sha256, :string, allow_nil?: true, constraints: [max_length: 64]
      argument :preferred_model, :string, allow_nil?: true, constraints: [max_length: 120]
      argument :target_effort, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :title, :string, allow_nil?: true, constraints: [max_length: 200]
      argument :webhook_url, :string, allow_nil?: true, constraints: [max_length: 2048]
      argument :success, :string, allow_nil?: true, constraints: [max_length: 2000]
      argument :request_id, :string, allow_nil?: true, constraints: [max_length: 128]
      argument :payment_signature, :string, allow_nil?: true
      argument :mpp_credential, :string, allow_nil?: true
      argument :success_url, :string, allow_nil?: true, constraints: [max_length: 1000]
      argument :cancel_url, :string, allow_nil?: true, constraints: [max_length: 1000]

      run fn %{arguments: args}, context ->
        case McpUpliftDispatch.submit(:environments, args, context) do
          {:ok, result} -> {:ok, result}
          {:error, %{code: code, message: msg, hint: hint}} -> refused(code, msg, hint)
        end
      end
    end

    action :diagnose_traces, :map do
      description "Preflight ($0 -> HTTP 402 challenges) or submit a paid 3-rail Trace Failure Analysis order ($1.00 screen/classify or $5.00 discover) powered by pinned NVIDIA AutoFA."

      argument :rail, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :mode, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :harness, :string, allow_nil?: true, constraints: [max_length: 64]
      argument :benchmark, :string, allow_nil?: true, constraints: [max_length: 120]
      argument :model_under_test, :string, allow_nil?: true, constraints: [max_length: 160]
      argument :scrub_secrets, :boolean, allow_nil?: true
      argument :traces_jsonl, :string, allow_nil?: true
      argument :rollouts, {:array, :map}, allow_nil?: true
      argument :material_archive_base64, :string, allow_nil?: true
      argument :material_sha256, :string, allow_nil?: true, constraints: [max_length: 64]
      argument :title, :string, allow_nil?: true, constraints: [max_length: 200]
      argument :webhook_url, :string, allow_nil?: true, constraints: [max_length: 2048]
      argument :request_id, :string, allow_nil?: true, constraints: [max_length: 128]
      argument :payment_signature, :string, allow_nil?: true
      argument :mpp_credential, :string, allow_nil?: true
      argument :success_url, :string, allow_nil?: true, constraints: [max_length: 1000]
      argument :cancel_url, :string, allow_nil?: true, constraints: [max_length: 1000]

      run fn %{arguments: args}, context ->
        case McpUpliftDispatch.submit(:trace_autofa, args, context) do
          {:ok, result} -> {:ok, result}
          {:error, %{code: code, message: msg, hint: hint}} -> refused(code, msg, hint)
        end
      end
    end

    action :list_failure_cards, :map do
      description "List public (and signed-in owner private) Techtree Failure Library cards filterable by fault_family, leaf_code, harness, and q."

      argument :fault_family, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :leaf_code, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :harness, :string, allow_nil?: true, constraints: [max_length: 64]
      argument :q, :string, allow_nil?: true, constraints: [max_length: 200]

      run fn %{arguments: args}, context ->
        actor = Map.get(context, :actor)
        cards = FailureLibraryController.list_cards(args, actor)

        {:ok,
         %{
           schema: "techtree.failure_library.v1",
           count: length(cards),
           cards: cards
         }}
      end
    end

    action :list_failure_detectors, :map do
      description "List AST-audited Python failure detectors from the Techtree Failure Library filterable by leaf_code and q."

      argument :leaf_code, :string, allow_nil?: true, constraints: [max_length: 32]
      argument :q, :string, allow_nil?: true, constraints: [max_length: 200]

      run fn %{arguments: args}, context ->
        actor = Map.get(context, :actor)
        detectors = FailureLibraryController.list_detectors(args, actor)

        {:ok,
         %{
           schema: "techtree.failure_detectors.v1",
           count: length(detectors),
           detectors: detectors
         }}
      end
    end

    action :bootstrap, :map do
      description "Read the active Techtree release's CLI bootstrap and install metadata."

      run fn _input, _context ->
        case Outage.read(&CatalogQuery.bootstrap_payload/0) do
          {:ok, {:ok, payload, _digest}} ->
            {:ok, Jason.decode!(payload)}

          {:ok, {:error, error}} ->
            refused(error.code, error.message, "Retry or check /api/v1/health.")

          :database_down ->
            refused(
              "unavailable",
              "Techtree bootstrap is unavailable.",
              "Try again in a moment."
            )
        end
      end
    end

    action :climb, :map do
      description "Read one published Techtree Climb by slug."

      argument :slug, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 120]

      run fn %{arguments: %{slug: slug}}, _context ->
        case Outage.read(fn -> CatalogQuery.get_climb_by_slug(slug) end) do
          {:ok, {:ok, entry}} ->
            {:ok, ClimbController.projection(entry)}

          {:ok, {:error, error}} ->
            refused(
              error.code,
              error.message,
              "Call techtree_catalog to list available Climb slugs."
            )

          :database_down ->
            refused("unavailable", "Techtree catalog is unavailable.", "Try again in a moment.")
        end
      end
    end

    action :publications, :map do
      description "List published Techtree evaluation Results, newest first, with optional limit, before_sequence, agent/agent_version, model, and challenge filters."

      argument :limit, :integer, default: 25, allow_nil?: true, constraints: [min: 1, max: 100]
      argument :before_sequence, :integer, allow_nil?: true, constraints: [min: 1]
      argument :agent, :string, allow_nil?: true, constraints: [min_length: 1, max_length: 128]

      argument :agent_version, :string,
        allow_nil?: true,
        constraints: [min_length: 1, max_length: 128]

      argument :model, :string, allow_nil?: true, constraints: [min_length: 1, max_length: 512]

      argument :challenge, :string,
        allow_nil?: true,
        constraints: [min_length: 1, max_length: 512]

      run fn %{arguments: args}, _context ->
        params =
          %{"limit" => Integer.to_string(args[:limit] || 25)}
          |> maybe_put_before(args[:before_sequence])
          |> maybe_put_param("agent", args[:agent])
          |> maybe_put_param("agent_version", args[:agent_version])
          |> maybe_put_param("model", args[:model])
          |> maybe_put_param("challenge", args[:challenge])

        with {:ok, options} <- Query.read_page_options(params),
             {:ok, page} <- Outage.read(fn -> Query.page(options) end) do
          bytes = Projection.log(page, RegentsWeb.Endpoint.url())
          {:ok, Jason.decode!(bytes)}
        else
          {:error, message} ->
            refused(
              "publication_query_invalid",
              message,
              "Pass integer limit (1..100), optional before_sequence, model, challenge, or agent together with agent_version."
            )

          :database_down ->
            refused("unavailable", "Techtree results are unavailable.", "Try again in a moment.")
        end
      end
    end

    action :publication_show, :map do
      description "Read one published Techtree Result by bundle digest."

      argument :bundle_digest, :string,
        allow_nil?: false,
        constraints: [min_length: 10, max_length: 120]

      run fn %{arguments: %{bundle_digest: digest}}, _context ->
        if Digest.valid?(digest) do
          read_publication(digest)
        else
          refused(
            "publication_digest_invalid",
            "The bundle_digest is not a valid sha256 digest.",
            "Call techtree_publications to list valid bundle digests."
          )
        end
      end
    end

    action :publication_bundle, :map do
      description "Read the exact submitted JSON proof bundle for a published Techtree Result."

      argument :bundle_digest, :string,
        allow_nil?: false,
        constraints: [min_length: 10, max_length: 120]

      run fn %{arguments: %{bundle_digest: digest}}, _context ->
        if Digest.valid?(digest) do
          read_publication_bundle(digest)
        else
          refused(
            "publication_digest_invalid",
            "The bundle_digest is not a valid sha256 digest.",
            "Call techtree_publications to list valid bundle digests."
          )
        end
      end
    end

    action :skill, :map do
      description "Read a published Techtree Skill's files and standing Results by root digest."

      argument :root_digest, :string,
        allow_nil?: false,
        constraints: [min_length: 10, max_length: 120]

      run fn %{arguments: %{root_digest: digest}}, _context ->
        if Digest.valid?(digest) do
          read_skill(digest)
        else
          refused(
            "skill_digest_invalid",
            "The root_digest is not a valid sha256 digest.",
            "Use a skill root digest listed on a published Result from techtree_publications."
          )
        end
      end
    end

    action :wallet_bench, :map do
      description "Read the Agent Wallet Bench score grids."

      run fn _input, _context ->
        case Outage.read(&Reading.reading/0) do
          {:ok, reading} ->
            {:ok, WalletBenchScores.feed(reading)}

          :database_down ->
            refused(
              "scores_unavailable",
              "Wallet Bench is unavailable.",
              "Try again in a moment."
            )
        end
      end
    end

    action :train_comparisons, :map do
      description "List published public Skill comparison demonstrations."

      run fn _input, _context ->
        comparisons = Enum.map(Comparisons.list(), &TrainController.entry/1)
        {:ok, %{comparisons: comparisons}}
      end
    end

    action :train_report, :map do
      description "Read one published Techtree Train comparison's full per-case JSON report."

      argument :slug, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 120]

      run fn %{arguments: %{slug: slug}}, _context ->
        case Comparisons.download(slug) do
          {:ok, bytes, _digest} ->
            {:ok, Jason.decode!(bytes)}

          :error ->
            refused(
              "comparison_not_found",
              "No Train comparison has that slug.",
              "Call techtree_train_comparisons to list available comparison slugs."
            )
        end
      end
    end

    action :wallet_bench_show, :map do
      description "Read one Agent Wallet Bench attempt's summary, rulings, and checks by attempt UUID."

      argument :id, :string, allow_nil?: false, constraints: [min_length: 36, max_length: 36]

      run fn %{arguments: %{id: id}}, _context ->
        case WalletBenchEvidenceController.summary_data(id) do
          {:ok, payload} ->
            {:ok, payload}

          :database_down ->
            refused(
              "wallet_test_unavailable",
              "The wallet test can't be read right now; try again shortly.",
              "Retry in a moment."
            )

          :not_found ->
            refused(
              "wallet_test_not_found",
              "No wallet test has that id.",
              "Call techtree_wallet_bench to list attempt ids."
            )
        end
      end
    end

    action :docs_markdown, :map do
      description "Read Techtree's docs index as Markdown."

      run fn _input, _context ->
        case PublicDocuments.document("/techtree/docs") do
          %{title: title, markdown: markdown} ->
            {:ok, %{path: "/techtree/docs", title: title, markdown: markdown}}

          nil ->
            refused("not_found", "Techtree docs could not be read.", "Try again in a moment.")
        end
      end
    end

    action :formal_proofs, :map do
      description "List verified formal proofs, cryptographic conformance reports, and Everystate state machine reports in Techtree."

      argument :prover, :string,
        allow_nil?: true,
        constraints: [max_length: 32],
        description: "Filter by prover (lean4, rocq, isabelle, or everystate)."

      argument :kind, :string,
        allow_nil?: true,
        constraints: [max_length: 64],
        description:
          "Filter by report kind (FormalProofReport, CryptoConformanceReport, or StateMachineConformanceReport)."

      argument :post_quantum_only, :boolean, allow_nil?: true

      run fn %{arguments: args}, _context ->
        proofs =
          FormalRegistry.list(
            prover: Map.get(args, :prover),
            kind: Map.get(args, :kind),
            post_quantum_only: Map.get(args, :post_quantum_only, false)
          )

        {:ok,
         %{
           schema_version: "techtree.post-math.registry.v1alpha1",
           summary: FormalRegistry.summary(),
           proofs: proofs
         }}
      end
    end

    action :formal_proof_show, :map do
      description "Read one verified formal proof receipt and raw offline-verifiable bundle JSON."

      argument :digest, :string,
        allow_nil?: false,
        constraints: [min_length: 10, max_length: 120]

      run fn %{arguments: %{digest: digest}}, _context ->
        case FormalRegistry.get(digest) do
          {:ok, %{entry: entry, bundle: bundle}} ->
            {:ok, %{verified: true, proof: entry, bundle: bundle}}

          :error ->
            refused(
              "formal_proof_not_found",
              "No verified formal proof bundle matches that report_digest.",
              "Call techtree_formal_proofs to list available digests."
            )
        end
      end
    end

    action :formal_proof_submit, :map do
      description "Permissionlessly verify and register a techtree.post-math.proof.v1alpha1 bundle."

      argument :document, :map, allow_nil?: false

      run fn %{arguments: %{document: doc}}, context ->
        rate_key = submit_rate_key(context)

        if Regents.Runtime.rate_limiter_started?() and
             Regents.Limits.spend(:techtree_formal_proof_submits, rate_key) == :limited do
          refused(
            "rate_limited",
            "Formal proof submission rate limit reached (30/minute).",
            "Wait a minute before submitting another formal proof bundle."
          )
        else
          case FormalRegistry.submit(doc) do
            {:ok, entry, status} ->
              {:ok, %{verified: true, status: Atom.to_string(status), proof: entry}}

            {:error, %{check: check, message: message}} ->
              refused(
                "proof_verification_failed",
                "#{check}: #{message}",
                "Check the reported field, ensure each JSON key appears once, and verify the bundle digests and signature."
              )
          end
        end
      end
    end
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end

  defp submit_rate_key(context) do
    case actor_rate_key(Map.get(context, :actor)) do
      nil ->
        tag = get_in(context, [Access.key(:source_context, %{}), :patchbay_limit_key])
        if is_binary(tag) and tag != "", do: {:mcp, :client, tag}, else: {:mcp, :anonymous}

      stable ->
        {:mcp, stable}
    end
  end

  defp actor_rate_key(%{privy_user_id: id}) when is_binary(id) and id != "", do: {:privy, id}

  defp actor_rate_key(%{principal: %{subject: sub}}) when is_binary(sub) and sub != "",
    do: {:oauth, sub}

  defp actor_rate_key(%{wallet_address: addr}) when is_binary(addr) and addr != "",
    do: {:wallet, String.downcase(addr)}

  defp actor_rate_key(_other), do: nil

  defp read_publication(digest) do
    case Outage.read(fn -> fetch_entry_with_runs(digest) end) do
      {:ok, {:ok, entry, runs_behind}} ->
        bytes = Projection.entry(entry, runs_behind, RegentsWeb.Endpoint.url())
        {:ok, Jason.decode!(bytes)}

      {:ok, :error} ->
        refused(
          "publication_missing",
          "No published Result has that bundle digest.",
          "Call techtree_publications to list available bundle digests."
        )

      :database_down ->
        refused("unavailable", "Techtree results are unavailable.", "Try again in a moment.")
    end
  end

  defp read_publication_bundle(digest) do
    case Outage.read(fn -> Query.get_entry(digest) end) do
      {:ok, {:ok, entry}} ->
        if Query.withdrawn?(entry) do
          refused(
            "publication_withdrawn",
            "The participant withdrew this run, so this site no longer hands out the submitted bundle.",
            "Call techtree_publication_show with the same bundle_digest to read the entry and withdrawal receipt."
          )
        else
          {:ok, Jason.decode!(entry.submission_bytes)}
        end

      {:ok, :error} ->
        refused(
          "publication_missing",
          "No published Result has that bundle digest.",
          "Call techtree_publications to list available bundle digests."
        )

      :database_down ->
        refused("unavailable", "Techtree results are unavailable.", "Try again in a moment.")
    end
  end

  defp fetch_entry_with_runs(digest) do
    with {:ok, entry} <- Query.get_entry(digest) do
      {:ok, entry, Query.runs_behind(entry)}
    end
  end

  defp read_skill(digest) do
    case Outage.read(fn -> Query.skill(digest) end) do
      {:ok, {:ok, answer}} ->
        bytes = Projection.skill(answer)
        {:ok, Jason.decode!(bytes)}

      {:ok, :error} ->
        refused(
          "skill_not_found",
          "No standing published Result carries that Skill digest.",
          "Call techtree_publications to find published Skills."
        )

      :database_down ->
        refused("unavailable", "Techtree skills are unavailable.", "Try again in a moment.")
    end
  end

  defp refused(code, message, hint) do
    body = %{error: %{code: to_string(code), message: message, hint: hint}}
    {:error, Refused.exception(body: body)}
  end

  defp maybe_put_before(params, nil), do: params

  defp maybe_put_before(params, seq) when is_integer(seq),
    do: Map.put(params, "before_sequence", Integer.to_string(seq))

  defp maybe_put_param(params, _key, nil), do: params
  defp maybe_put_param(params, key, value) when is_binary(value), do: Map.put(params, key, value)
end

defimpl AshAi.ToToolError, for: RegentsWeb.Techtree.AgentTools.Public.Refused do
  def to_tool_error(%{body: body}), do: Jason.encode!(body)
end
