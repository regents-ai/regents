defmodule Regents.Techtree.Factory.Order do
  @moduledoc """
  One Uplift Factory job order in `techtree_app.job_orders`.

  A customer (signed-in human or paired SIWA agent) requests work in one of the
  six lanes (`:skills`, `:evals`, `:environments`, `:models`, `:forecasting`, `:model_climb`) with a bounded
  material archive (`<= 5 MiB` `.tar.gz`) and optional `Runbook` policy.

  The founder opens or adopts an intake, dispatches its frozen invoice, reviews
  the verified payment and submitted materials separately, then starts work
  with a lane-specific spending limit. The authenticated factory claims the
  approved upload and stages its report. Only a founder handoff creates the
  customer's delivered project. Historical quotes retain their original terms.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Factory,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshStateMachine, AshPhoenix],
    primary_read_warning?: false

  alias Regents.Account.Accounts.HumanAccount
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Factory.Order.{DeliverPackage, PrepareRequest}
  alias Regents.Techtree.Factory.{Runbook, SkillsPromo, SkillsX402Promo}
  alias Regents.Techtree.Projects.Project

  @pilot "skills-pilot-v2"
  @managed "skills-pilot-v3"
  @skills_promo "skills-pilot-card-v1"
  @skills_x402 "skills-pilot-x402-v1"
  @environments_uplift "environments-uplift-v1"
  @agent_bench "personal-agent-bench-v1"
  @trace_autofa "trace-autofa-v1"
  @codebase_rl "codebase-rl-v1"
  @self_serve_offers [
    @skills_x402,
    @environments_uplift,
    @agent_bench,
    @trace_autofa,
    @codebase_rl
  ]
  @managed_offers ~w(skills-pilot-v3 skills-pilot-x402-v1 environments-uplift-v1 personal-agent-bench-v1 trace-autofa-v1 codebase-rl-v1 evals-pilot-v3 environments-pilot-v3 models-pilot-v3 forecasting-pilot-v3 model-climb-pilot-v1)
  @base_pilots [@pilot | @managed_offers]
  @pilots [@skills_promo | @base_pilots]
  @refund_states [:not_due, :refund_due, :refund_submitted, :refunded, :refund_failed]
  @open_refundable_states [:awaiting_payment, :paid, :running, :awaiting_decision, :review]
  @lanes [:skills, :evals, :environments, :models, :forecasting, :model_climb]
  @legacy_states [
    :requested,
    :checking,
    :quoted,
    :paid,
    :running,
    :awaiting_decision,
    :review,
    :failed,
    :cancelled,
    :delivered
  ]
  @closed_states [:delivered, :failed, :refused, :expired, :cancelled]
  @refundable_states [:delivered, :failed, :cancelled]
  @adoption_statuses [
    revised: "Using the delivered result",
    test: "Using the test only",
    none: "Not using it"
  ]

  @lane_adoption_statuses %{
    skills: [
      revised: "Using the revised Skill",
      test: "Using the test only",
      none: "Not using it"
    ],
    evals: [
      revised: "Using the evaluation suite",
      test: "Using the test only",
      none: "Not using it"
    ],
    environments: [
      revised: "Using the delivered environment",
      test: "Using the test only",
      none: "Not using it"
    ],
    models: [
      revised: "Using the trained model",
      test: "Using the test only",
      none: "Not using it"
    ],
    forecasting: [
      revised: "Using the delivered forecaster",
      test: "Using the test only",
      none: "Not using it"
    ],
    model_climb: [
      revised: "Using the climbed model artifact",
      test: "Using the test only",
      none: "Not using it"
    ]
  }
  @cogs_max_cents 1000
  @x402_cogs_max_cents 2000
  @staff_fields [
    :handling_minutes,
    :enquiry_id,
    :trace_unavailable,
    :legacy_receipt_ref,
    :stripe_refund_reference,
    :stripe_charge_id,
    :stripe_synced_at,
    :pending_settlement_ref,
    :failure_accounting,
    :call_notes,
    :call_at,
    :staged_sha256,
    :staged_verdict,
    :trace_sha256,
    :cogs_cap_cents,
    :cogs_limit_cents,
    :manual_refund_note
  ]
  @founder Regents.Techtree.Factory.Order.Founder
  @pilot_cents 14_900

  @quote_fields "quote_amount, quote_scope, quote_expires_at, payment_reference"

  @public_fields [
    :id,
    :lane,
    :title,
    :success,
    :project_name,
    :state,
    :offer,
    :request_id,
    :payer_wallet,
    :treasury_wallet,
    :payment_log_index,
    :refund_cents,
    :refund_transaction_hash,
    :refund_log_index,
    :refunded_at,
    :accepted_max_cents,
    :amount_due_cents,
    :payment_transaction_hash,
    :quote_amount,
    :quote_scope,
    :quote_expires_at,
    :payment_reference,
    :customer_company,
    :customer_contact_name,
    :customer_contact_email,
    :adoption_workflow,
    :adoption_setup,
    :adoption_owner,
    :adoption_target,
    :adoption_failure_cost,
    :adoption_blocker,
    :adoption_status,
    :return_trigger,
    :adoption_reported_at,
    :agent_wallet,
    :runbook,
    :material_sha256,
    :material_size,
    :requested_at,
    :checking_at,
    :quoted_at,
    :paid_at,
    :payment_authorized_at,
    :invoice_sent_at,
    :payment_approved_at,
    :materials_approved_at,
    :started_at,
    :staged_at,
    :handoff_explanation,
    :include_trace,
    :model_tier,
    :diagnostic_fee_cents,
    :commercial_terms,
    :claimed_at,
    :delivered_at,
    :refused_at,
    :expired_at,
    :cancelled_at,
    :external_job_id,
    :human_account_id,
    :delivered_project_id,
    :preferred_model,
    :collateral_urls,
    :input_fileverse_ddoc_id,
    :input_fileverse_url,
    :input_fileverse_sync_status,
    :output_fileverse_ddoc_id,
    :output_fileverse_url,
    :output_fileverse_sync_status,
    :live_progress,
    :payment_rail,
    :stripe_checkout_session_id,
    :stripe_payment_intent_id,
    :stripe_expires_at,
    :refund_state,
    :disputed_at
  ]

  postgres do
    table "job_orders"
    schema("techtree_app")
    repo(Regents.Repo)

    migration_defaults(
      runbook: "fragment(\"'{}'::jsonb\")",
      collateral_urls: "fragment(\"'{}'::text[]\")",
      live_progress: "fragment(\"'{}'::jsonb\")"
    )

    check_constraints do
      check_constraint(:quote_amount, "quote_whole",
        check:
          "num_nulls(#{@quote_fields}) = 4 OR (num_nulls(#{@quote_fields}) = 0 AND quote_amount > 0)",
        message: "is set whole or not at all"
      )

      check_constraint(:refund_state, "job_orders_refund_state_check",
        check:
          "refund_state IN ('not_due', 'refund_due', 'refund_submitted', 'refunded', 'refund_failed')",
        message: "must be a valid refund state"
      )
    end

    custom_indexes do
      index([:quote_expires_at], where: "state = 'quoted'")
      index([:state, :paid_at], where: "state = 'paid'")

      index([:payment_transaction_hash],
        unique: true,
        where: "offer = 'skills-pilot-x402-v1' AND payment_transaction_hash IS NOT NULL",
        name: "job_orders_x402_skills_payment_tx_unique"
      )

      index([:payment_transaction_hash],
        unique: true,
        where:
          "payment_transaction_hash IS NOT NULL AND offer IN ('skills-pilot-x402-v1', 'environments-uplift-v1')",
        name: "job_orders_self_serve_payment_tx_uidx"
      )

      index([:payment_transaction_hash],
        unique: true,
        where: "payment_transaction_hash IS NOT NULL AND offer = 'personal-agent-bench-v1'",
        name: "job_orders_agent_bench_payment_tx_uidx"
      )

      index([:payment_transaction_hash],
        unique: true,
        where: "payment_transaction_hash IS NOT NULL AND offer = 'trace-autofa-v1'",
        name: "job_orders_trace_autofa_payment_tx_uidx"
      )

      index([:stripe_checkout_session_id],
        unique: true,
        where: "stripe_checkout_session_id IS NOT NULL",
        name: "job_orders_stripe_session_uidx"
      )

      index([:stripe_payment_intent_id],
        unique: true,
        where: "stripe_payment_intent_id IS NOT NULL",
        name: "job_orders_stripe_pi_uidx"
      )

      index([:request_id],
        unique: true,
        where:
          "human_account_id IS NULL AND request_id IS NOT NULL AND state NOT IN ('cancelled', 'expired')",
        name: "job_orders_callless_request_id_uidx"
      )

      index([:state, :refund_state, :payment_rail],
        where:
          "payment_rail = 'stripe_checkout' AND (state = 'awaiting_payment' OR refund_state IN ('refund_due', 'refund_submitted'))",
        name: "job_orders_stripe_sweep_idx"
      )
    end
  end

  state_machine do
    initial_states([:requested, :awaiting_payment, :intake, :paid])
    default_initial_state(:requested)
    extra_states([:awaiting_decision, :accepted])

    transitions do
      transition(:check, from: :requested, to: :checking)
      transition(:set_quote, from: [:requested, :checking], to: :quoted)
      transition(:refuse, from: [:requested, :checking], to: :refused)

      transition(:cancel,
        from: [:requested, :checking, :quoted, :accepted, :awaiting_payment],
        to: :cancelled
      )

      transition(:adopt_pilot, from: [:requested, :checking], to: :intake)
      transition(:send_pilot_invoice, from: :intake, to: :awaiting_payment)
      transition(:quote_skills_promo, from: :intake, to: :awaiting_payment)
      transition(:start_pilot, from: [:awaiting_payment, :paid], to: :paid)
      transition(:complete_x402_skills_order, from: :awaiting_payment, to: :paid)
      transition(:complete_stripe_order, from: :awaiting_payment, to: :paid)
      transition(:cancel_stripe_order_for_refund, from: @open_refundable_states, to: :cancelled)
      transition(:cancel_unsettled_x402_order, from: :awaiting_payment, to: :cancelled)
      transition(:expire_self_serve_reservation, from: :awaiting_payment, to: :expired)
      transition(:record_cancelled_stripe_payment, from: [:cancelled, :expired], to: :cancelled)
      transition(:end_prepaid_pilot, from: [:awaiting_payment, :paid], to: :cancelled)
      transition(:stage_pilot, from: [:running, :awaiting_decision], to: :review)
      transition(:release_pilot, from: :review, to: :delivered)
      transition(:record_legacy_payment, from: :quoted, to: :paid)
      transition(:mark_paid, from: :quoted, to: :paid)
      transition(:expire, from: :quoted, to: :expired)
      transition(:claim, from: :paid, to: :running)
      transition(:fail, from: [:paid, :running, :awaiting_decision], to: :failed)

      transition(:issue_manual_refund,
        from: [
          :awaiting_payment,
          :paid,
          :running,
          :awaiting_decision,
          :review,
          :delivered,
          :failed,
          :cancelled
        ],
        to: [:delivered, :failed, :cancelled]
      )
    end
  end

  actions do
    create :request do
      accept [
        :lane,
        :title,
        :success,
        :project_name,
        :customer_company,
        :customer_contact_name,
        :customer_contact_email,
        :adoption_workflow,
        :adoption_setup,
        :adoption_owner,
        :adoption_target,
        :adoption_failure_cost,
        :adoption_blocker,
        :runbook
      ]

      argument :request_id, :uuid
      argument :payer_wallet, :string
      argument :offer, :string
      argument :accepted_max_cents, :integer
      argument :material_archive_base64, :string, allow_nil?: true, sensitive?: true

      change {RegentAgents.RequirePairing, repo: Regents.Repo}
      change PrepareRequest
    end

    create :open_pilot do
      accept [
        :title,
        :success,
        :customer_company,
        :customer_contact_name,
        :customer_contact_email,
        :enquiry_id
      ]

      argument :human_account_id, :integer
      argument :request_id, :uuid
      argument :payer_wallet, :string
      argument :lane, :atom, constraints: [one_of: @lanes], default: :skills
      argument :model_tier, :string
      argument :diagnostic_fee_cents, :integer
      change Regents.Techtree.Factory.Order.OpenPilot
      change Regents.Techtree.Factory.Order.PriceOffer
      change transition_state(:intake)
    end

    create :request_skills_promo do
      accept []
      argument :request_id, :uuid, allow_nil?: false
      argument :material_archive, :binary, allow_nil?: false, sensitive?: true
      argument :preferred_model, :string, allow_nil?: true
      argument :target_effort, :string, allow_nil?: true
      argument :synthesize_env, :boolean, allow_nil?: true, default: false
      argument :repo_url, :string, allow_nil?: true
      change {RegentAgents.RequirePairing, repo: Regents.Repo}
      change set_attribute(:lane, :skills)
      change set_attribute(:offer, @skills_promo)
      change set_attribute(:title, "Improve a Skill")
      change set_attribute(:success, "A verified improvement on held-out Skill examples.")
      change set_attribute(:request_id, arg(:request_id))
      change &SkillsPromo.prepare/2
      change transition_state(:intake)
    end

    create :create_x402_skills_order do
      accept [
        :title,
        :success,
        :customer_company,
        :customer_contact_name,
        :customer_contact_email,
        :adoption_workflow,
        :adoption_setup,
        :adoption_owner,
        :adoption_target,
        :adoption_failure_cost,
        :adoption_blocker,
        :preferred_model,
        :model_tier,
        :collateral_urls,
        :agent_wallet,
        :input_fileverse_ddoc_id,
        :input_fileverse_url,
        :input_fileverse_sync_status,
        :request_id,
        :human_account_id
      ]

      argument :payer_wallet, :string, allow_nil?: false
      argument :treasury_wallet, :string, allow_nil?: false
      argument :payment_transaction_hash, :string, allow_nil?: false
      argument :payment_log_index, :integer, default: 0, constraints: [min: 0]
      argument :payment_reference, :string, constraints: [max_length: 120]
      argument :request_digest, :string, constraints: [max_length: 120]
      argument :material_archive, :binary, allow_nil?: false, sensitive?: true
      argument :material_sha256, :string, allow_nil?: false
      argument :material_size, :integer, allow_nil?: false
      argument :price_cents, :integer, constraints: [min: 1]
      argument :diagnostic_fee_cents, :integer, constraints: [min: 0]
      argument :target_effort, :string, allow_nil?: true
      argument :env_mode, :string, allow_nil?: true
      argument :repo_url, :string, allow_nil?: true
      argument :case_format, :string, allow_nil?: true
      argument :webhook_url, :string, allow_nil?: true

      argument :lane, :atom,
        constraints: [one_of: [:skills, :environments, :evals, :models]],
        default: :skills

      argument :offer, :string, constraints: [max_length: 80], default: @skills_x402
      argument :payment_rail, :string, constraints: [max_length: 40]
      argument :cogs_cap_cents, :integer, constraints: [min: 1, max: 25_000]
      validate one_of(:offer, @self_serve_offers)

      change fn changeset, _context ->
        now = DateTime.utc_now()
        now_iso = now |> DateTime.truncate(:second) |> DateTime.to_iso8601()

        tx_hash =
          changeset |> Ash.Changeset.get_argument(:payment_transaction_hash) |> String.downcase()

        log_index = Ash.Changeset.get_argument(changeset, :payment_log_index) || 0

        payment_ref =
          case Ash.Changeset.get_argument(changeset, :payment_reference) do
            ref when is_binary(ref) and ref != "" -> ref
            _ -> "base:x402:usdc:" <> tx_hash
          end

        price_cents =
          Ash.Changeset.get_argument(changeset, :price_cents) || SkillsX402Promo.price_cents()

        price_usdc = SkillsX402Promo.price_usdc(price_cents)

        initial_progress = %{
          "stage" => "paid",
          "message" => "Payment settled ($#{price_usdc} USDC). Queued for Uplift Factory pickup.",
          "updated_at" => now_iso,
          "events" => [
            %{
              "stage" => "paid",
              "message" => "Payment settled ($#{price_usdc} USDC).",
              "at" => now_iso
            }
          ]
        }

        changeset
        |> apply_x402_skills_base_attributes(now, payment_ref, initial_progress)
        |> Ash.Changeset.force_change_attribute(:payment_transaction_hash, tx_hash)
        |> Ash.Changeset.force_change_attribute(:payment_log_index, log_index)
        |> Ash.Changeset.force_change_attribute(:paid_at, now)
        |> Ash.Changeset.force_change_attribute(:started_at, now)
        |> Ash.Changeset.force_change_attribute(:payment_approved_at, now)
        |> Ash.Changeset.force_change_attribute(:materials_approved_at, now)
      end

      change transition_state(:paid)
    end

    create :prepare_x402_skills_order do
      accept [
        :title,
        :success,
        :customer_company,
        :customer_contact_name,
        :customer_contact_email,
        :adoption_workflow,
        :adoption_setup,
        :adoption_owner,
        :adoption_target,
        :adoption_failure_cost,
        :adoption_blocker,
        :preferred_model,
        :model_tier,
        :collateral_urls,
        :agent_wallet,
        :input_fileverse_ddoc_id,
        :input_fileverse_url,
        :input_fileverse_sync_status,
        :request_id,
        :human_account_id
      ]

      argument :payer_wallet, :string, allow_nil?: false
      argument :treasury_wallet, :string, allow_nil?: false
      argument :payment_reference, :string, allow_nil?: false, constraints: [max_length: 120]
      argument :request_digest, :string, constraints: [max_length: 120]
      argument :material_archive, :binary, allow_nil?: false, sensitive?: true
      argument :material_sha256, :string, allow_nil?: false
      argument :material_size, :integer, allow_nil?: false
      argument :price_cents, :integer, constraints: [min: 1]
      argument :diagnostic_fee_cents, :integer, constraints: [min: 0]
      argument :target_effort, :string, allow_nil?: true
      argument :env_mode, :string, allow_nil?: true
      argument :repo_url, :string, allow_nil?: true
      argument :case_format, :string, allow_nil?: true
      argument :webhook_url, :string, allow_nil?: true

      argument :lane, :atom,
        constraints: [one_of: [:skills, :environments, :evals, :models]],
        default: :skills

      argument :offer, :string, constraints: [max_length: 80], default: @skills_x402
      argument :payment_rail, :string, constraints: [max_length: 40]
      argument :cogs_cap_cents, :integer, constraints: [min: 1, max: 25_000]
      validate one_of(:offer, @self_serve_offers)

      change fn changeset, _context ->
        now = DateTime.utc_now()
        now_iso = now |> DateTime.truncate(:second) |> DateTime.to_iso8601()
        payment_ref = Ash.Changeset.get_argument(changeset, :payment_reference)

        price_cents =
          Ash.Changeset.get_argument(changeset, :price_cents) || SkillsX402Promo.price_cents()

        price_usdc = SkillsX402Promo.price_usdc(price_cents)

        initial_progress = %{
          "stage" => "awaiting_payment",
          "message" => "Order reserved; awaiting x402 settlement ($#{price_usdc} USDC).",
          "updated_at" => now_iso,
          "events" => [
            %{
              "stage" => "awaiting_payment",
              "message" => "Order reserved before x402 settlement ($#{price_usdc} USDC).",
              "at" => now_iso
            }
          ]
        }

        apply_x402_skills_base_attributes(changeset, now, payment_ref, initial_progress)
      end

      change transition_state(:awaiting_payment)
    end

    create :prepare_stripe_order do
      accept [
        :title,
        :success,
        :customer_company,
        :customer_contact_name,
        :customer_contact_email,
        :adoption_workflow,
        :adoption_setup,
        :adoption_owner,
        :adoption_target,
        :adoption_failure_cost,
        :adoption_blocker,
        :preferred_model,
        :model_tier,
        :collateral_urls,
        :agent_wallet,
        :request_id,
        :human_account_id
      ]

      argument :lane, :atom,
        constraints: [one_of: [:skills, :environments, :evals, :models]],
        default: :skills

      argument :offer, :string, constraints: [max_length: 80], default: @skills_x402
      argument :material_archive, :binary, allow_nil?: false, sensitive?: true
      argument :material_sha256, :string, allow_nil?: false
      argument :material_size, :integer, allow_nil?: false
      argument :price_cents, :integer, allow_nil?: false, constraints: [min: 1]
      argument :diagnostic_fee_cents, :integer, default: 0, constraints: [min: 0]
      argument :cogs_cap_cents, :integer, constraints: [min: 1, max: 25_000]
      argument :stripe_expires_at, :utc_datetime_usec, allow_nil?: false
      argument :target_effort, :string, allow_nil?: true
      argument :env_mode, :string, allow_nil?: true
      argument :repo_url, :string, allow_nil?: true
      argument :case_format, :string, allow_nil?: true
      argument :webhook_url, :string, allow_nil?: true

      change fn changeset, _context ->
        now = DateTime.utc_now()
        now_iso = now |> DateTime.truncate(:second) |> DateTime.to_iso8601()
        lane = Ash.Changeset.get_argument(changeset, :lane) || :skills
        offer = Ash.Changeset.get_argument(changeset, :offer) || @skills_x402
        catalog_lane = Regents.Techtree.Billing.SelfServe.lane_for_offer(offer) || lane
        price_cents = Ash.Changeset.get_argument(changeset, :price_cents)

        diag_cents =
          min(Ash.Changeset.get_argument(changeset, :diagnostic_fee_cents) || 0, price_cents)

        cogs_cap =
          Ash.Changeset.get_argument(changeset, :cogs_cap_cents) ||
            default_cogs_cap_for_lane(catalog_lane)

        cogs_limit = max_cogs_limit_for_lane(catalog_lane)
        expires_at = Ash.Changeset.get_argument(changeset, :stripe_expires_at)
        price_str = SkillsX402Promo.format_cents_usdc(price_cents)

        default_title =
          case catalog_lane do
            :environments -> "Environment Uplift"
            :trace_autofa -> "Trace Failure Analysis"
            :codebase_rl -> "Tier 1 Codebase RL"
            :evals -> "Personal Agent Setup Judgment"
            _ -> "Improve a Skill"
          end

        default_success =
          case catalog_lane do
            :environments ->
              "A verified, runnable environment with oracle=1.0 and nop=0.0 checks."

            :trace_autofa ->
              "Automated Failure Analysis (NVIDIA AutoFA 53-leaf taxonomy, cheating preflight, AST-audited detectors, and Techtree uplift routing)."

            :codebase_rl ->
              "A verified chronological held-out mean@8 / pass@8 uplift via offline Harbor Repo2RLEnv tasks and inline-audited async Dr.GRPO LoRA."

            :evals ->
              "A deterministic Personal Agent Setup Judgment against personal-agent-bench R1-R13 traps."

            _ ->
              "A verified improvement on held-out Skill examples."
          end

        prefix =
          case catalog_lane do
            :environments -> "stripe-env-"
            :trace_autofa -> "stripe-trace-autofa-"
            :codebase_rl -> "stripe-codebase-rl-"
            :evals -> "stripe-agent-bench-"
            _ -> "stripe-skills-"
          end

        project_name = prefix <> (:crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower))
        bytes = Ash.Changeset.get_argument(changeset, :material_archive)
        sha = Ash.Changeset.get_argument(changeset, :material_sha256)
        size = Ash.Changeset.get_argument(changeset, :material_size)

        initial_progress = %{
          "stage" => "awaiting_payment",
          "message" => "Order reserved; awaiting Stripe Checkout ($#{price_str} USD).",
          "updated_at" => now_iso,
          "events" => [
            %{
              "stage" => "awaiting_payment",
              "message" => "Stripe Checkout session reserved ($#{price_str} USD).",
              "at" => now_iso
            }
          ]
        }

        changeset
        |> Ash.Changeset.force_change_attribute(:offer, offer)
        |> Ash.Changeset.force_change_attribute(:lane, lane)
        |> Ash.Changeset.force_change_attribute(:payment_rail, "stripe_checkout")
        |> Ash.Changeset.force_change_attribute(
          :title,
          trimmed_attribute_or_default(changeset, :title, default_title)
        )
        |> Ash.Changeset.force_change_attribute(
          :success,
          trimmed_attribute_or_default(changeset, :success, default_success)
        )
        |> Ash.Changeset.force_change_attribute(:project_name, project_name)
        |> Ash.Changeset.force_change_attribute(:accepted_max_cents, price_cents)
        |> Ash.Changeset.force_change_attribute(:diagnostic_fee_cents, diag_cents)
        |> Ash.Changeset.force_change_attribute(:cogs_cap_cents, cogs_cap)
        |> Ash.Changeset.force_change_attribute(:cogs_limit_cents, cogs_limit)
        |> Ash.Changeset.force_change_attribute(:quote_amount, price_cents * 10_000)
        |> Ash.Changeset.force_change_attribute(
          :quote_scope,
          Regents.Techtree.Billing.SelfServe.description(catalog_lane, price_cents)
        )
        |> Ash.Changeset.force_change_attribute(:quote_expires_at, expires_at)
        |> Ash.Changeset.force_change_attribute(
          :payment_reference,
          "pending:stripe:" <> Ecto.UUID.generate()
        )
        |> Ash.Changeset.force_change_attribute(:stripe_expires_at, expires_at)
        |> Ash.Changeset.force_change_attribute(:invoice_sent_at, now)
        |> Ash.Changeset.force_change_attribute(:runbook, %Runbook{
          mode: :auto,
          auto_deliver: false,
          max_gpu_cents: cogs_cap,
          default_gpu: :auto,
          default_learning_rate: 0.0002,
          default_training_mode: :sft,
          target_effort: Ash.Changeset.get_argument(changeset, :target_effort),
          env_mode: Ash.Changeset.get_argument(changeset, :env_mode),
          repo_url: Ash.Changeset.get_argument(changeset, :repo_url),
          case_format: Ash.Changeset.get_argument(changeset, :case_format),
          webhook_url: Ash.Changeset.get_argument(changeset, :webhook_url)
        })
        |> Ash.Changeset.force_change_attribute(:material_archive, bytes)
        |> Ash.Changeset.force_change_attribute(:material_sha256, sha)
        |> Ash.Changeset.force_change_attribute(:material_size, size)
        |> Ash.Changeset.force_change_attribute(:live_progress, initial_progress)
        |> Ash.Changeset.force_change_attribute(
          :commercial_terms,
          Regents.Techtree.Billing.SelfServe.terms(catalog_lane, price_cents, diag_cents)
        )
      end

      change transition_state(:awaiting_payment)
    end

    update :attach_stripe_checkout_session do
      accept [
        :stripe_checkout_session_id,
        :stripe_payment_link,
        :payment_reference,
        :stripe_expires_at
      ]

      require_attributes [:stripe_checkout_session_id, :stripe_payment_link, :payment_reference]
      change filter(expr(state == :awaiting_payment and is_nil(paid_at)))
    end

    update :complete_stripe_order do
      accept [
        :payment_reference,
        :stripe_checkout_session_id,
        :stripe_payment_intent_id,
        :stripe_charge_id,
        :stripe_synced_at
      ]

      require_attributes [:payment_reference, :stripe_checkout_session_id]
      require_atomic? false
      validate one_of(:offer, @self_serve_offers)
      validate attribute_equals(:state, :awaiting_payment)
      validate absent(:paid_at)

      change filter(
               expr(
                 offer in ^@self_serve_offers and state == :awaiting_payment and is_nil(paid_at)
               )
             )

      change fn changeset, _context ->
        now = DateTime.utc_now()
        now_iso = now |> DateTime.truncate(:second) |> DateTime.to_iso8601()
        order = changeset.data
        price_str = SkillsX402Promo.format_cents_usdc(order.accepted_max_cents || 100)

        existing_events =
          case order.live_progress do
            %{"events" => events} when is_list(events) -> events
            _ -> []
          end

        paid_event = %{
          "stage" => "paid",
          "message" => "Stripe payment settled ($#{price_str} USD).",
          "at" => now_iso
        }

        updated_progress =
          (order.live_progress || %{})
          |> Map.put("stage", "paid")
          |> Map.put(
            "message",
            "Stripe payment settled ($#{price_str} USD). Queued for Uplift Factory pickup."
          )
          |> Map.put("updated_at", now_iso)
          |> Map.put("events", Enum.take(existing_events ++ [paid_event], -25))

        changeset
        |> Ash.Changeset.force_change_attribute(:payment_rail, "stripe_checkout")
        |> Ash.Changeset.force_change_attribute(:paid_at, now)
        |> Ash.Changeset.force_change_attribute(:started_at, now)
        |> Ash.Changeset.force_change_attribute(:payment_approved_at, now)
        |> Ash.Changeset.force_change_attribute(:materials_approved_at, now)
        |> Ash.Changeset.force_change_attribute(:refund_state, :not_due)
        |> Ash.Changeset.force_change_attribute(:live_progress, updated_progress)
      end

      change transition_state(:paid), always_atomic?: true
    end

    update :record_cancelled_stripe_payment do
      accept [
        :payment_reference,
        :stripe_checkout_session_id,
        :stripe_payment_intent_id,
        :stripe_charge_id,
        :stripe_synced_at
      ]

      argument :refund_cents, :integer, allow_nil?: false, constraints: [min: 1]
      require_atomic? false
      validate one_of(:state, [:cancelled, :expired])
      validate absent(:paid_at)
      change filter(expr(state in [:cancelled, :expired] and is_nil(paid_at)))

      change fn changeset, _context ->
        now = DateTime.utc_now()
        now_iso = now |> DateTime.truncate(:second) |> DateTime.to_iso8601()
        order = changeset.data
        refund_cents = Ash.Changeset.get_argument(changeset, :refund_cents)
        refund_str = SkillsX402Promo.format_cents_usdc(refund_cents)

        existing_events =
          case order.live_progress do
            %{"events" => events} when is_list(events) -> events
            _ -> []
          end

        event = %{
          "stage" => "refund_due",
          "message" =>
            "Late Stripe payment ($#{refund_str} USD) received after close; automatic refund queued.",
          "at" => now_iso
        }

        updated_progress =
          (order.live_progress || %{})
          |> Map.put("stage", "refund_due")
          |> Map.put("message", "Late Stripe payment received after order closed; refund queued.")
          |> Map.put("updated_at", now_iso)
          |> Map.put("events", Enum.take(existing_events ++ [event], -25))

        changeset
        |> Ash.Changeset.force_change_attribute(:payment_rail, "stripe_checkout")
        |> Ash.Changeset.force_change_attribute(:paid_at, now)
        |> Ash.Changeset.force_change_attribute(:cancelled_at, order.cancelled_at || now)
        |> Ash.Changeset.force_change_attribute(:refund_cents, refund_cents)
        |> Ash.Changeset.force_change_attribute(:amount_due_cents, 0)
        |> Ash.Changeset.force_change_attribute(:refund_state, :refund_due)
        |> Ash.Changeset.force_change_attribute(:live_progress, updated_progress)
      end

      change transition_state(:cancelled), always_atomic?: true
    end

    update :sync_stripe_metadata do
      accept [:stripe_synced_at, :stripe_charge_id]
    end

    update :mark_stripe_refund_submitted do
      accept [:stripe_refund_reference]
      validate one_of(:state, @refundable_states)
      validate present(:paid_at)
      validate absent(:refunded_at)

      change filter(
               expr(state in ^@refundable_states and not is_nil(paid_at) and is_nil(refunded_at))
             )

      change set_attribute(:refund_state, :refund_submitted)
    end

    update :mark_stripe_refunded do
      accept [:stripe_refund_reference, :refund_cents, :stripe_synced_at]
      validate one_of(:state, @refundable_states)
      validate present(:paid_at)
      change filter(expr(state in ^@refundable_states and not is_nil(paid_at)))
      change set_attribute(:refund_state, :refunded)

      change atomic_update(
               :refunded_at,
               expr(if(is_nil(refunded_at), do: now(), else: refunded_at))
             )
    end

    update :mark_stripe_refund_failed do
      accept [:stripe_refund_reference, :stripe_synced_at]
      validate one_of(:state, @refundable_states)
      validate present(:paid_at)
      validate absent(:refunded_at)
      change set_attribute(:refund_state, :refund_failed)
    end

    update :cancel_stripe_order_for_refund do
      accept []
      validate one_of(:state, @open_refundable_states)
      validate present(:paid_at)
      validate absent(:refunded_at)
      validate attribute_equals(:payment_rail, "stripe_checkout")

      change filter(
               expr(
                 state in ^@open_refundable_states and not is_nil(paid_at) and
                   is_nil(refunded_at) and payment_rail == "stripe_checkout"
               )
             )

      change transition_state(:cancelled)
      change atomic_update(:cancelled_at, expr(now()))
      change atomic_update(:amount_due_cents, expr(0))

      change atomic_update(
               :refund_cents,
               expr(
                 if(is_nil(refund_cents) or refund_cents <= 0,
                   do: accepted_max_cents,
                   else: refund_cents
                 )
               )
             )

      change set_attribute(:refund_state, :refund_due)
    end

    update :record_dispute_state do
      accept [:disputed_at, :stripe_synced_at]
      argument :dispute_note, :string
      require_atomic? false

      change fn changeset, _context ->
        now_iso = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
        order = changeset.data
        note = Ash.Changeset.get_argument(changeset, :dispute_note) || "Stripe dispute recorded."

        existing_events =
          case order.live_progress do
            %{"events" => events} when is_list(events) -> events
            _ -> []
          end

        event = %{"stage" => "disputed", "message" => note, "at" => now_iso}

        updated_progress =
          (order.live_progress || %{})
          |> Map.put("stage", "disputed")
          |> Map.put("message", note)
          |> Map.put("updated_at", now_iso)
          |> Map.put("events", Enum.take(existing_events ++ [event], -25))

        Ash.Changeset.force_change_attribute(changeset, :live_progress, updated_progress)
      end
    end

    update :expire_self_serve_reservation do
      accept [:stripe_synced_at]
      argument :reason, :string, default: "Unpaid order reservation expired."
      require_atomic? false
      validate one_of(:offer, @self_serve_offers)
      validate attribute_equals(:state, :awaiting_payment)
      validate absent(:paid_at)

      change filter(
               expr(
                 offer in ^@self_serve_offers and state == :awaiting_payment and is_nil(paid_at)
               )
             )

      change fn changeset, _context ->
        now = DateTime.utc_now()
        now_iso = now |> DateTime.truncate(:second) |> DateTime.to_iso8601()
        order = changeset.data
        reason = Ash.Changeset.get_argument(changeset, :reason)

        existing_events =
          case order.live_progress do
            %{"events" => events} when is_list(events) -> events
            _ -> []
          end

        event = %{"stage" => "expired", "message" => reason, "at" => now_iso}

        updated_progress =
          (order.live_progress || %{})
          |> Map.put("stage", "expired")
          |> Map.put("message", reason)
          |> Map.put("updated_at", now_iso)
          |> Map.put("events", Enum.take(existing_events ++ [event], -25))

        changeset
        |> Ash.Changeset.force_change_attribute(:expired_at, now)
        |> Ash.Changeset.force_change_attribute(:live_progress, updated_progress)
      end

      change transition_state(:expired), always_atomic?: true
    end

    update :complete_x402_skills_order do
      accept []
      require_atomic? false

      argument :payment_transaction_hash, :string, allow_nil?: false
      argument :payment_log_index, :integer, default: 0, constraints: [min: 0]
      argument :payment_reference, :string, constraints: [max_length: 120]
      argument :payment_rail, :string, constraints: [max_length: 40]
      argument :payer_wallet, :string
      argument :agent_wallet, :string
      argument :human_account_id, :integer

      validate one_of(:offer, @self_serve_offers)
      validate attribute_equals(:state, :awaiting_payment)
      validate absent(:paid_at)

      change filter(
               expr(
                 offer in ^@self_serve_offers and state == :awaiting_payment and is_nil(paid_at)
               )
             )

      change fn changeset, _context ->
        now = DateTime.utc_now()
        now_iso = now |> DateTime.truncate(:second) |> DateTime.to_iso8601()
        order = changeset.data

        tx_hash =
          changeset |> Ash.Changeset.get_argument(:payment_transaction_hash) |> String.downcase()

        log_index = Ash.Changeset.get_argument(changeset, :payment_log_index) || 0

        payment_ref =
          case Ash.Changeset.get_argument(changeset, :payment_reference) do
            ref when is_binary(ref) and ref != "" -> ref
            _ -> "base:x402:usdc:" <> tx_hash
          end

        payer_override =
          case Ash.Changeset.get_argument(changeset, :payer_wallet) do
            w when is_binary(w) and w != "" -> String.downcase(String.trim(w))
            _ -> nil
          end

        agent_wallet_override =
          case Ash.Changeset.get_argument(changeset, :agent_wallet) do
            w when is_binary(w) and w != "" -> String.downcase(String.trim(w))
            _ -> payer_override
          end

        human_account_override = Ash.Changeset.get_argument(changeset, :human_account_id)

        price_cents = order.accepted_max_cents || SkillsX402Promo.price_cents()
        price_usdc = SkillsX402Promo.price_usdc(price_cents)

        existing_events =
          case order.live_progress do
            %{"events" => events} when is_list(events) -> events
            _ -> []
          end

        paid_event = %{
          "stage" => "paid",
          "message" => "Payment settled ($#{price_usdc} USDC).",
          "at" => now_iso
        }

        updated_progress =
          (order.live_progress || %{})
          |> Map.put("stage", "paid")
          |> Map.put(
            "message",
            "Payment settled ($#{price_usdc} USDC). Queued for Uplift Factory pickup."
          )
          |> Map.put("updated_at", now_iso)
          |> Map.put("events", Enum.take(existing_events ++ [paid_event], -25))

        changeset =
          changeset
          |> Ash.Changeset.force_change_attribute(:payment_transaction_hash, tx_hash)
          |> Ash.Changeset.force_change_attribute(:payment_log_index, log_index)
          |> Ash.Changeset.force_change_attribute(:payment_reference, payment_ref)
          |> Ash.Changeset.force_change_attribute(:paid_at, now)
          |> Ash.Changeset.force_change_attribute(:started_at, now)
          |> Ash.Changeset.force_change_attribute(:payment_approved_at, now)
          |> Ash.Changeset.force_change_attribute(:materials_approved_at, now)
          |> Ash.Changeset.force_change_attribute(:live_progress, updated_progress)

        changeset =
          if is_nil(order.human_account_id) and is_integer(human_account_override),
            do:
              Ash.Changeset.force_change_attribute(
                changeset,
                :human_account_id,
                human_account_override
              ),
            else: changeset

        changeset =
          if is_binary(Ash.Changeset.get_argument(changeset, :payment_rail)) do
            Ash.Changeset.force_change_attribute(
              changeset,
              :payment_rail,
              Ash.Changeset.get_argument(changeset, :payment_rail)
            )
          else
            changeset
          end

        changeset =
          if is_binary(payer_override),
            do: Ash.Changeset.force_change_attribute(changeset, :payer_wallet, payer_override),
            else: changeset

        if is_binary(agent_wallet_override) and
             (is_nil(order.agent_wallet) or
                order.agent_wallet == "0x" <> String.duplicate("0", 40)) do
          Ash.Changeset.force_change_attribute(changeset, :agent_wallet, agent_wallet_override)
        else
          changeset
        end
      end

      change transition_state(:paid), always_atomic?: true
    end

    update :record_pending_x402_tx_hash do
      accept []
      require_atomic? false

      argument :payment_transaction_hash, :string, allow_nil?: false
      argument :pending_settlement_ref, :string

      validate one_of(:offer, @self_serve_offers)
      validate attribute_equals(:state, :awaiting_payment)
      validate absent(:paid_at)

      change filter(
               expr(
                 offer in ^@self_serve_offers and state == :awaiting_payment and is_nil(paid_at)
               )
             )

      change fn changeset, _context ->
        tx_hash =
          changeset |> Ash.Changeset.get_argument(:payment_transaction_hash) |> String.downcase()

        pending_ref = Ash.Changeset.get_argument(changeset, :pending_settlement_ref)

        changeset
        |> Ash.Changeset.force_change_attribute(:payment_transaction_hash, tx_hash)
        |> maybe_force_change_attribute(:pending_settlement_ref, pending_ref)
      end
    end

    update :cancel_unsettled_x402_order do
      accept []
      require_atomic? false

      validate one_of(:offer, @self_serve_offers)
      validate attribute_equals(:state, :awaiting_payment)
      validate absent(:paid_at)

      change filter(
               expr(
                 offer in ^@self_serve_offers and state == :awaiting_payment and is_nil(paid_at)
               )
             )

      change fn changeset, _context ->
        Ash.Changeset.before_action(changeset, fn changeset ->
          case lock_for_update!(changeset.domain, changeset.data.id) do
            %{state: :awaiting_payment, paid_at: nil} = order ->
              now = DateTime.utc_now()
              now_iso = now |> DateTime.truncate(:second) |> DateTime.to_iso8601()

              existing_events =
                case order.live_progress do
                  %{"events" => events} when is_list(events) -> events
                  _ -> []
                end

              cancelled_event = %{
                "stage" => "cancelled",
                "message" => "Payment settlement rejected before charge; order cancelled.",
                "at" => now_iso
              }

              updated_progress =
                (order.live_progress || %{})
                |> Map.put("stage", "cancelled")
                |> Map.put(
                  "message",
                  "Payment settlement rejected before charge; order cancelled."
                )
                |> Map.put("updated_at", now_iso)
                |> Map.put("events", Enum.take(existing_events ++ [cancelled_event], -25))

              changeset
              |> Ash.Changeset.force_change_attribute(:request_id, nil)
              |> Ash.Changeset.force_change_attribute(:request_digest, nil)
              |> Ash.Changeset.force_change_attribute(:cancelled_at, now)
              |> Ash.Changeset.force_change_attribute(:live_progress, updated_progress)

            _other ->
              Ash.Changeset.add_error(changeset,
                field: :state,
                message:
                  "Order has already settled or closed and cannot be cancelled as unsettled."
              )
          end
        end)
      end

      change transition_state(:cancelled), always_atomic?: true
    end

    update :adopt_pilot do
      accept []
      require_atomic? false
      argument :model_tier, :string
      argument :diagnostic_fee_cents, :integer
      argument :payer_wallet, :string
      change filter(expr(is_nil(offer) and is_nil(quote_amount)))
      change Regents.Techtree.Factory.Order.OpenPilot
      change Regents.Techtree.Factory.Order.PriceOffer
      change transition_state(:intake), always_atomic?: true
    end

    read :admin_pilot_detail do
      get? true
      filter expr(offer in ^@pilots or (is_nil(offer) and state in ^@legacy_states))

      prepare build(
                select: @staff_fields ++ [:staged_report, :stripe_payment_link | @public_fields]
              )
    end

    read :admin_trace do
      get? true
      filter expr(offer in ^@pilots or (is_nil(offer) and state in ^@legacy_states))
      prepare build(select: [:id, :staged_trace])
    end

    read :admin_pilots do
      filter expr(offer in ^@pilots or (is_nil(offer) and state in ^@legacy_states))

      prepare build(
                select: @staff_fields ++ @public_fields,
                sort: [requested_at: :desc]
              )
    end

    read :admin_materials do
      get? true
      filter expr(offer in ^@pilots or (is_nil(offer) and state in ^@legacy_states))
      prepare build(select: [:id, :material_archive])
    end

    read :admin_review_file do
      get? true
      filter expr(offer in ^@pilots or (is_nil(offer) and state in ^@legacy_states))
      prepare build(select: [:id, :staged_archive])
    end

    read :released_trace do
      get? true
      filter expr(state == :delivered and include_trace == true)
      prepare build(select: [:id, :staged_trace])

      prepare after_action(fn _query, records, _context ->
                Enum.reduce_while(records, {:ok, []}, fn record, {:ok, acc} ->
                  case Regents.Techtree.Factory.PilotTrace.customer_bytes(record.staged_trace) do
                    {:ok, safe_bytes} ->
                      {:cont, {:ok, [%{record | staged_trace: safe_bytes} | acc]}}

                    {:error, reason} ->
                      {:halt, {:error, reason}}
                  end
                end)
                |> case do
                  {:ok, sanitized} -> {:ok, Enum.reverse(sanitized)}
                  error -> error
                end
              end)
    end

    update :log_pilot_call do
      accept [:call_notes]
      require_attributes [:call_notes]

      change filter(
               expr(
                 (offer in ^@pilots or is_nil(offer)) and
                   state in [:requested, :checking, :quoted, :intake, :awaiting_payment, :paid] and
                   is_nil(started_at)
               )
             )

      change atomic_update(:call_at, expr(now()))
    end

    update :send_pilot_invoice do
      accept []
      change filter(expr(offer in ^@managed_offers))
      validate Regents.Techtree.Factory.Order.DistinctTreasury
      change Regents.Techtree.Factory.Order.AssignTreasury
      change transition_state(:awaiting_payment), always_atomic?: true
      change atomic_update(:invoice_sent_at, expr(now()))
    end

    update :quote_skills_promo do
      accept []
      argument :stripe_payment_link, :string, allow_nil?: false
      argument :amount_cents, :integer, allow_nil?: false, constraints: [min: 1]
      validate attribute_equals(:offer, @skills_promo)
      change Regents.Techtree.Factory.SkillsPromo.Quote
      change transition_state(:awaiting_payment), always_atomic?: true
      change atomic_update(:invoice_sent_at, expr(now()))
    end

    update :record_skills_promo_payment do
      accept []
      require_atomic? false
      argument :receipt_reference, :string, allow_nil?: false
      argument :client_reference_id, :uuid, allow_nil?: false
      argument :currency, :string, allow_nil?: false
      argument :amount_cents, :integer, allow_nil?: false
      validate attribute_equals(:offer, @skills_promo)
      validate absent(:paid_at)

      change filter(
               expr(
                 offer == ^@skills_promo and state in [:awaiting_payment, :cancelled] and
                   is_nil(paid_at)
               )
             )

      change &SkillsPromo.record_payment/2
    end

    update :record_skills_promo_refund do
      accept []
      require_atomic? false
      argument :refund_reference, :string, allow_nil?: false
      argument :amount_cents, :integer, allow_nil?: false
      validate attribute_equals(:offer, @skills_promo)
      validate one_of(:state, @refundable_states)
      validate present(:paid_at)
      validate absent(:refunded_at)

      change filter(
               expr(
                 offer == ^@skills_promo and state in ^@refundable_states and
                   not is_nil(paid_at) and is_nil(refunded_at)
               )
             )

      change &SkillsPromo.record_refund/2
    end

    update :plan_adoption do
      accept [
        :adoption_workflow,
        :adoption_setup,
        :adoption_owner,
        :adoption_target,
        :adoption_failure_cost,
        :adoption_blocker
      ]

      require_attributes [:adoption_workflow, :adoption_setup, :adoption_owner, :adoption_target]
      require_atomic? false
      change {RegentAgents.RequirePairing, repo: Regents.Repo}

      validate fn changeset, _context ->
        if adoption_supported?(changeset.data) do
          :ok
        else
          {:error,
           field: :offer, message: "Adoption plans are available on managed pilot orders."}
        end
      end

      validate negate(one_of(:state, @closed_states)), message: "This order is closed."

      change filter(
               expr(
                 (lane == :skills or offer in ^@pilots or
                    (is_nil(offer) and is_nil(quote_amount) and state in [:requested, :checking])) and
                   state not in ^@closed_states
               )
             )
    end

    update :report_adoption do
      accept [:adoption_status, :return_trigger]
      require_attributes [:adoption_status]
      require_atomic? false
      change {RegentAgents.RequirePairing, repo: Regents.Repo}

      validate fn changeset, _context ->
        if adoption_supported?(changeset.data) do
          :ok
        else
          {:error,
           field: :offer, message: "Adoption reporting is available on managed pilot orders."}
        end
      end

      validate attribute_equals(:state, :delivered), message: "This order is not delivered yet."
      change filter(expr((lane == :skills or offer in ^@pilots) and state == :delivered))
      change set_attribute(:adoption_reported_at, &DateTime.utc_now/0)
    end

    update :record_handling do
      accept [:handling_minutes]
      require_attributes [:handling_minutes]
    end

    update :save_pilot_materials do
      accept [:material_archive, :material_sha256, :material_size]
      require_attributes [:material_archive, :material_sha256, :material_size]

      change filter(
               expr(
                 (offer in ^@pilots or (is_nil(offer) and not is_nil(quote_amount))) and
                   state in [:awaiting_payment, :paid, :quoted] and is_nil(started_at)
               )
             )

      change atomic_update(:materials_approved_at, expr(nil))
    end

    update :approve_pilot_payment do
      accept []

      change filter(
               expr(
                 (offer in ^@pilots or (is_nil(offer) and not is_nil(quote_amount))) and
                   state in [:awaiting_payment, :paid, :quoted] and is_nil(started_at)
               )
             )

      validate present(:paid_at)

      change atomic_update(
               :payment_approved_at,
               expr(if(is_nil(payment_approved_at), do: now(), else: payment_approved_at))
             )
    end

    update :approve_pilot_materials do
      accept []
      argument :reviewed_sha256, :string, allow_nil?: false

      change filter(
               expr(
                 (offer in ^@pilots or (is_nil(offer) and not is_nil(quote_amount))) and
                   state in [:awaiting_payment, :paid, :quoted] and is_nil(started_at) and
                   material_sha256 == ^arg(:reviewed_sha256)
               )
             )

      change atomic_update(
               :materials_approved_at,
               expr(if(is_nil(materials_approved_at), do: now(), else: materials_approved_at))
             )
    end

    update :start_pilot do
      accept [:cogs_cap_cents]
      require_attributes [:cogs_cap_cents]

      validate fn changeset, _ ->
        cap = Ash.Changeset.get_attribute(changeset, :cogs_cap_cents)

        if is_integer(cap) and cap in 1..pilot_cogs_max_cents(changeset.data),
          do: :ok,
          else:
            {:error, field: :cogs_cap_cents, message: "The allocation exceeds the lane limit."}
      end

      change filter(expr(is_nil(started_at)))

      change filter(
               expr(
                 not is_nil(payment_approved_at) and not is_nil(materials_approved_at) and
                   not is_nil(material_sha256) and not is_nil(paid_at)
               )
             )

      change fn changeset, _ ->
        runbook =
          changeset.data.runbook
          |> Map.take([
            :max_gpu_cents,
            :default_gpu,
            :default_learning_rate,
            :default_training_mode,
            :target_effort,
            :env_mode,
            :repo_url,
            :case_format
          ])

        # Keep staff-only `cogs_cap_cents` strictly out of the customer-visible
        # `runbook` attribute; the operator bridge injects `cogs_cap_cents` at
        # serialization time in `FactoryOrdersController`.
        frozen =
          Map.merge(runbook, %{
            mode: :supervised,
            auto_deliver: false
          })

        Ash.Changeset.force_change_attribute(changeset, :runbook, frozen)
      end

      require_atomic? false
      change transition_state(:paid), always_atomic?: true
      change atomic_update(:started_at, expr(now()))
    end

    update :end_prepaid_pilot do
      accept []
      change filter(expr(offer in ^@pilots and is_nil(started_at) and not is_nil(paid_at)))
      change transition_state(:cancelled)
      change atomic_update(:cancelled_at, expr(now()))
      change atomic_update(:refund_cents, expr(accepted_max_cents))
      change atomic_update(:amount_due_cents, expr(0))
      change set_attribute(:refund_state, :refund_due)
    end

    update :stage_pilot do
      accept [
        :staged_archive,
        :staged_report,
        :staged_sha256,
        :staged_verdict,
        :staged_trace,
        :trace_unavailable,
        :trace_sha256,
        :failure_accounting,
        :external_job_id
      ]

      require_attributes [
        :staged_archive,
        :staged_report,
        :staged_sha256,
        :staged_verdict,
        :external_job_id
      ]

      change transition_state(:review)
      change atomic_update(:staged_at, expr(now()))
    end

    update :release_pilot do
      accept [:handoff_explanation, :include_trace]
      require_attributes [:handoff_explanation]
      validate present(:trace_sha256), where: [attribute_equals(:include_trace, true)]
      require_atomic? false
      argument :package_bytes, :binary, allow_nil?: false, sensitive?: true
      argument :expected_sha256, :string, allow_nil?: false
      argument :external_job_id, :string, allow_nil?: false
      argument :actual_cost_cents, :integer, constraints: [min: 0]
      validate &SkillsPromo.validate_handoff/2
      change transition_state(:delivered), always_atomic?: true
      change DeliverPackage
    end

    read :mine do
      prepare build(select: @public_fields, sort: [requested_at: :desc, id: :desc])
    end

    read :own do
      primary? true
      prepare build(select: [:stripe_payment_link | @public_fields])
    end

    read :own_skills_promo_request do
      filter expr(offer == ^@skills_promo)
      prepare build(select: @public_fields)
    end

    read :x402_skills_order do
      get? true
      filter expr(offer in ^@self_serve_offers)
      prepare build(select: [:stripe_payment_link | @public_fields])
    end

    read :account_orders_with_wallets do
      argument :human_account_id, :integer, allow_nil?: false
      argument :wallets, {:array, :string}, default: []

      filter expr(
               state != :intake and
                 (human_account_id == ^arg(:human_account_id) or
                    (is_nil(human_account_id) and offer in ^@self_serve_offers and
                       payer_wallet in ^arg(:wallets)))
             )

      prepare build(
                select: [:staged_sha256, :staged_verdict | @public_fields],
                sort: [requested_at: :desc, id: :desc],
                limit: 100
              )
    end

    read :account_order_with_wallets do
      get? true
      argument :id, :uuid, allow_nil?: false
      argument :human_account_id, :integer, allow_nil?: false
      argument :wallets, {:array, :string}, default: []

      filter expr(
               id == ^arg(:id) and state != :intake and
                 (human_account_id == ^arg(:human_account_id) or
                    (is_nil(human_account_id) and offer in ^@self_serve_offers and
                       payer_wallet in ^arg(:wallets)))
             )

      prepare build(select: [:staged_sha256, :staged_verdict | @public_fields])
    end

    read :x402_delivered_package do
      get? true
      filter expr(offer in ^@self_serve_offers and state == :delivered)

      prepare build(
                select: [
                  :id,
                  :title,
                  :lane,
                  :offer,
                  :payment_rail,
                  :payer_wallet,
                  :stripe_checkout_session_id,
                  :staged_archive,
                  :staged_sha256,
                  :delivered_project_id,
                  :human_account_id
                ]
              )
    end

    read :order_artifacts_for_insight do
      get? true

      prepare build(
                select: [
                  :id,
                  :title,
                  :lane,
                  :state,
                  :offer,
                  :preferred_model,
                  :runbook,
                  :payer_wallet,
                  :agent_wallet,
                  :human_account_id,
                  :material_archive,
                  :material_sha256,
                  :material_size,
                  :staged_archive,
                  :staged_report,
                  :staged_sha256,
                  :staged_verdict,
                  :delivered_project_id,
                  :delivered_at,
                  :handoff_explanation,
                  :live_progress
                ]
              )
    end

    read :x402_skills_order_by_tx do
      get? true
      argument :payment_log_index, :integer, default: 0
      filter expr(offer in ^@self_serve_offers)
      prepare build(select: @public_fields)
    end

    read :x402_skills_order_by_payment_reference do
      get? true
      filter expr(offer in ^@self_serve_offers)
      prepare build(select: @public_fields)
    end

    read :x402_skills_order_by_request_digest do
      get? true
      argument :request_digest, :string, allow_nil?: false

      filter expr(
               offer in ^@self_serve_offers and request_digest == ^arg(:request_digest) and
                 state not in [:cancelled, :expired]
             )

      prepare build(
                select: [:request_digest | @public_fields],
                sort: [requested_at: :desc],
                limit: 1
              )
    end

    read :x402_promo_slots do
      argument :offer, :string,
        default: @skills_x402,
        constraints: [max_length: 80]

      filter expr(
               offer == ^arg(:offer) and
                 ((not is_nil(paid_at) and state != :cancelled and is_nil(refunded_at)) or
                    (payment_rail == "stripe_checkout" and state == :awaiting_payment and
                       is_nil(paid_at) and not is_nil(stripe_expires_at) and
                       stripe_expires_at > now()))
             )

      prepare build(select: [:id, :accepted_max_cents, :cogs_cap_cents])
    end

    read :by_stripe_checkout_session do
      get? true
      argument :stripe_checkout_session_id, :string, allow_nil?: false
      filter expr(stripe_checkout_session_id == ^arg(:stripe_checkout_session_id))
      prepare build(select: @staff_fields ++ [:stripe_payment_link | @public_fields])
    end

    read :by_stripe_payment_intent do
      get? true
      argument :stripe_payment_intent_id, :string, allow_nil?: false
      filter expr(stripe_payment_intent_id == ^arg(:stripe_payment_intent_id))
      prepare build(select: @staff_fields ++ [:stripe_payment_link | @public_fields])
    end

    read :by_callless_request_id do
      get? true
      argument :request_id, :uuid, allow_nil?: false

      filter expr(request_id == ^arg(:request_id) and state not in [:cancelled, :expired])

      prepare build(
                select: @staff_fields ++ [:stripe_payment_link | @public_fields],
                sort: [requested_at: :desc],
                limit: 1
              )
    end

    read :by_request_id_for_account do
      get? true
      argument :human_account_id, :integer, allow_nil?: false
      argument :request_id, :uuid, allow_nil?: false

      filter expr(
               human_account_id == ^arg(:human_account_id) and
                 request_id == ^arg(:request_id) and state not in [:cancelled, :expired]
             )

      prepare build(
                select: @staff_fields ++ [:stripe_payment_link | @public_fields],
                sort: [requested_at: :desc],
                limit: 1
              )
    end

    read :delivery_order_for_project do
      get? true
      argument :project_id, :uuid, allow_nil?: false

      filter expr(
               delivered_project_id == ^arg(:project_id) and
                 (lane == :skills or offer in ^@pilots)
             )

      prepare build(select: [:id, :human_account_id], sort: [requested_at: :desc], limit: 1)
    end

    read :refunds_due do
      filter expr(
               offer in ^@base_pilots and state in ^@refundable_states and
                 (is_nil(payment_rail) or payment_rail != "stripe_checkout") and
                 not is_nil(paid_at) and refund_cents > 0 and is_nil(refunded_at)
             )

      prepare build(select: @public_fields, sort: [requested_at: :asc])
    end

    read :bridge_list do
      argument :state, :atom,
        allow_nil?: false,
        default: :paid,
        constraints: [
          one_of: [
            :requested,
            :checking,
            :accepted,
            :awaiting_payment,
            :quoted,
            :paid,
            :running,
            :awaiting_decision,
            :delivered,
            :failed,
            :refused,
            :expired,
            :cancelled
          ]
        ]

      filter expr(
               state == ^arg(:state) and
                 (^arg(:state) != :paid or
                    (not is_nil(material_sha256) and
                       not is_nil(started_at)))
             )

      prepare build(
                select: @staff_fields ++ @public_fields,
                sort: [paid_at: :asc, requested_at: :asc]
              )
    end

    read :bridge_get do
      get? true
      prepare build(select: @staff_fields ++ @public_fields)
    end

    # Row-level Postgres FOR UPDATE lock used inside cancel and release_pilot
    # transactions so concurrent state transitions linearize strictly.
    read :bridge_lock do
      get? true
      prepare build(select: @staff_fields ++ @public_fields, lock: "FOR UPDATE")
    end

    read :bridge_authorization do
      get? true
      prepare build(select: [:payment_authorization | @public_fields])
    end

    update :authorize_payment do
      accept [:payment_authorization]
      require_attributes [:payment_authorization]
      validate present(:offer)
      validate one_of(:offer, @base_pilots)
      validate attribute_equals(:state, :awaiting_payment)
      validate absent(:paid_at)
      change atomic_update(:payment_authorized_at, expr(now()))
    end

    read :bridge_materials do
      get? true
      prepare build(select: [:id, :state, :material_archive, :material_sha256])
    end

    update :check do
      accept []
      change transition_state(:checking)
      change atomic_update(:checking_at, expr(now()))
    end

    update :set_quote do
      accept [:quote_amount, :quote_scope, :quote_expires_at, :payment_reference]
      require_attributes [:quote_amount, :quote_scope, :quote_expires_at, :payment_reference]

      validate numericality(:quote_amount, greater_than: 0)

      validate compare(:quote_expires_at, greater_than: &DateTime.utc_now/0),
        message: "must be in the future"

      change transition_state(:quoted)
      change atomic_update(:quoted_at, expr(now()))
    end

    update :mark_paid do
      accept []

      validate present(:quote_expires_at)

      validate compare(:quote_expires_at, greater_than: &DateTime.utc_now/0),
        message: "quote has expired"

      change transition_state(:paid)
      change atomic_update(:paid_at, expr(now()))
    end

    update :record_legacy_payment do
      accept []
      argument :quote_payment_ref, :string, allow_nil?: false

      argument :receipt_reference, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 240]

      argument :receipt_paid_at, :utc_datetime_usec,
        allow_nil?: false,
        default: &DateTime.utc_now/0

      change filter(
               expr(
                 is_nil(offer) and not is_nil(quote_amount) and
                   payment_reference == ^arg(:quote_payment_ref) and
                   ^arg(:receipt_paid_at) >= quoted_at and
                   ^arg(:receipt_paid_at) <= quote_expires_at and
                   ^arg(:receipt_paid_at) <= now()
               )
             )

      change atomic_update(:legacy_receipt_ref, expr(^arg(:receipt_reference)))
      change atomic_update(:paid_at, expr(^arg(:receipt_paid_at)))
      change transition_state(:paid)
    end

    update :record_pilot_receipt do
      accept [:payment_transaction_hash, :payment_log_index]
      require_attributes [:payment_transaction_hash, :payment_log_index]
      validate present(:offer)
      validate one_of(:offer, @base_pilots)
      validate absent(:paid_at)
      validate attribute_equals(:state, :awaiting_payment)
      change atomic_update(:paid_at, expr(now()))
    end

    update :record_cancelled_payment do
      accept [:payment_transaction_hash, :payment_log_index]
      require_attributes [:payment_transaction_hash, :payment_log_index]
      validate present(:offer)
      validate one_of(:offer, @base_pilots)
      validate attribute_equals(:state, :cancelled)
      validate absent(:paid_at)
      change atomic_update(:paid_at, expr(now()))
      change atomic_update(:refund_cents, expr(accepted_max_cents))
      change atomic_update(:amount_due_cents, expr(0))
      change set_attribute(:refund_state, :refund_due)
    end

    update :record_pilot_refund do
      accept [:refund_transaction_hash, :refund_log_index]
      require_attributes [:refund_transaction_hash, :refund_log_index]
      validate present([:offer, :refund_cents, :paid_at])
      validate one_of(:offer, @base_pilots)
      validate one_of(:state, @refundable_states)
      validate numericality(:refund_cents, greater_than: 0)
      validate absent(:refunded_at)
      change atomic_update(:refunded_at, expr(now()))
      change set_attribute(:refund_state, :refunded)
    end

    update :issue_manual_refund do
      accept [:manual_refund_note]
      require_atomic? false
      argument :refund_cents, :integer, allow_nil?: false, constraints: [min: 1]
      argument :refund_transaction_hash, :string
      argument :cancel_job, :boolean, default: false

      validate present(:paid_at), message: "Order must be paid before issuing a refund."
      validate absent(:refunded_at), message: "This order has already been refunded."

      change fn changeset, _context ->
        Ash.Changeset.before_action(changeset, fn changeset ->
          apply_locked_manual_refund(changeset)
        end)
      end
    end

    update :record_fileverse_links do
      accept [
        :input_fileverse_ddoc_id,
        :input_fileverse_url,
        :input_fileverse_sync_status,
        :output_fileverse_ddoc_id,
        :output_fileverse_url,
        :output_fileverse_sync_status
      ]
    end

    update :record_progress do
      accept [:live_progress]
      require_attributes [:live_progress]
    end

    update :claim_x402_owner do
      accept [:human_account_id, :delivered_project_id]
      require_attributes [:human_account_id]
      require_atomic? false

      change filter(expr(offer in ^@self_serve_offers and is_nil(human_account_id)))

      change fn changeset, _context ->
        order = changeset.data

        cond do
          not self_serve?(order) ->
            Ash.Changeset.add_error(changeset,
              field: :offer,
              message: "Only self-serve Skill or Environment Uplift orders can be claimed."
            )

          is_integer(order.human_account_id) ->
            Ash.Changeset.add_error(changeset,
              field: :human_account_id,
              message: "This order is already linked to a Regents account."
            )

          true ->
            changeset
        end
      end
    end

    update :expire do
      accept []

      validate present(:quote_expires_at)

      validate compare(:quote_expires_at, less_than_or_equal_to: &DateTime.utc_now/0),
        message: "quote has not expired yet"

      change transition_state(:expired)
      change atomic_update(:expired_at, expr(now()))
    end

    update :refuse do
      accept []
      change transition_state(:refused)
      change atomic_update(:refused_at, expr(now()))
    end

    update :cancel do
      accept []
      require_atomic? false

      change {RegentAgents.RequirePairing, repo: Regents.Repo}

      change fn changeset, _context ->
        Ash.Changeset.before_action(changeset, fn changeset ->
          case lock_for_update!(changeset.domain, changeset.data.id) do
            %{paid_at: nil, state: state}
            when state in [:requested, :checking, :quoted, :accepted, :awaiting_payment] ->
              changeset

            %{state: state} ->
              Ash.Changeset.add_error(changeset,
                field: :state,
                message: "Order is in state #{state} and can no longer be cancelled."
              )

            nil ->
              Ash.Changeset.add_error(changeset, field: :id, message: "Order no longer exists.")
          end
        end)
      end

      change transition_state(:cancelled), always_atomic?: true
      change atomic_update(:cancelled_at, expr(now()))
    end

    # Atomically transitions a paid order with materials to :running in a single
    # SQL UPDATE so concurrent POST /claim calls cannot both succeed.
    update :claim do
      accept []

      change filter(expr(not is_nil(started_at)))
      validate present(:material_sha256), message: "material archive is required before claiming"
      change transition_state(:running)
      change atomic_update(:claimed_at, expr(now()))
    end

    update :fail do
      accept [:failure_accounting, :staged_trace, :trace_sha256, :trace_unavailable]
      argument :external_job_id, :string, constraints: [max_length: 120]

      change filter(
               expr(
                 is_nil(external_job_id) or is_nil(^arg(:external_job_id)) or
                   external_job_id == ^arg(:external_job_id)
               )
             )

      change atomic_update(
               :external_job_id,
               expr(
                 if(is_nil(^arg(:external_job_id)),
                   do: external_job_id,
                   else: ^arg(:external_job_id)
                 )
               )
             )

      change atomic_update(
               :amount_due_cents,
               expr(if(offer in ^@pilots and not is_nil(paid_at), do: 0, else: amount_due_cents))
             )

      change atomic_update(
               :refund_cents,
               expr(
                 if(offer in ^@pilots and not is_nil(paid_at),
                   do: accepted_max_cents,
                   else: refund_cents
                 )
               )
             )

      change atomic_update(
               :refund_state,
               expr(
                 if(offer in ^@pilots and not is_nil(paid_at),
                   do: :refund_due,
                   else: refund_state
                 )
               )
             )

      change transition_state(:failed)
    end
  end

  policies do
    policy action([
             :create_x402_skills_order,
             :prepare_x402_skills_order,
             :prepare_stripe_order,
             :attach_stripe_checkout_session,
             :complete_stripe_order,
             :record_cancelled_stripe_payment,
             :sync_stripe_metadata,
             :mark_stripe_refund_submitted,
             :mark_stripe_refunded,
             :mark_stripe_refund_failed,
             :cancel_stripe_order_for_refund,
             :record_dispute_state,
             :expire_self_serve_reservation,
             :complete_x402_skills_order,
             :record_pending_x402_tx_hash,
             :cancel_unsettled_x402_order,
             :x402_skills_order,
             :account_orders_with_wallets,
             :account_order_with_wallets,
             :x402_delivered_package,
             :order_artifacts_for_insight,
             :claim_x402_owner,
             :x402_skills_order_by_tx,
             :x402_skills_order_by_payment_reference,
             :x402_skills_order_by_request_digest,
             :by_stripe_checkout_session,
             :by_stripe_payment_intent,
             :by_callless_request_id,
             :by_request_id_for_account,
             :x402_promo_slots,
             :record_progress,
             :bridge_list,
             :bridge_get,
             :authorize_payment,
             :bridge_lock,
             :bridge_materials,
             :check,
             :set_quote,
             :mark_paid,
             :save_pilot_materials,
             :stage_pilot,
             :record_pilot_receipt,
             :record_cancelled_payment,
             :record_pilot_refund,
             :refunds_due,
             :expire,
             :refuse,
             :claim,
             :fail
           ]) do
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action([
             :open_pilot,
             :adopt_pilot,
             :record_legacy_payment,
             :admin_pilots,
             :admin_pilot_detail,
             :admin_trace,
             :admin_materials,
             :admin_review_file,
             :log_pilot_call,
             :send_pilot_invoice,
             :quote_skills_promo,
             :record_skills_promo_payment,
             :record_skills_promo_refund,
             :approve_pilot_payment,
             :approve_pilot_materials,
             :start_pilot,
             :end_prepaid_pilot,
             :record_handling,
             :issue_manual_refund
           ]) do
      access_type :strict
      authorize_if @founder
    end

    policy action(:release_pilot) do
      access_type :strict
      authorize_if @founder
      authorize_if Regents.Techtree.Factory.Order.SelfServeAutoRelease
    end

    policy action([:bridge_authorization, :record_fileverse_links]) do
      authorize_if @founder
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action([:mine, :own]) do
      authorize_if expr(state != :intake or offer == ^@skills_promo)
    end

    policy action([:request, :request_skills_promo]) do
      authorize_if actor_attribute_equals(:role, :human)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy action([
             :mine,
             :own,
             :own_skills_promo_request,
             :delivery_order_for_project,
             :plan_adoption,
             :report_adoption,
             :cancel,
             :released_trace
           ]) do
      authorize_if actor_attribute_equals(:role, :human)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy action([
             :mine,
             :own,
             :own_skills_promo_request,
             :delivery_order_for_project,
             :plan_adoption,
             :report_adoption,
             :cancel,
             :released_trace
           ]) do
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end
  end

  field_policies do
    private_fields :include

    field_policy [:material_archive, :staged_archive, :staged_report | @staff_fields] do
      authorize_if @founder
      authorize_if actor_attribute_equals(:role, :system)
    end

    field_policy :staged_trace do
      authorize_if @founder
      authorize_if actor_attribute_equals(:role, :system)

      authorize_if expr(
                     state == :delivered and include_trace == true and
                       human_account_id == ^actor(:human_account_id)
                   )
    end

    field_policy :payment_authorization do
      authorize_if @founder
      authorize_if actor_attribute_equals(:role, :system)
    end

    field_policy :stripe_payment_link do
      authorize_if @founder
      authorize_if actor_attribute_equals(:role, :system)
      authorize_if expr(human_account_id == ^actor(:human_account_id) and ^actor(:role) == :human)
    end

    field_policy :* do
      authorize_if always()
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :lane, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: @lanes]

    attribute :title, :string, allow_nil?: false, public?: true, constraints: [max_length: 200]
    attribute :success, :string, allow_nil?: false, public?: true, constraints: [max_length: 2000]
    attribute :project_name, :string, public?: true, constraints: [max_length: 63]

    attribute :legacy_receipt_ref, :string, constraints: [max_length: 240]
    attribute :stripe_payment_link, :string, constraints: [max_length: 2048]
    attribute :stripe_refund_reference, :string, constraints: [max_length: 240]
    attribute :payment_rail, :string, public?: true, constraints: [max_length: 40]
    attribute :stripe_checkout_session_id, :string, public?: true, constraints: [max_length: 120]
    attribute :stripe_payment_intent_id, :string, public?: true, constraints: [max_length: 120]
    attribute :stripe_charge_id, :string, constraints: [max_length: 120]
    attribute :stripe_expires_at, :utc_datetime_usec, public?: true
    attribute :stripe_synced_at, :utc_datetime_usec
    attribute :pending_settlement_ref, :string, constraints: [max_length: 160]

    attribute :refund_state, :atom,
      allow_nil?: false,
      default: :not_due,
      public?: true,
      constraints: [one_of: @refund_states]

    attribute :disputed_at, :utc_datetime_usec, public?: true
    attribute :model_tier, :string
    attribute :diagnostic_fee_cents, :integer, constraints: [min: 0]
    attribute :commercial_terms, :string
    attribute :cogs_limit_cents, :integer
    attribute :failure_accounting, :map
    attribute :enquiry_id, :uuid
    attribute :call_notes, :string, constraints: [max_length: 4000]
    attribute :call_at, :utc_datetime_usec
    attribute :invoice_sent_at, :utc_datetime_usec
    attribute :payment_approved_at, :utc_datetime_usec
    attribute :materials_approved_at, :utc_datetime_usec
    attribute :started_at, :utc_datetime_usec
    attribute :cogs_cap_cents, :integer, constraints: [min: 1, max: 25_000]
    attribute :staged_at, :utc_datetime_usec
    attribute :staged_sha256, :string
    attribute :staged_verdict, :string
    attribute :staged_report, :string, select_by_default?: false, sensitive?: true
    attribute :staged_archive, :binary, select_by_default?: false, sensitive?: true
    attribute :staged_trace, :binary, select_by_default?: false, sensitive?: true
    attribute :trace_unavailable, :string
    attribute :trace_sha256, :string
    attribute :handoff_explanation, :string, constraints: [max_length: 8000]
    attribute :include_trace, :boolean, default: false, allow_nil?: false
    attribute :request_id, :uuid, public?: true
    attribute :request_digest, :string
    attribute :payment_authorization, :string, select_by_default?: false, sensitive?: true
    attribute :payment_authorized_at, :utc_datetime_usec, public?: true
    attribute :payer_wallet, :string, public?: true
    attribute :treasury_wallet, :string, public?: true
    attribute :payment_log_index, :integer, public?: true
    attribute :refund_cents, :integer, public?: true
    attribute :refund_transaction_hash, :string, public?: true
    attribute :refund_log_index, :integer, public?: true
    attribute :refunded_at, :utc_datetime_usec, public?: true
    attribute :offer, :string, public?: true
    attribute :accepted_max_cents, :integer, public?: true
    attribute :amount_due_cents, :integer, public?: true
    attribute :payment_transaction_hash, :string, public?: true

    attribute :quote_amount, :integer, public?: true
    attribute :quote_scope, :string, public?: true, constraints: [max_length: 1000]
    attribute :quote_expires_at, :utc_datetime_usec, public?: true
    attribute :payment_reference, :string, public?: true, constraints: [max_length: 120]

    attribute :customer_company, :string, public?: true, constraints: [max_length: 200]
    attribute :customer_contact_name, :string, public?: true, constraints: [max_length: 200]
    attribute :customer_contact_email, :string, public?: true, constraints: [max_length: 320]
    attribute :agent_wallet, :string, public?: true, constraints: [max_length: 64]

    attribute :adoption_workflow, :string, public?: true, constraints: [max_length: 500]
    attribute :adoption_setup, :string, public?: true, constraints: [max_length: 500]
    attribute :adoption_owner, :string, public?: true, constraints: [max_length: 200]
    attribute :adoption_target, :string, public?: true, constraints: [max_length: 500]
    attribute :adoption_failure_cost, :string, public?: true, constraints: [max_length: 500]
    attribute :adoption_blocker, :string, public?: true, constraints: [max_length: 500]

    attribute :adoption_status, :atom,
      public?: true,
      constraints: [one_of: Keyword.keys(@adoption_statuses)]

    attribute :return_trigger, :string, public?: true, constraints: [max_length: 500]
    attribute :adoption_reported_at, :utc_datetime_usec, public?: true
    attribute :handling_minutes, :integer, constraints: [min: 0, max: 100_000]

    attribute :runbook, Runbook, allow_nil?: false, default: %{}, public?: true

    attribute :material_archive, :binary, select_by_default?: false, sensitive?: true
    attribute :material_sha256, :string, public?: true, constraints: [max_length: 64]
    attribute :material_size, :integer, public?: true

    create_timestamp :requested_at, public?: true
    attribute :checking_at, :utc_datetime_usec, public?: true
    attribute :quoted_at, :utc_datetime_usec, public?: true
    attribute :paid_at, :utc_datetime_usec, public?: true
    attribute :claimed_at, :utc_datetime_usec, public?: true
    attribute :delivered_at, :utc_datetime_usec, public?: true
    attribute :refused_at, :utc_datetime_usec, public?: true
    attribute :expired_at, :utc_datetime_usec, public?: true
    attribute :cancelled_at, :utc_datetime_usec, public?: true

    attribute :external_job_id, :string, public?: true, constraints: [max_length: 120]

    attribute :preferred_model, :string, public?: true, constraints: [max_length: 120]

    attribute :collateral_urls, {:array, :string},
      allow_nil?: false,
      default: [],
      public?: true,
      constraints: [max_length: 10, items: [max_length: 2048]]

    attribute :input_fileverse_ddoc_id, :string, public?: true, constraints: [max_length: 120]
    attribute :input_fileverse_url, :string, public?: true, constraints: [max_length: 2048]
    attribute :input_fileverse_sync_status, :string, public?: true, constraints: [max_length: 32]
    attribute :output_fileverse_ddoc_id, :string, public?: true, constraints: [max_length: 120]
    attribute :output_fileverse_url, :string, public?: true, constraints: [max_length: 2048]
    attribute :output_fileverse_sync_status, :string, public?: true, constraints: [max_length: 32]

    attribute :live_progress, :map,
      allow_nil?: false,
      default: %{},
      public?: true

    attribute :manual_refund_note, :string, constraints: [max_length: 500]

    # Retained nullable for backwards compatibility with legacy techtree.sh rows.
    attribute :agent_id, :uuid, allow_nil?: true, public?: true
  end

  relationships do
    belongs_to :human_account, HumanAccount do
      attribute_type :integer
      allow_nil? true
      public? true
    end

    belongs_to :delivered_project, Project do
      allow_nil? true
      public? true
    end
  end

  identities do
    identity :unique_legacy_receipt, [:legacy_receipt_ref]
    identity :unique_stripe_payment_link, [:stripe_payment_link]
    identity :unique_stripe_refund_reference, [:stripe_refund_reference]
    identity :unique_pilot_enquiry, [:enquiry_id]
    identity :unique_pilot_request, [:human_account_id, :request_id]
    identity :unique_pilot_payment_log, [:payment_transaction_hash, :payment_log_index]
    identity :unique_pilot_refund_log, [:refund_transaction_hash, :refund_log_index]
    identity :unique_payment_reference, [:payment_reference]
  end

  @doc "The fixed Skills pilot terms the customer explicitly accepts."
  def pilot_offer, do: @pilot
  def managed_offer, do: @managed
  def skills_promo_offer, do: @skills_promo
  def skills_x402_offer, do: @skills_x402
  def environments_uplift_offer, do: @environments_uplift
  def agent_bench_offer, do: @agent_bench
  def trace_autofa_offer, do: @trace_autofa
  def self_serve_offers, do: @self_serve_offers
  def managed_pilot?(%{offer: offer}) when offer in [@skills_promo | @managed_offers], do: true
  def managed_pilot?(_), do: false
  def pilot?(%{offer: offer}) when offer in @pilots, do: true
  def pilot?(_), do: false

  def skills_pilot?(%{offer: offer})
      when offer in [@pilot, @managed, @skills_promo, @skills_x402],
      do: true

  def skills_pilot?(_), do: false

  def skills_promo?(%{offer: @skills_promo}), do: true
  def skills_promo?(_), do: false

  def skills_x402?(%{offer: @skills_x402}), do: true
  def skills_x402?(_), do: false

  def self_serve?(%{offer: offer}) when offer in @self_serve_offers, do: true
  def self_serve?(_), do: false

  def stripe_rail?(%{payment_rail: "stripe_checkout"}), do: true
  def stripe_rail?(%{offer: @skills_promo}), do: true
  def stripe_rail?(%{payment_reference: "stripe:" <> _}), do: true
  def stripe_rail?(_), do: false

  def synthesized_env?(%{runbook: %{env_mode: "synthesized_skill2env"}}), do: true
  def synthesized_env?(%{runbook: %{"env_mode" => "synthesized_skill2env"}}), do: true
  def synthesized_env?(_), do: false

  @doc "True once an order is delivered, failed, refused, expired or cancelled."
  def closed?(%{state: state}), do: state in @closed_states

  @doc "True while an order is still active / in flight."
  def active?(%{state: state}), do: state not in @closed_states

  @doc "True when an order supports pre-run adoption planning and post-delivery adoption reporting."
  def adoption_supported?(%__MODULE__{} = order) do
    order.lane == :skills or pilot?(order) or
      (is_nil(order.offer) and is_nil(order.quote_amount) and
         order.state in [:requested, :checking])
  end

  def adoption_supported?(_), do: false

  @doc "The customer's adoption answers, each with the words both pages show."
  def adoption_statuses, do: @adoption_statuses
  def adoption_statuses(%__MODULE__{lane: lane}), do: adoption_statuses(lane)

  def adoption_statuses(lane) when is_atom(lane),
    do: Map.get(@lane_adoption_statuses, lane, @adoption_statuses)

  def adoption_statuses(_), do: @adoption_statuses

  def stripe_checkout_url(%{
        offer: @skills_promo,
        id: id,
        state: :awaiting_payment,
        paid_at: nil,
        stripe_payment_link: link
      })
      when is_binary(link),
      do: SkillsPromo.checkout_url(link, id)

  def stripe_checkout_url(%{
        offer: offer,
        payment_rail: "stripe_checkout",
        state: :awaiting_payment,
        paid_at: nil,
        stripe_payment_link: link
      })
      when offer in @self_serve_offers and is_binary(link) and link != "",
      do: link

  def stripe_checkout_url(_), do: nil
  def pilot_cogs_max_cents, do: @cogs_max_cents
  def pilot_cogs_max_cents(%{cogs_limit_cents: cap}) when is_integer(cap), do: cap

  def pilot_cogs_max_cents(order),
    do: lane_terms(order.lane, Map.get(order, :model_tier)).cogs_max_cents

  def pilot_cents, do: @pilot_cents
  def lane_terms(lane, tier \\ "standard"), do: Regents.Techtree.Factory.Offer.details(lane, tier)
  def pilot_terms, do: Regents.Techtree.Factory.Offer.terms(:skills, @pilot_cents, 2000)
  def pilot_terms(%{commercial_terms: terms}) when is_binary(terms), do: terms
  def pilot_terms(%{offer: nil, quote_scope: scope}) when is_binary(scope), do: scope

  def pilot_terms(%{offer: @pilot}) do
    "Submit a Skill scoring below 90% on the agreed benchmark. Pay $149 up front in USDC. That is your maximum, including compute, retries and transaction fees. If the held-out comparison shows an improvement, the final price is $149. " <>
      "If the starting Skill scores at least 90%, we skip rewriting and deliver a rerunnable baseline report. For that result, no improvement, or an inconclusive result, we refund $129 and retain $20 for the diagnostic. A failure before a valid report earns a full $149 refund. " <>
      "We test the original Skill on our local Nemotron 3 Nano 4B using exact answers and three tries per case. About half the cases measure the starting score and guide revisions, a quarter select the revision, and a quarter are held out for the final comparison, with a 75% pass bar."
  end

  def pilot_terms(_), do: pilot_terms()
  def pilot_intake, do: lane_terms(:skills).intake
  def pilot_intake(order), do: lane_terms(order.lane, Map.get(order, :model_tier)).intake

  @doc "All supported Uplift Factory lanes."
  def lanes, do: @lanes

  @doc "Maps plural Techtree lane atoms to singular `OrderBridge` kind strings."
  @spec bridge_kind(atom()) :: String.t()
  def bridge_kind(:skills), do: "skill"
  def bridge_kind(:evals), do: "eval"
  def bridge_kind(:environments), do: "environment"
  def bridge_kind(:forecasting), do: "forecasting"
  def bridge_kind(:models), do: "model"
  def bridge_kind(:model_climb), do: "model_climb"

  @doc "Converts USDC millionths (`quote_amount`) to positive integer cents for `OrderBridge`."
  @spec quote_cents(integer() | nil) :: pos_integer()
  def quote_cents(amount) when is_integer(amount) and amount > 0,
    do: max(div(amount, 10_000), 1)

  def quote_cents(_other), do: 500

  @doc false
  @spec lock_for_update!(module(), Ecto.UUID.t()) :: t() | nil
  def lock_for_update!(domain, id) do
    require Ash.Query

    __MODULE__
    |> Ash.Query.for_read(:bridge_lock, %{}, actor: %SystemActor{})
    |> Ash.Query.filter(id == ^id)
    |> Ash.read_one!(domain: domain, not_found_error?: false)
  end

  @doc false
  @spec format_error(term(), String.t()) :: String.t()
  def format_error(%{errors: errors}, fallback) when is_list(errors) do
    errors
    |> Enum.flat_map(fn
      %{errors: nested} when is_list(nested) ->
        [format_error(%{errors: nested}, "")]

      %{field: field, message: msg} when not is_nil(field) and is_binary(msg) ->
        ["#{field}: #{msg}"]

      %{message: msg} when is_binary(msg) ->
        [msg]

      _other ->
        []
    end)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> case do
      [] -> fallback
      messages -> Enum.join(messages, "; ")
    end
  end

  def format_error(%{message: message}, _fallback) when is_binary(message), do: message
  def format_error(message, _fallback) when is_binary(message), do: message
  def format_error(_error, fallback), do: fallback

  defp apply_locked_manual_refund(changeset) do
    case lock_for_update!(changeset.domain, changeset.data.id) do
      nil ->
        Ash.Changeset.add_error(changeset, field: :id, message: "Order no longer exists.")

      %{paid_at: nil} ->
        Ash.Changeset.add_error(changeset,
          field: :paid_at,
          message: "Order must be paid before issuing a refund."
        )

      %{refunded_at: %DateTime{}} ->
        Ash.Changeset.add_error(changeset,
          field: :refunded_at,
          message: "This order has already been refunded."
        )

      order ->
        validate_and_apply_manual_refund(changeset, order)
    end
  end

  defp validate_and_apply_manual_refund(changeset, order) do
    refund_cents = Ash.Changeset.get_argument(changeset, :refund_cents)
    max_cents = order.accepted_max_cents || quote_cents(order.quote_amount)
    raw_hash = Ash.Changeset.get_argument(changeset, :refund_transaction_hash)
    cancel_job? = Ash.Changeset.get_argument(changeset, :cancel_job) == true

    cond do
      not is_integer(max_cents) or refund_cents > max_cents ->
        Ash.Changeset.add_error(changeset,
          field: :refund_cents,
          message: "Refund amount cannot exceed the paid maximum."
        )

      order.state in @open_refundable_states and not cancel_job? ->
        Ash.Changeset.add_error(changeset,
          field: :cancel_job,
          message: "Active orders must be cancelled when recording a manual refund."
        )

      true ->
        apply_manual_refund_fields(
          changeset,
          order,
          refund_cents,
          max_cents,
          raw_hash,
          cancel_job?
        )
    end
  end

  defp apply_manual_refund_fields(
         changeset,
         order,
         refund_cents,
         max_cents,
         raw_hash,
         cancel_job?
       ) do
    now = DateTime.utc_now()
    now_iso = now |> DateTime.truncate(:second) |> DateTime.to_iso8601()

    case normalize_manual_refund_hash(raw_hash) do
      :invalid ->
        Ash.Changeset.add_error(changeset,
          field: :refund_transaction_hash,
          message: "Refund transaction hash must be a 0x-prefixed 64-hex hash or left blank."
        )

      hash_res ->
        amount_due = max(max_cents - refund_cents, 0)
        refund_amt = SkillsX402Promo.format_cents_usdc(refund_cents)
        unit = if stripe_rail?(order), do: "USD", else: "USDC"

        existing_events =
          case order.live_progress do
            %{"events" => list} when is_list(list) -> list
            _ -> []
          end

        new_event = %{
          "stage" => "refunded",
          "message" => "Manual refund of $#{refund_amt} #{unit} submitted by founder.",
          "at" => now_iso
        }

        updated_progress =
          (order.live_progress || %{})
          |> Map.put("stage", "refunded")
          |> Map.put("message", "Refunded $#{refund_amt} #{unit}.")
          |> Map.put("updated_at", now_iso)
          |> Map.put("events", Enum.take(existing_events ++ [new_event], -25))

        changeset =
          changeset
          |> Ash.Changeset.force_change_attribute(:refund_cents, refund_cents)
          |> Ash.Changeset.force_change_attribute(:amount_due_cents, amount_due)
          |> Ash.Changeset.force_change_attribute(:refunded_at, now)
          |> Ash.Changeset.force_change_attribute(:refund_state, :refunded)
          |> Ash.Changeset.force_change_attribute(:live_progress, updated_progress)
          |> maybe_apply_refund_hash(hash_res)

        if cancel_job? and order.state in @open_refundable_states do
          changeset
          |> AshStateMachine.transition_state(:cancelled)
          |> Ash.Changeset.force_change_attribute(:cancelled_at, now)
        else
          changeset
        end
    end
  end

  defp normalize_manual_refund_hash(h) when is_binary(h) do
    trimmed = String.trim(h)

    cond do
      trimmed == "" -> :none
      Regex.match?(~r/\A0x[0-9a-fA-F]{64}\z/, trimmed) -> {:ok, String.downcase(trimmed)}
      true -> :invalid
    end
  end

  defp normalize_manual_refund_hash(_), do: :none

  defp maybe_apply_refund_hash(changeset, {:ok, tx_hash}) do
    changeset
    |> Ash.Changeset.force_change_attribute(:refund_transaction_hash, tx_hash)
    |> Ash.Changeset.force_change_attribute(:refund_log_index, 0)
  end

  defp maybe_apply_refund_hash(changeset, :none), do: changeset

  defp default_cogs_cap_for_lane(:environments),
    do: Regents.Techtree.Billing.SelfServe.cogs_cap_cents(:environments)

  defp default_cogs_cap_for_lane(:trace_autofa),
    do: Regents.Techtree.Billing.SelfServe.cogs_cap_cents(:trace_autofa)

  defp default_cogs_cap_for_lane(:codebase_rl),
    do: Regents.Techtree.Billing.SelfServe.cogs_cap_cents(:codebase_rl)

  defp default_cogs_cap_for_lane(:evals),
    do: Regents.Techtree.Billing.SelfServe.cogs_cap_cents(:evals)

  defp default_cogs_cap_for_lane(_lane), do: SkillsX402Promo.cogs_cap_cents()

  defp max_cogs_limit_for_lane(:environments),
    do: Regents.Techtree.Billing.SelfServe.max_cogs_cap_cents(:environments)

  defp max_cogs_limit_for_lane(:trace_autofa),
    do: Regents.Techtree.Billing.SelfServe.max_cogs_cap_cents(:trace_autofa)

  defp max_cogs_limit_for_lane(:codebase_rl),
    do: Regents.Techtree.Billing.SelfServe.max_cogs_cap_cents(:codebase_rl)

  defp max_cogs_limit_for_lane(:evals),
    do: Regents.Techtree.Billing.SelfServe.max_cogs_cap_cents(:evals)

  defp max_cogs_limit_for_lane(_lane), do: @x402_cogs_max_cents

  defp x402_lane_defaults(:environments) do
    %{
      offer: @environments_uplift,
      title: "Environment Uplift",
      success: "A verified, runnable environment with oracle=1.0 and nop=0.0 checks.",
      prefix: "x402-env-",
      scope_prefix: "Self-serve Environment Uplift"
    }
  end

  defp x402_lane_defaults(:trace_autofa) do
    %{
      offer: @trace_autofa,
      title: "Trace Failure Analysis",
      success:
        "Automated Failure Analysis (NVIDIA AutoFA 53-leaf taxonomy, cheating preflight, AST-audited detectors, and Techtree uplift routing).",
      prefix: "x402-trace-autofa-",
      scope_prefix: "Self-serve Trace Failure Analysis"
    }
  end

  defp x402_lane_defaults(:codebase_rl) do
    %{
      offer: @codebase_rl,
      title: "Tier 1 Codebase RL",
      success:
        "A verified chronological held-out mean@8 / pass@8 uplift via offline Harbor Repo2RLEnv tasks and inline-audited async Dr.GRPO LoRA.",
      prefix: "x402-codebase-rl-",
      scope_prefix: "Self-serve Tier 1 Codebase RL"
    }
  end

  defp x402_lane_defaults(:evals) do
    %{
      offer: @agent_bench,
      title: "Personal Agent Setup Judgment",
      success:
        "A deterministic Personal Agent Setup Judgment against personal-agent-bench R1-R13 traps.",
      prefix: "x402-agent-bench-",
      scope_prefix: "Self-serve Personal Agent Setup Judgment"
    }
  end

  defp x402_lane_defaults(_lane) do
    %{
      offer: @skills_x402,
      title: "Improve a Skill (Promo)",
      success: "A verified improvement on held-out Skill examples.",
      prefix: "x402-skills-",
      scope_prefix: "Call-less Skill Uplift Promo"
    }
  end

  defp apply_x402_skills_base_attributes(changeset, now, payment_ref, initial_progress) do
    payer = changeset |> Ash.Changeset.get_argument(:payer_wallet) |> String.downcase()
    treasury = changeset |> Ash.Changeset.get_argument(:treasury_wallet) |> String.downcase()
    lane = Ash.Changeset.get_argument(changeset, :lane) || :skills
    explicit_offer = Ash.Changeset.get_argument(changeset, :offer)

    catalog_lane =
      if is_binary(explicit_offer),
        do: Regents.Techtree.Billing.SelfServe.lane_for_offer(explicit_offer) || lane,
        else: lane

    defaults = x402_lane_defaults(catalog_lane)
    offer = explicit_offer || defaults.offer

    payment_rail =
      Ash.Changeset.get_argument(changeset, :payment_rail) ||
        infer_payment_rail_from_ref(payment_ref)

    price_cents =
      Ash.Changeset.get_argument(changeset, :price_cents) ||
        Regents.Techtree.Billing.SelfServe.price_cents(catalog_lane)

    diag_cents = resolve_x402_diagnostic_fee(changeset, catalog_lane, price_cents)

    cogs_cap =
      Ash.Changeset.get_argument(changeset, :cogs_cap_cents) ||
        default_cogs_cap_for_lane(catalog_lane)

    cogs_limit = max_cogs_limit_for_lane(catalog_lane)
    price_usdc = SkillsX402Promo.price_usdc(price_cents)
    quote_atomic = SkillsX402Promo.price_atomic_int(price_cents)
    agent_wallet = resolve_x402_agent_wallet(changeset, payer)
    bytes = Ash.Changeset.get_argument(changeset, :material_archive)
    sha = Ash.Changeset.get_argument(changeset, :material_sha256)
    size = Ash.Changeset.get_argument(changeset, :material_size)
    title = trimmed_attribute_or_default(changeset, :title, defaults.title)
    success = trimmed_attribute_or_default(changeset, :success, defaults.success)

    project_name =
      defaults.prefix <> (:crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower))

    request_digest = optional_trimmed_argument(changeset, :request_digest)
    quote_scope = "#{defaults.scope_prefix} ($#{price_usdc} USDC)"

    changeset
    |> Ash.Changeset.force_change_attribute(:offer, offer)
    |> Ash.Changeset.force_change_attribute(:payment_rail, payment_rail)
    |> maybe_force_change_attribute(:request_digest, request_digest)
    |> Ash.Changeset.force_change_attribute(:lane, lane)
    |> Ash.Changeset.force_change_attribute(:title, title)
    |> Ash.Changeset.force_change_attribute(:success, success)
    |> Ash.Changeset.force_change_attribute(:project_name, project_name)
    |> Ash.Changeset.force_change_attribute(:accepted_max_cents, price_cents)
    |> Ash.Changeset.force_change_attribute(:diagnostic_fee_cents, diag_cents)
    |> Ash.Changeset.force_change_attribute(:cogs_cap_cents, cogs_cap)
    |> Ash.Changeset.force_change_attribute(:cogs_limit_cents, cogs_limit)
    |> Ash.Changeset.force_change_attribute(:runbook, %Runbook{
      mode: :auto,
      auto_deliver: false,
      max_gpu_cents: cogs_cap,
      default_gpu: :auto,
      default_learning_rate: 0.0002,
      default_training_mode: :sft,
      target_effort: Ash.Changeset.get_argument(changeset, :target_effort),
      env_mode: Ash.Changeset.get_argument(changeset, :env_mode),
      repo_url: Ash.Changeset.get_argument(changeset, :repo_url),
      case_format: Ash.Changeset.get_argument(changeset, :case_format),
      webhook_url: Ash.Changeset.get_argument(changeset, :webhook_url)
    })
    |> Ash.Changeset.force_change_attribute(:payer_wallet, payer)
    |> Ash.Changeset.force_change_attribute(:agent_wallet, agent_wallet)
    |> Ash.Changeset.force_change_attribute(:treasury_wallet, treasury)
    |> Ash.Changeset.force_change_attribute(:quote_amount, quote_atomic)
    |> Ash.Changeset.force_change_attribute(:quote_scope, quote_scope)
    |> Ash.Changeset.force_change_attribute(
      :quote_expires_at,
      DateTime.add(now, 300, :second)
    )
    |> Ash.Changeset.force_change_attribute(:payment_reference, payment_ref)
    |> Ash.Changeset.force_change_attribute(:material_archive, bytes)
    |> Ash.Changeset.force_change_attribute(:material_sha256, sha)
    |> Ash.Changeset.force_change_attribute(:material_size, size)
    |> Ash.Changeset.force_change_attribute(:live_progress, initial_progress)
    |> Ash.Changeset.force_change_attribute(
      :commercial_terms,
      Regents.Techtree.Billing.SelfServe.terms(catalog_lane, price_cents, diag_cents)
    )
  end

  defp infer_payment_rail_from_ref("tempo:mpp:" <> _), do: "tempo_mpp"
  defp infer_payment_rail_from_ref("pending:mpp:tempo:" <> _), do: "tempo_mpp"
  defp infer_payment_rail_from_ref("arc:x402:" <> _), do: "arc_x402"
  defp infer_payment_rail_from_ref("arc:usdc:" <> _), do: "arc_usdc"
  defp infer_payment_rail_from_ref("pending:mpp:arc:" <> _), do: "arc_usdc"
  defp infer_payment_rail_from_ref("stripe:" <> _), do: "stripe_checkout"
  defp infer_payment_rail_from_ref(_), do: "base_x402"

  defp resolve_x402_diagnostic_fee(changeset, lane, price_cents) do
    case Ash.Changeset.get_argument(changeset, :diagnostic_fee_cents) do
      fee when is_integer(fee) and fee >= 0 ->
        min(fee, price_cents)

      _ ->
        min(Regents.Techtree.Billing.SelfServe.diagnostic_fee_cents(lane), price_cents)
    end
  end

  defp resolve_x402_agent_wallet(changeset, payer) do
    case Ash.Changeset.get_attribute(changeset, :agent_wallet) do
      w when is_binary(w) and w != "" -> String.downcase(String.trim(w))
      _ -> payer
    end
  end

  defp trimmed_attribute_or_default(changeset, attr, fallback) do
    case Ash.Changeset.get_attribute(changeset, attr) do
      value when is_binary(value) ->
        trimmed = String.trim(value)
        if trimmed == "", do: fallback, else: trimmed

      _ ->
        fallback
    end
  end

  defp optional_trimmed_argument(changeset, arg) do
    case Ash.Changeset.get_argument(changeset, arg) do
      val when is_binary(val) and val != "" -> String.trim(val)
      _ -> nil
    end
  end

  defp maybe_force_change_attribute(changeset, attr, val) when is_binary(val),
    do: Ash.Changeset.force_change_attribute(changeset, attr, val)

  defp maybe_force_change_attribute(changeset, _attr, _val), do: changeset

  code_interface do
    define :save_legacy_payment,
      action: :record_legacy_payment,
      functions: [:subject, :can, :can?, :action, :action!]

    define :adopt_pilot, functions: [:subject, :can, :can?, :action, :action!]

    define :create_pilot,
      action: :open_pilot,
      functions: [:subject, :can, :can?, :action, :action!]

    define :create_skills_promo,
      action: :request_skills_promo,
      functions: [:subject, :can, :can?, :action, :action!]

    define :create_x402_skills_order,
      action: :create_x402_skills_order,
      functions: [:subject, :can, :can?, :action, :action!]

    define :prepare_x402_skills_order,
      action: :prepare_x402_skills_order,
      functions: [:subject, :can, :can?, :action, :action!]

    define :prepare_stripe_order,
      action: :prepare_stripe_order,
      functions: [:subject, :can, :can?, :action, :action!]

    define :attach_stripe_checkout_session,
      action: :attach_stripe_checkout_session,
      functions: [:subject, :can, :can?, :action, :action!]

    define :complete_stripe_order,
      action: :complete_stripe_order,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_cancelled_stripe_payment,
      action: :record_cancelled_stripe_payment,
      functions: [:subject, :can, :can?, :action, :action!]

    define :sync_stripe_metadata,
      action: :sync_stripe_metadata,
      functions: [:subject, :can, :can?, :action, :action!]

    define :mark_stripe_refund_submitted,
      action: :mark_stripe_refund_submitted,
      functions: [:subject, :can, :can?, :action, :action!]

    define :mark_stripe_refunded,
      action: :mark_stripe_refunded,
      functions: [:subject, :can, :can?, :action, :action!]

    define :mark_stripe_refund_failed,
      action: :mark_stripe_refund_failed,
      functions: [:subject, :can, :can?, :action, :action!]

    define :cancel_stripe_order_for_refund,
      action: :cancel_stripe_order_for_refund,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_dispute_state,
      action: :record_dispute_state,
      functions: [:subject, :can, :can?, :action, :action!]

    define :expire_self_serve_reservation,
      action: :expire_self_serve_reservation,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_by_stripe_checkout_session,
      action: :by_stripe_checkout_session,
      args: [:stripe_checkout_session_id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_by_stripe_payment_intent,
      action: :by_stripe_payment_intent,
      args: [:stripe_payment_intent_id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_by_callless_request_id,
      action: :by_callless_request_id,
      args: [:request_id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_by_request_id_for_account,
      action: :by_request_id_for_account,
      args: [:human_account_id, :request_id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :complete_x402_skills_order,
      action: :complete_x402_skills_order,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_pending_x402_tx_hash,
      action: :record_pending_x402_tx_hash,
      functions: [:subject, :can, :can?, :action, :action!]

    define :cancel_unsettled_x402_order,
      action: :cancel_unsettled_x402_order,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_x402_skills_order,
      action: :x402_skills_order,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_account_orders_with_wallets,
      action: :account_orders_with_wallets,
      args: [:human_account_id, :wallets],
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_account_order_with_wallets,
      action: :account_order_with_wallets,
      args: [:id, :human_account_id, :wallets],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_x402_delivered_package,
      action: :x402_delivered_package,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_x402_skills_order_by_tx,
      action: :x402_skills_order_by_tx,
      get_by: [:payment_transaction_hash],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_x402_skills_order_by_payment_reference,
      action: :x402_skills_order_by_payment_reference,
      get_by: [:payment_reference],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_x402_skills_order_by_request_digest,
      action: :x402_skills_order_by_request_digest,
      args: [:request_digest],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :list_x402_promo_slots,
      action: :x402_promo_slots,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_fileverse_links,
      action: :record_fileverse_links,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_order_progress,
      action: :record_progress,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_order_artifacts_for_insight,
      action: :order_artifacts_for_insight,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :claim_x402_owner,
      action: :claim_x402_owner,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_manual_refund,
      action: :issue_manual_refund,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_skills_promo_request,
      action: :own_skills_promo_request,
      get_by: [:request_id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :admin_pilot_by_key,
      action: :admin_pilots,
      get_by: [:human_account_id, :request_id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :admin_pilot_by_enquiry,
      action: :admin_pilots,
      get_by: [:enquiry_id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :list_admin_pilots,
      action: :admin_pilots,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_admin_pilot,
      action: :admin_pilot_detail,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :log_pilot_call, functions: [:subject, :can, :can?, :action, :action!]

    define :record_pilot_invoice,
      action: :send_pilot_invoice,
      functions: [:subject, :can, :can?, :action, :action!]

    define :save_skills_promo_quote,
      action: :quote_skills_promo,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_skills_promo_payment, functions: [:subject, :can, :can?, :action, :action!]
    define :record_skills_promo_refund, functions: [:subject, :can, :can?, :action, :action!]
    define :approve_pilot_payment, functions: [:subject, :can, :can?, :action, :action!]

    define :approve_material_digest,
      action: :approve_pilot_materials,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_start,
      action: :start_pilot,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_prestart_cancellation,
      action: :end_prepaid_pilot,
      functions: [:subject, :can, :can?, :action, :action!]

    define :save_pilot_materials, functions: [:subject, :can, :can?, :action, :action!]

    define :store_pilot_stage,
      action: :stage_pilot,
      functions: [:subject, :can, :can?, :action, :action!]

    define :release_pilot, functions: [:subject, :can, :can?, :action, :action!]

    define :read_pilot_materials,
      action: :admin_materials,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_pilot_stage,
      action: :admin_review_file,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_founder_trace,
      action: :admin_trace,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_released_trace,
      action: :released_trace,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :request_order, action: :request, functions: [:subject, :can, :can?, :action, :action!]

    define :list_pilot_refunds,
      action: :refunds_due,
      functions: [:subject, :can, :can?, :action, :action!]

    define :list_my_orders, action: :mine, functions: [:subject, :can, :can?, :action, :action!]

    define :get_my_order,
      action: :own,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_order_for_project,
      action: :delivery_order_for_project,
      args: [:project_id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :cancel_order, action: :cancel, functions: [:subject, :can, :can?, :action, :action!]
    define :plan_adoption, functions: [:subject, :can, :can?, :action, :action!]
    define :report_adoption, functions: [:subject, :can, :can?, :action, :action!]
    define :record_handling, functions: [:subject, :can, :can?, :action, :action!]

    define :list_bridge_orders,
      action: :bridge_list,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_bridge_order,
      action: :bridge_get,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :lock_order,
      action: :bridge_lock,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_bridge_materials,
      action: :bridge_materials,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :check_order, action: :check, functions: [:subject, :can, :can?, :action, :action!]
    define :quote_order, action: :set_quote, functions: [:subject, :can, :can?, :action, :action!]

    define :authorization_order,
      action: :bridge_authorization,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :store_charge_authorization,
      action: :authorize_payment,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_cancelled_payment, functions: [:subject, :can, :can?, :action, :action!]
    define :record_pilot_refund, functions: [:subject, :can, :can?, :action, :action!]
    define :record_pilot_receipt, functions: [:subject, :can, :can?, :action, :action!]

    define :mark_order_paid,
      action: :mark_paid,
      functions: [:subject, :can, :can?, :action, :action!]

    define :expire_order, action: :expire, functions: [:subject, :can, :can?, :action, :action!]
    define :refuse_order, action: :refuse, functions: [:subject, :can, :can?, :action, :action!]
    define :claim_order, action: :claim, functions: [:subject, :can, :can?, :action, :action!]
    define :fail_order, action: :fail, functions: [:subject, :can, :can?, :action, :action!]
  end
end
