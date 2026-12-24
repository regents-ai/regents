defmodule RegentsWeb.Techtree.AgentTools do
  @moduledoc """
  Techtree's hosted MCP tools exposed on the unified `/mcp` server: reading the
  active catalog and CLI bootstrap contract, inspecting a Climb's fixed task
  contract, listing and reading published Results, reading the Agent Wallet
  Bench score grids, and listing published public Skill comparisons.
  """

  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  import Regents.AshDomain
  import RegentsWeb.McpToolHints

  resources do
    register_resource(RegentsWeb.Techtree.AgentTools.Public)
    register_resource(RegentsWeb.Techtree.AgentTools.Account)
  end

  tools do
    tool :techtree_catalog, resource_ref(RegentsWeb.Techtree.AgentTools.Public), :catalog do
      title("Read Techtree catalog")

      description "Read the active Techtree catalog of published Climbs and Skills."

      annotations(tool_hints(:read))
    end

    tool :techtree_experiments,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :experiments do
      title("List Techtree Factory experiments")

      description "List verified Techtree Uplift Factory experiments across all six lanes (models, environments, evals, skills, forecasting, model_climb) with structured condition, diff, result, and rerun comparisons."

      annotations(tool_hints(:read))
    end

    tool :techtree_environments,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :environments do
      title("List Techtree Frontier RL Environment Exchange packs")

      description "List red-team-certified Techtree Frontier RL Environment Exchange packs (Frontier ZPD Self-Play, Privacy-Preserving Trace Refinery, and 4-Layer Harness Uplift + Continuous Micro-RSI) with optional category filter (all, frontier_self_play, trace_refinery, harness_uplift). Strictly COGS-free public telemetry."

      annotations(tool_hints(:read))
    end

    tool :techtree_environment_show,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :environment_show do
      title("Inspect one Techtree Environment Exchange pack")

      description "Read one certified Techtree Frontier RL Environment Exchange pack by ID, including verbatim representative instruction.md, per-task Wilson 95% CIs, lineage, 4-stage Red-Team Fortress checks, SHA-256 digests, and offline rerun commands."

      annotations(tool_hints(:read))
    end

    tool :techtree_skills_uplift_discovery,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :skills_uplift_discovery do
      title("Inspect Skill Uplift models, live worker status, and rails")

      description "Call before editing a complex SKILL.md blindly: blind self-edits often improve visible examples while deleting rules needed on unseen edge cases. Returns live Uplift Factory worker_status, per-model live_api availability (default gemini-4-neon high effort; supports claude-opus-5-5, claude-fable-5-2, gpt-6.2-astra, gpt-6.2-sol, inkling-2-mini, qwen4-35b-a3b), 5-lane endpoint_router, why_pay/when_not_to_pay contract, webhook_url support, and full $1.00 no-gain refund policy."

      annotations(tool_hints(:read))
    end

    tool :techtree_environments_uplift_discovery,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :environments_uplift_discovery do
      title("Inspect Environment Uplift harnesses and rails")

      description "Inspect the permissionless $10.00 Environment Uplift 3-rail API (Base x402, Tempo MPP, Stripe MPP Shared Payment Tokens, and Stripe Checkout), target harnesses (harbor, openenv, verifiers), soundness contract (oracle=1.0, nop=0.0, max_tamper_passes=0), refund policy, and inline/archive intake schemas."

      annotations(tool_hints(:read))
    end

    tool :techtree_skills_uplift_submit,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :skills_uplift_submit do
      title("Preflight or submit a $1.00 Skill Uplift order")

      description "Validate a Skill Uplift submission at $0 to get signed HTTP 402 payment challenges (Base x402, Tempo MPP, Stripe MPP SPT) or settle directly with payment_signature, mpp_credential, or rail: \"stripe\". Accepts bare inline skill_md + synthesize_env: true (zero cases required), skill_md + cases[], or base64 .tar.gz, plus optional webhook_url (public https://). For turnkey payment signing + --wait + SHA-256 download in one command, run `regents uplift pay --lane skills --skill SKILL.md --synthesize-env --wait`. Full $1.00 refund if we do not beat your baseline."

      annotations(tool_hints(:repeatable, open_world: true))
    end

    tool :techtree_check_skill,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :check_skill do
      title("Check a Skill edit before shipping")

      description "Test a proposed SKILL.md edit against your current SKILL.md in one call. Defaults to a $0 instant diff, secret check, and paired-case preflight (dry_run: true); pass dry_run: false (with Base x402, Tempo MPP, or Stripe) to run a live paired check ($1 quick / $3 standard / $5 deep) and get a plain verdict, worst-case regression, and rollback command."

      annotations(tool_hints(:repeatable, open_world: true))
    end

    tool :techtree_environments_uplift_submit,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :environments_uplift_submit do
      title("Preflight or submit a 3-rail Environment Uplift order")

      description "Validate an Environment Uplift submission at $0 to retrieve signed HTTP 402 payment challenges (Base x402, Tempo MPP, Stripe MPP SPT), or settle directly with payment_signature (Base x402), mpp_credential (Tempo MPP or Stripe MPP SPT), or rail: \"stripe\" (hosted Stripe Checkout). Accepts inline repo_url, target_harness (harbor|openenv|verifiers), description_md, harbor_tasks, or base64 .tar.gz material_archive_base64."

      annotations(tool_hints(:repeatable, open_world: true))
    end

    tool :techtree_diagnose_traces,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :diagnose_traces do
      title("Preflight or submit Trace Failure Analysis")

      description "Validate rollout traces at $0 to retrieve signed HTTP 402 payment challenges ($1.00 screen/classify or $5.00 discover across Base x402, Tempo MPP, Stripe MPP SPT, and Stripe Checkout), or settle directly with payment_signature, mpp_credential, or rail: \"stripe\". Powered by pinned NVIDIA AutoFA (Apache-2.0) and Scale AI's 53-leaf taxonomy (CC-BY-4.0), with automatic secret blocking (or opt-in scrub_secrets: true)."

      annotations(tool_hints(:repeatable, open_world: true))
    end

    tool :techtree_list_failure_cards,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :list_failure_cards do
      title("List Techtree Failure Library cards")

      description "List public (and signed-in owner private) Techtree Failure Library cards across Scale AI's 53-leaf taxonomy (model, environment, grader, external) with optional fault_family, leaf_code, harness, and q filters."

      annotations(tool_hints(:read))
    end

    tool :techtree_list_failure_detectors,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :list_failure_detectors do
      title("List AST-audited Failure Detectors")

      description "List AST-audited, side-effect-free Python failure detectors from the Techtree Failure Library, bound by SHA-256 and filterable by leaf_code or q."

      annotations(tool_hints(:read))
    end

    tool :techtree_bootstrap, resource_ref(RegentsWeb.Techtree.AgentTools.Public), :bootstrap do
      title("Read Techtree bootstrap")

      description "Read the active Techtree release's CLI bootstrap and install metadata."

      annotations(tool_hints(:read))
    end

    tool :techtree_climb, resource_ref(RegentsWeb.Techtree.AgentTools.Public), :climb do
      title("Read a Techtree Climb")

      description "Read the fixed task contract, data policy, and linked object URLs for one Techtree Climb by slug."

      annotations(tool_hints(:read))
    end

    tool :techtree_publications,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :publications do
      title("List Techtree published Results")

      description "List published Techtree evaluation Results, newest first, with optional limit and before_sequence cursor."

      annotations(tool_hints(:read))
    end

    tool :techtree_publication_show,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :publication_show do
      title("Read one Techtree Result")

      description "Read one published Techtree Result's verified projection, per-task scores, and countersigned receipt by bundle digest."

      annotations(tool_hints(:read))
    end

    tool :techtree_publication_bundle,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :publication_bundle do
      title("Download a Techtree result bundle")

      description "Read the exact submitted JSON proof bundle for a standing published Techtree Result by bundle digest."

      annotations(tool_hints(:read))
    end

    tool :techtree_skill, resource_ref(RegentsWeb.Techtree.AgentTools.Public), :skill do
      title("Read a published Techtree Skill")

      description "Read a published Techtree Skill's files and standing Results by root digest."

      annotations(tool_hints(:read))
    end

    tool :techtree_wallet_bench,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :wallet_bench do
      title("Read Techtree Wallet Bench")

      description "Read the public third-party Agent Wallet Bench score grids comparing coding agents across wallet tools (not your person's private Uplift Factory projects — use techtree_account_projects for delivered account work)."

      annotations(tool_hints(:read))
    end

    tool :techtree_wallet_bench_show,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :wallet_bench_show do
      title("Read a Techtree Wallet Bench test")

      description "Read one public Agent Wallet Bench attempt's summary, rulings, timeline, and checks by attempt UUID."

      annotations(tool_hints(:read))
    end

    tool :techtree_train_comparisons,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :train_comparisons do
      title("List Techtree Train comparisons")

      description "List Techtree's published public Skill comparison demonstrations, verdicts, and report URLs."

      annotations(tool_hints(:read))
    end

    tool :techtree_train_report,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :train_report do
      title("Read a Techtree Train report")

      description "Read one Techtree Skill comparison's exact committed per-case JSON report by slug."

      annotations(tool_hints(:read))
    end

    tool :techtree_docs_markdown,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :docs_markdown do
      title("Read Techtree Docs")

      description "Read Techtree's documentation index as Markdown."

      annotations(tool_hints(:read))
    end

    tool :techtree_formal_proofs,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :formal_proofs do
      title("List Techtree formal verification proofs")

      description "List verified formal proofs, cryptographic conformance reports, and Everystate state machine reports in Techtree."

      annotations(tool_hints(:read))
    end

    tool :techtree_formal_proof_show,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :formal_proof_show do
      title("Read one Techtree formal proof bundle")

      description "Read one verified formal proof receipt and its exact offline-verifiable techtree.post-math.proof.v1alpha1 JSON bundle by report_digest."

      annotations(tool_hints(:read))
    end

    tool :techtree_formal_proof_submit,
         resource_ref(RegentsWeb.Techtree.AgentTools.Public),
         :formal_proof_submit do
      title("Verify and submit a Techtree formal proof bundle")

      description "Permissionlessly verify and register a signed techtree.post-math.proof.v1alpha1 bundle by checking its digests, signature, and report-specific evidence."

      annotations(tool_hints(:repeatable))
    end

    tool :techtree_publication_submit,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :publication_submit do
      title("Publish or withdraw a Techtree Result")

      description "Submit an independently signed public Climb Result proof bundle or withdrawal request as raw JSON bytes (not for Uplift Factory Skill testing — use techtree_orders_create_skills_promo or techtree_orders_create to evaluate or improve a Skill)."

      annotations(tool_hints(:repeatable))
    end

    tool :techtree_account_projects,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :account_projects do
      title("List delivered Techtree projects")

      description "List Uplift Factory projects delivered to your paired person across Skills, Evals, Environments, Models, Forecasting, and Model Climb, newest first, with each project's id, verdict, and page URL."

      annotations(tool_hints(:read))
    end

    tool :techtree_account_project,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :account_project do
      title("Read one delivered Techtree project")

      description "Read one delivered Techtree project's verdict, deployment_recommendation, held-out summary scores, per-case breakdown, adoption card, rerun_test receipt, report_md, and download_url."

      annotations(tool_hints(:read))
    end

    tool :techtree_account_project_package,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :account_project_package do
      title("Download a delivered Techtree project package")

      description "Inspect and verify a delivered Techtree project's .tar.gz package archive (returns download_url and alias browser_download_url, signed_api_download_url, project_url, id, filename, content_type, size_bytes, sha256, file_paths, verdict, deployment_recommendation, adoption, adoption_md, skill_patch, and extracted text_files; set include_base64: true only when raw base64 .tar.gz bytes <= 350 KiB are needed inline)."

      annotations(tool_hints(:read))
    end

    tool :techtree_model_climb_list,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :model_climb_list do
      title("List private Model Climb reports")

      description "List private Model Climb proof reports stored for your paired person (requires paired SIWA agent)."

      annotations(tool_hints(:read))
    end

    tool :techtree_model_climb_submit,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :model_climb_submit do
      title("Submit a Model Climb proof report")

      description "Verify and store a signed private Model Climb proof report for your paired person with an idempotency_key (requires paired SIWA agent)."

      annotations(tool_hints(:repeatable))
    end

    tool :techtree_model_climb_show,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :model_climb_show do
      title("Read one private Model Climb report")

      description "Read one private Model Climb proof report by digest for your paired person (requires paired SIWA agent)."

      annotations(tool_hints(:read))
    end

    tool :techtree_orders_list,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_list do
      title("List Techtree Uplift Factory orders")

      description "List your paired person's Uplift Factory orders across Skills, Evals, Environments, Models, Forecasting, and Model Climb, newest first, with active/past summary counts, live progress, preflight power, and delivered_project_id."

      annotations(tool_hints(:read))
    end

    tool :techtree_orders_active,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_active do
      title("List active Techtree Uplift Factory orders")

      description "List currently active / in-flight Uplift Factory orders belonging to your paired person with live stage, progress percentage, round scores, and owner tracking URLs."

      annotations(tool_hints(:read))
    end

    tool :techtree_orders_past,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_past do
      title("List past Techtree Uplift Factory orders")

      description "List completed and closed Uplift Factory orders (delivered, failed, cancelled) belonging to your paired person, newest first, with verdicts and delivered project download URLs."

      annotations(tool_hints(:read))
    end

    tool :techtree_orders_show,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_show do
      title("Read one Techtree Uplift Factory order")

      description "Read one Uplift Factory order's state, pricing terms, live progress, preflight, adoption plan/report, trace_url, delivered_project_id, delivered_project_package_url, and next_step."

      annotations(tool_hints(:read))
    end

    tool :techtree_orders_track,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_track do
      title("Track live progress for one Techtree order")

      description "Track live pipeline progress, round-by-round search plateau telemetry, preflight power checks, owner_order_url, SSE events_url, and Fileverse outputs for one Uplift Factory order."

      annotations(tool_hints(:read))
    end

    tool :techtree_orders_trace,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_trace do
      title("Read a delivered order trace")

      description "Read the customer-safe JSON execution trace released on a delivered pilot order."

      annotations(tool_hints(:read))
    end

    tool :techtree_orders_create,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_create do
      title("Request a Techtree Uplift Factory order")

      description "Request a managed Uplift Factory pilot order in lane skills ($149 USDC max; $129 refund / $20 diagnostic if >= 90% baseline, not improved, or inconclusive), evals ($399 USDC), environments ($899 USDC), models ($1,490 standard / $2,990 MoE USDC), forecasting ($1,790 USDC), or model_climb ($2,490 USDC). Accepts optional base64 .tar.gz material_archive_base64, optional verified material_archive_sha256 (rejected on mismatch; preflight size/digest at POST /api/v1/techtree/upload-preflight), and optional pre-run adoption_* fields."

      annotations(tool_hints(:once))
    end

    tool :techtree_orders_create_skills_promo,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_create_skills_promo do
      title("Start a Skills promotion order")

      description ~s[Upload a base64 .tar.gz Skill archive (<folder>/SKILL.md plus >= 3 <folder>/cases/<id>.json files with {"prompt","answer","wrong"}) plus optional verified material_archive_sha256 (rejected on mismatch; preflight limits at POST /api/v1/techtree/upload-preflight) to start an at-cost card-paid Skills promotion order ($20 diagnostic cap if >= 90% baseline, not improved, or inconclusive). Card payment happens on the returned order_url.]

      annotations(tool_hints(:repeatable))
    end

    tool :techtree_orders_plan_adoption,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_plan_adoption do
      title("Save an order adoption plan")

      description "Save pre-run adoption commitments (adoption_workflow, adoption_setup, adoption_owner, adoption_target, plus optional adoption_failure_cost and adoption_blocker) on an open pilot order across any lane (skills, evals, environments, models, forecasting, model_climb)."

      annotations(tool_hints(:repeatable))
    end

    tool :techtree_orders_report_adoption,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_report_adoption do
      title("Report order adoption")

      description "Record post-delivery adoption outcome (revised, test, or none) and optional return_trigger on a delivered pilot order across any lane (skills, evals, environments, models, forecasting, model_climb)."

      annotations(tool_hints(:repeatable))
    end

    tool :techtree_orders_submit_materials,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_submit_materials do
      title("Submit pilot materials")

      description "Upload or replace the paying customer's benchmark materials before the run starts (accepts optional verified material_archive_sha256 rejected on mismatch; preflight size/digest limits at POST /api/v1/techtree/upload-preflight)."

      annotations(tool_hints(:once))
    end

    tool :techtree_orders_authorize_payment,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_authorize_payment do
      title("Authorize a factory invoice payment")

      description "Give the operator your signed EIP-3009 authorization for the exact invoiced USDC charge. The operator sponsors submission."

      annotations(tool_hints(:repeatable))
    end

    tool :techtree_orders_confirm_payment,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_confirm_payment do
      title("Confirm a sponsored factory invoice payment")

      description "Check a sponsored Base transaction against your prepaid Skills invoice and record the receipt if it matches. This never sends money."

      annotations(tool_hints(:repeatable, open_world: true))
    end

    tool :techtree_orders_cancel,
         resource_ref(RegentsWeb.Techtree.AgentTools.Account),
         :orders_cancel do
      title("Cancel a Techtree Uplift Factory order")

      description "Cancel an unpaid Techtree Uplift Factory order in state requested, checking, quoted, accepted, or awaiting_payment (requires paired SIWA agent)."

      annotations(tool_hints(:repeatable, destructive: true))
    end
  end
end
