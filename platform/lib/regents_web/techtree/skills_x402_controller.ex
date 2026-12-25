defmodule RegentsWeb.Techtree.SkillsX402Controller do
  @moduledoc """
  Permissionless, call-less multi-rail Agent Skill Uplift endpoints (`skills-pilot-x402-v1`):

  - `GET  /api/v1/techtree/skills/uplift` (dual-rail),
    `GET  /api/v1/techtree/skills/uplift/x402` (Base Mainnet x402 v2), and
    `GET  /api/v1/techtree/skills/uplift/mpp` (Tempo Mainnet MPP) —
    Public discovery metadata advertising `$1.00 USDC` settlement across Base
    Mainnet `x402` v2 USDC, Tempo Mainnet `MPP` USDC.e, and Circle Arc Mainnet
    USDC, Bazaar v2 metadata, both inline JSON (`skill_md` + `cases`) and
    `.tar.gz` intake requirements, and refund policy.
  - `POST /api/v1/techtree/skills/uplift` (plus `/x402` and `/mpp` aliases) —
    * Unpaid probe (`{}` with no payment headers): answers `HTTP 402 Payment Required`
      with rail-appropriate `PAYMENT-REQUIRED` (Base x402 v2) and/or HMAC-bound
      `WWW-Authenticate: Payment` (Tempo MPP) headers for x402/MPP clients and validators.
    * Unpaid preflight (payload present, no payment headers): validates `skill_md` +
      `cases` or `material_archive_base64` at `$0` cost (`422` if malformed, `402` if valid).
    * Paid request: ALWAYS validates input FIRST (`422` at `$0` cost before touching
      facilitator or RPC), verifies/settles on the chosen rail with atomic replay
      protection, optionally binds a signed-in/SIWA/wallet-matched account without
      blocking anonymous wallets, and creates an immediately `:paid` order with
      `status_url`, signed `status_token`, `package_download_url`, and Fileverse link.
  - `GET  /api/v1/techtree/skills/uplift/:id` (plus `/x402/:id` and `/mpp/:id`) —
    Private order status read authenticated by the signed `status_token` returned on `201`.
  - `GET  /api/v1/techtree/skills/uplift/:id/package` (plus `/x402/:id/package` and `/mpp/:id/package`) —
    Downloads the verified delivered `.tar.gz` package for both account-bound and
    permissionless wallet-only orders authenticated by `status_token`.
  """

  use RegentsWeb, :controller

  require Logger

  alias RegentPayments.{ReceiptVerifier, USDC, WalletProof}
  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Chain.Address

  alias Regents.Techtree.Billing.{
    FileversePublishWorker,
    Intake,
    RailCoordinator,
    SelfServe,
    StripeConfig
  }

  alias Regents.Techtree.Factory

  alias Regents.Techtree.Factory.{
    AdoptionGate,
    Fileverse,
    LiveTelemetry,
    Order,
    OrderWebhookWorker,
    PaymentRails,
    PilotInvoice,
    SkillPreflight,
    SkillsX402Promo,
    WorkerStatus
  }

  alias Regents.Techtree.Projects.Package
  alias RegentsWeb.ClientAddress

  alias RegentsWeb.Techtree.{
    ExactResponse,
    OrderEventsStream,
    Outage,
    ProjectPackageController
  }

  alias X402.Extensions.Bazaar
  alias X402.Extensions.PaymentIdentifier.ETSCache
  alias X402.PaymentRequired
  alias X402.PaymentResponse
  alias X402.PaymentSignature
  alias X402.Scheme.ExactEVM

  @offer "skills-pilot-x402-v1"
  @max_timeout_seconds 300

  @max_intake_bytes 5_242_880
  @max_intake_base64 4 * div(@max_intake_bytes + 2, 3) + 64
  @max_inline_skill_md_bytes 524_288
  @max_inline_cases 150
  @max_inline_references 25
  @max_inline_reference_bytes 262_144
  @status_token_salt "techtree_x402_order_status"
  @status_token_max_age 90 * 86_400
  @replay_cache Regents.Techtree.SkillsX402ReplayCache
  @zero_address "0x" <> String.duplicate("0", 40)
  @sha256_pattern ~r/\A[0-9a-fA-F]{64}\z/
  @nonce_pattern ~r/\A0x[0-9a-fA-F]{64}\z/
  @hex_sig_pattern ~r/\A0x[0-9a-fA-F]{2,}\z/
  @expose_headers "PAYMENT-REQUIRED, PAYMENT-RESPONSE, X-PAYMENT-RESPONSE, WWW-Authenticate, Payment-Receipt, X-Package-SHA256"

  @optional_text_limits [
    {"title", :title, 200},
    {"success", :success, 2000},
    {"customer_company", :customer_company, 200},
    {"customer_contact_name", :customer_contact_name, 200},
    {"customer_contact_email", :customer_contact_email, 320},
    {"adoption_workflow", :adoption_workflow, 500},
    {"adoption_setup", :adoption_setup, 500},
    {"adoption_owner", :adoption_owner, 200},
    {"adoption_target", :adoption_target, 500},
    {"adoption_failure_cost", :adoption_failure_cost, 500},
    {"adoption_blocker", :adoption_blocker, 500}
  ]

  @doc false
  def replay_cache_name, do: @replay_cache

  @doc "Salt used to sign and verify order-scoped `status_token` credentials."
  def status_token_salt, do: @status_token_salt

  @doc "Signs an order-scoped `status_token` credential for `order`."
  @spec sign_status_token(Order.t()) :: String.t()
  def sign_status_token(%Order{id: id, payer_wallet: payer})
      when is_binary(payer) and payer != "" do
    Phoenix.Token.sign(RegentsWeb.Endpoint, @status_token_salt, %{
      order_id: id,
      payer_wallet: payer
    })
  end

  def sign_status_token(%Order{id: id} = order) do
    Phoenix.Token.sign(RegentsWeb.Endpoint, @status_token_salt, %{
      order_id: id,
      subject: status_token_subject(order)
    })
  end

  @doc """
  Verifies a `status_token` string against an order UUID and returns `{:ok, order}`
  when the token is valid and matches the order's `payer_wallet` or Stripe session subject.
  """
  @spec verify_status_token_for_order(String.t(), String.t()) ::
          {:ok, Order.t()} | :unauthorized | :not_found | :database_down | false
  def verify_status_token_for_order(order_id, token)
      when is_binary(order_id) and is_binary(token) do
    trimmed = String.trim(token)

    with false <- trimmed == "",
         {:ok, %{order_id: token_order_id} = token_data} <- verify_status_token(trimmed),
         {:ok, uuid} <- cast_uuid(order_id),
         true <- token_order_id == uuid,
         {:ok, order} <- fetch_x402_order(uuid),
         true <- token_matches_order?(token_data, order) do
      {:ok, order}
    else
      true -> :unauthorized
      other -> other
    end
  end

  def verify_status_token_for_order(_, _), do: :unauthorized

  defp status_token_subject(%Order{stripe_checkout_session_id: sid})
       when is_binary(sid) and sid != "",
       do: "stripe:" <> sid

  defp status_token_subject(%Order{id: id}), do: "order:" <> id

  defp token_matches_order?(%{payer_wallet: token_payer}, %Order{payer_wallet: order_payer})
       when is_binary(token_payer) and is_binary(order_payer) do
    String.downcase(token_payer) == String.downcase(order_payer)
  end

  defp token_matches_order?(
         %{subject: "stripe:" <> sid},
         %Order{stripe_checkout_session_id: order_sid}
       )
       when is_binary(order_sid) do
    sid == order_sid
  end

  defp token_matches_order?(%{subject: "order:" <> oid}, %Order{id: id} = order) do
    oid == id and Order.stripe_rail?(order)
  end

  defp token_matches_order?(_, _), do: false

  def preflight(conn, _params) do
    conn
    |> ExactResponse.put_api_headers()
    |> put_cors_headers()
    |> put_resp_header("access-control-allow-methods", "GET, POST, OPTIONS")
    |> put_resp_header(
      "access-control-allow-headers",
      "Payment-Signature, X-Payment, Authorization, X-Arc-Tx-Hash, X-Order-Status-Token, Idempotency-Key, X-Idempotency-Key, Signature, Signature-Input, X-SIWA-Receipt, X-SIWA-Signature, X-SIWA-Signature-Input, X-Key-Id, X-Timestamp, X-Agent-Wallet-Address, X-Agent-Chain-Id, Content-Digest, X-CSRF-Token, Content-Type"
    )
    |> put_resp_header("access-control-max-age", "600")
    |> put_resp_header("vary", "Origin, Access-Control-Request-Headers")
    |> send_resp(:no_content, "")
  end

  def discovery(conn, _params) do
    treasury = PilotInvoice.treasury()
    lane = endpoint_lane(conn)
    mode = endpoint_mode(conn)
    endpoint = resource_url(conn)
    offer = SelfServe.offer_for_lane(lane)
    price_cents = SelfServe.price_cents(lane)
    promo = current_slot_summary(lane)
    price_usdc = SelfServe.price_usdc(lane, price_cents)
    price_atomic = PaymentRails.price_atomic(price_cents)
    stripe_configured? = StripeConfig.configured?()
    stripe_mpp = current_stripe_mpp_config()
    {dual_url, x402_url, mpp_url, stripe_url} = lane_endpoint_urls(lane)
    worker_status = WorkerStatus.snapshot()

    available? =
      discovery_available?(mode, treasury, stripe_configured?, not is_nil(stripe_mpp), promo)

    body =
      %{
        available: available?,
        offer: offer,
        lane: Atom.to_string(lane),
        mode: Atom.to_string(mode),
        x402_version: 2,
        scheme: "exact",
        price_usdc: price_usdc,
        price_atomic: price_atomic,
        stripe_enabled: stripe_configured?,
        stripe_mpp_enabled: not is_nil(stripe_mpp),
        worker_status: worker_status,
        why_pay: discovery_why_pay(lane),
        when_not_to_pay: discovery_when_not_to_pay(lane),
        expected_turnaround_minutes: discovery_turnaround_minutes(lane),
        endpoint_router: discovery_endpoint_router(),
        webhook_support: %{
          field: "webhook_url",
          optional: true,
          signature_header: "X-Techtree-Webhook-Signature",
          signature_format: "sha256=<hmac-sha256(status_token, raw_body)>",
          events: [
            "techtree.order.delivered",
            "techtree.order.failed",
            "techtree.order.cancelled"
          ],
          requirement:
            "Public https:// URL (no loopback, RFC1918, link-local, raw IP, or embedded credentials). Techtree posts a signed JSON callback when the run finishes so agents do not have to hold a turn open polling."
        },
        promo: promo,
        fileverse_enabled: Fileverse.configured?(),
        network: discovery_network(mode),
        asset: discovery_asset(mode),
        pay_to: treasury,
        signing_domain: USDC.signing_domain(),
        max_timeout_seconds: @max_timeout_seconds,
        endpoint: endpoint,
        endpoints: %{
          dual: dual_url,
          base_x402: x402_url,
          tempo_mpp: mpp_url,
          stripe_mpp: mpp_url,
          stripe: stripe_url
        },
        recipient_account_required: false,
        authentication: %{
          required: false,
          optional: true,
          reason:
            "Permissionless pay-per-call via Base x402, Tempo MPP, Stripe MPP (Shared Payment Tokens), or Stripe Checkout. No Regents account is required—the 201 Created response returns a signed status_token for status polling, Fileverse links, and verified .tar.gz package downloads. Signed-in accounts or paired SIWA agents are optionally linked automatically.",
          methods: ["none_wallet_only", "paired_siwa_agent", "signed_in_session"]
        },
        input_modes: discovery_input_modes(lane),
        required_fields: discovery_required_fields(lane, worker_status),
        rails:
          discovery_rails_for_mode(
            mode,
            treasury,
            price_cents,
            stripe_configured?,
            stripe_url,
            stripe_mpp
          ),
        archive_requirements: archive_requirements(lane),
        refund_policy: refund_policy(lane),
        bazaar: bazaar_extension(lane),
        instructions: discovery_instructions(lane, endpoint, stripe_url, price_usdc),
        examples: discovery_examples(lane, endpoint, mpp_url, stripe_url)
      }
      |> put_lane_deliverables(lane)

    conn
    |> ExactResponse.put_api_headers()
    |> put_cors_headers()
    |> put_resp_header("cache-control", "no-store")
    |> json(body)
  end

  defp discovery_available?(:stripe, _treasury, stripe_configured?, _stripe_mpp?, promo),
    do: stripe_configured? and promo.open

  defp discovery_available?(:mpp, treasury, _stripe_configured?, stripe_mpp?, promo),
    do: (not is_nil(treasury) or stripe_mpp?) and promo.open

  defp discovery_available?(:dual, treasury, stripe_configured?, stripe_mpp?, promo),
    do: (not is_nil(treasury) or stripe_configured? or stripe_mpp?) and promo.open

  defp discovery_available?(_crypto, treasury, _stripe_configured?, _stripe_mpp?, promo),
    do: not is_nil(treasury) and promo.open

  defp discovery_network(:mpp), do: PaymentRails.tempo_network()
  defp discovery_network(_mode), do: USDC.network()

  defp discovery_asset(:mpp), do: PaymentRails.tempo_asset()
  defp discovery_asset(_mode), do: USDC.asset()

  def create(conn, params) do
    conn =
      conn
      |> ExactResponse.put_api_headers()
      |> put_cors_headers()

    lane = endpoint_lane(conn)
    mode = endpoint_mode(conn)
    payment_submission = extract_payment(conn, params)

    if payment_submission == :none and not has_submission_input?(params) do
      handle_unpaid_probe(conn, lane, mode, params)
    else
      handle_submission(conn, lane, params, mode, payment_submission)
    end
  end

  @doc """
  1-call Skill edit checker (`POST /api/v1/techtree/skills/check`).

  Defaults to an instant `$0` static preflight diff + secret scan + contrast
  check (`dry_run: true`) when no payment header or `dry_run: false` is sent;
  when `dry_run: false` (or a payment credential / `rail: "stripe"` is passed),
  delegates directly into the 3-rail paired Skill check workflow.
  """
  def check_skill(conn, params) when is_map(params) do
    payment_submission = extract_payment(conn, params)
    rail = params |> Map.get("rail") |> binary_or_empty() |> String.trim() |> String.downcase()
    tier = skill_check_tier(params)
    dry_run? = skill_check_dry_run?(params, payment_submission, rail)

    if dry_run? do
      render_skill_check_preview(conn, params, tier)
    else
      forwarded =
        params
        |> Map.put("mode", "adoption_gate")
        |> Map.put("gate_tier", tier)
        |> Map.drop(["dry_run", "depth"])

      if rail == "stripe" do
        create_stripe(conn, forwarded)
      else
        create(conn, forwarded)
      end
    end
  end

  defp render_skill_check_preview(conn, params, tier) do
    preview =
      AdoptionGate.preview_gate(
        Map.get(params, "current_skill_md") || Map.get(params, "skill_md"),
        Map.get(params, "proposed_skill_md"),
        encode_cases_for_preview(Map.get(params, "cases")),
        tier
      )

    price_usdc = tier |> AdoptionGate.price_cents_for_tier() |> SkillsX402Promo.price_usdc()
    target_model = resolve_skill_check_model(params)
    target_effort = resolve_skill_check_effort(params, target_model)
    model_tier = SkillsX402Promo.tier_for_model(target_model)
    target_harness = resolve_skill_check_harness(params)

    resolved_profiles =
      SkillsX402Promo.resolve_target_profiles(%{
        "skill_name" => Map.get(params, "skill_name") || Map.get(params, "title"),
        "current_skill_md" => Map.get(params, "current_skill_md") || Map.get(params, "skill_md"),
        "proposed_skill_md" => Map.get(params, "proposed_skill_md"),
        "target_model" => target_model,
        "target_effort" => target_effort,
        "target_harness" => target_harness,
        "target_tiers" => Map.get(params, "target_tiers"),
        "target_profiles" => Map.get(params, "target_profiles")
      })

    deliverable_variants = Enum.map(resolved_profiles, & &1["variant_id"])
    pricing_quote = SkillsX402Promo.quote_profiles(resolved_profiles)
    origin = RegentsWeb.Endpoint.url()

    payment_instructions = %{
      payment_link: "#{origin}/api/v1/techtree/skills/uplift/mpp",
      stripe_checkout_link: "#{origin}/api/v1/techtree/skills/uplift/stripe",
      agent:
        "POST to #{origin}/api/v1/techtree/skills/uplift/mpp with `npx @stripe/link-cli mpp pay` (Stripe SPT), `tempo request -X POST` (Tempo USDC.e), or `purl -X POST #{origin}/api/v1/techtree/skills/uplift/x402` (Base USDC).",
      browser:
        "POST #{origin}/api/v1/techtree/skills/uplift/stripe to receive a hosted Stripe Checkout URL for card, Apple Pay, or Link."
    }

    conn
    |> ExactResponse.put_api_headers()
    |> put_cors_headers()
    |> put_status(:ok)
    |> json(%{
      status: "preview",
      cost_usd: 0.0,
      ready: preview.ready?,
      blocked: preview.blocked?,
      headline: skill_check_headline(preview, depth_label_for_tier(tier), price_usdc),
      next_step: skill_check_next_step(preview, price_usdc),
      target_model: target_model,
      target_effort: target_effort,
      model_tier: model_tier,
      target_harness: target_harness,
      resolved_profiles: resolved_profiles,
      deliverable_variants: deliverable_variants,
      pricing_quote: pricing_quote,
      payment_instructions: payment_instructions,
      available_tiers: SkillsX402Promo.model_tiers(),
      depth: depth_label_for_tier(tier),
      price_usdc: price_usdc,
      diff: %{
        current_words: preview.current_words,
        proposed_words: preview.proposed_words,
        word_delta: preview.word_delta,
        added_lines: preview.added_lines,
        removed_lines: preview.removed_lines
      },
      cases: %{
        total: preview.total_cases,
        intervene: preview.intervene_count,
        back_off: preview.back_off_count,
        error: preview.cases_error
      },
      findings: preview.findings,
      for_agents: %{
        ready_to_run: preview.ready?,
        blocked: preview.blocked?,
        target_model: target_model,
        target_effort: target_effort,
        model_tier: model_tier,
        target_harness: target_harness,
        profile_count: length(resolved_profiles),
        deliverable_variants: deliverable_variants,
        total_usdc: pricing_quote["total_usdc"],
        bundle_savings_usdc: pricing_quote["bundle_savings_usdc"],
        payment_link: payment_instructions.payment_link,
        recommended_next_call:
          if(preview.ready?, do: "techtree_check_skill(dry_run=false)", else: "fix_inputs_first"),
        cli_command: "regents techtree skills check --stdin"
      }
    })
  end

  defp resolve_skill_check_model(params) do
    non_empty_trimmed(Map.get(params, "target_model") || Map.get(params, "preferred_model")) ||
      SkillsX402Promo.default_model_id()
  end

  defp resolve_skill_check_effort(params, model) do
    case SkillsX402Promo.validate_target_effort(Map.get(params, "target_effort"), model) do
      {:ok, eff} when is_binary(eff) -> eff
      _ -> SkillsX402Promo.default_effort_for(model)
    end
  end

  defp resolve_skill_check_harness(params) do
    case AdoptionGate.validate_target_harness(Map.get(params, "target_harness")) do
      {:ok, harness} -> harness
      _ -> "claude-code"
    end
  end

  defp skill_check_headline(%{blocked?: true, cases_error: err}, _depth, _price)
       when is_binary(err),
       do: err

  defp skill_check_headline(%{blocked?: true}, _depth, _price),
    do: "Blocked at $0 preview: remove detected secrets before running."

  defp skill_check_headline(%{identical?: true}, _depth, _price),
    do: "Current and proposed Skill match verbatim — edit proposed_skill_md first."

  defp skill_check_headline(%{ready?: true, total_cases: 0}, depth, price),
    do:
      "Ready for $#{price} #{depth} Skill check — paired cases will be synthesized automatically."

  defp skill_check_headline(
         %{ready?: true, total_cases: n, intervene_count: i, back_off_count: b},
         depth,
         price
       ),
       do:
         "Ready for $#{price} #{depth} Skill check — #{n} custom case(s) (#{i} intervene, #{b} back-off)."

  defp skill_check_headline(_preview, _depth, _price),
    do: "Supply both current_skill_md and proposed_skill_md to preview a Skill check."

  defp skill_check_next_step(%{blocked?: true}, _price_usdc),
    do: "Remove detected secrets or fix the cases JSON, then re-run this $0 preview."

  defp skill_check_next_step(%{ready?: true}, price_usdc),
    do:
      "Run with dry_run: false (or pay $#{price_usdc} via Base x402, Tempo MPP, or Stripe) to verify this edit on held-out cases."

  defp skill_check_next_step(_preview, _price_usdc),
    do: "Supply both current_skill_md and a modified proposed_skill_md to run the check."

  defp skill_check_dry_run?(params, payment_submission, rail) do
    cond do
      payment_submission != :none -> false
      rail == "stripe" and Map.get(params, "dry_run") != true -> false
      Map.get(params, "dry_run") in [false, "false", "0", 0] -> false
      true -> true
    end
  end

  defp skill_check_tier(params) do
    raw = params["depth"] || params["gate_tier"]

    case raw |> binary_or_empty() |> String.trim() |> String.downcase() do
      "quick" -> "standard"
      "standard" -> if(Map.has_key?(params, "depth"), do: "extended", else: "standard")
      "extended" -> "extended"
      "deep" -> "deep"
      _ -> "standard"
    end
  end

  defp binary_or_empty(value) when is_binary(value), do: value
  defp binary_or_empty(_value), do: ""

  defp depth_label_for_tier("extended"), do: "standard"
  defp depth_label_for_tier("deep"), do: "deep"
  defp depth_label_for_tier(_), do: "quick"

  defp encode_cases_for_preview(nil), do: nil
  defp encode_cases_for_preview(raw) when is_binary(raw), do: raw
  defp encode_cases_for_preview(list) when is_list(list), do: Jason.encode!(list)
  defp encode_cases_for_preview(_), do: nil

  def create_stripe(conn, params) do
    conn =
      conn
      |> ExactResponse.put_api_headers()
      |> put_cors_headers()

    lane = endpoint_lane(conn)

    with :ok <- admit_rate_limit(conn),
         {:ok, material} <- validate_archive(lane, params),
         {:ok, buyer_attrs} <- validate_buyer_fields(lane, params, material, conn),
         {:ok, cfg} <- fetch_stripe_config(conn) do
      buyer_attrs =
        buyer_attrs
        |> attach_optional_recipient(conn)
        |> maybe_put_lane_mode_pricing(lane, material)

      default_origin = hd(cfg.return_origins)

      success_url =
        non_empty_trimmed(params["success_url"]) ||
          "#{default_origin}/techtree/track/{ORDER_ID}?checkout=success"

      cancel_url =
        non_empty_trimmed(params["cancel_url"]) ||
          "#{default_origin}/techtree/track/{ORDER_ID}?checkout=cancelled"

      run_stripe_checkout_start(conn, lane, cfg, material, buyer_attrs, success_url, cancel_url)
    else
      :billing_not_configured ->
        RegentsWeb.Techtree.Plugs.BillingConfigured.call(conn, [])

      error ->
        send_create_error(conn, error, lane)
    end
  end

  defp fetch_stripe_config(conn) do
    case Map.get(conn.assigns, :techtree_stripe) do
      %StripeConfig{} = cfg ->
        {:ok, cfg}

      _ ->
        case StripeConfig.get() do
          {:ok, cfg} -> {:ok, cfg}
          :error -> :billing_not_configured
        end
    end
  end

  defp run_stripe_checkout_start(conn, lane, cfg, material, buyer_attrs, success_url, cancel_url) do
    case Outage.read(fn ->
           RailCoordinator.start_stripe_checkout(
             lane,
             cfg,
             material,
             buyer_attrs,
             success_url,
             cancel_url
           )
         end) do
      {:ok, {:ok, order, checkout_url, resumed?}} ->
        send_stripe_order_created(conn, order, checkout_url, resumed?, lane)

      {:ok, {:error, code, message, hint}} ->
        send_stripe_create_error(conn, code, message, hint, lane)

      :database_down ->
        unavailable(conn)
    end
  end

  defp send_stripe_order_created(conn, order, checkout_url, resumed?, lane) do
    status_token = sign_status_token(order)
    runbook_meta = runbook_metadata(order.runbook)

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("vary", "Authorization")
    |> put_status(201)
    |> json(%{
      order_id: order.id,
      offer: order.offer,
      lane: Atom.to_string(order.lane),
      state: order.state,
      active: Order.active?(order),
      resumed: resumed?,
      preferred_model: order.preferred_model,
      target_model: order.preferred_model,
      skill_mode: skill_mode_for_env_mode(runbook_meta.env_mode),
      env_mode: runbook_meta.env_mode,
      payment_rail: "stripe_checkout",
      checkout_url: checkout_url,
      stripe_checkout_session_id: order.stripe_checkout_session_id,
      stripe_expires_at: order.stripe_expires_at,
      payment: RailCoordinator.serialize_payment(order, checkout_url),
      entitlement: RailCoordinator.serialize_entitlement(order),
      owner_linked: is_integer(order.human_account_id),
      owner_order_url:
        if(is_integer(order.human_account_id), do: url(~p"/techtree/account/orders/#{order.id}")),
      material_sha256: order.material_sha256,
      material_size: order.material_size,
      tracking_url: "#{url(~p"/techtree/track/#{order.id}")}#token=#{status_token}",
      status_url: status_url(conn, order.id),
      events_url: events_url(conn, order.id),
      package_download_url: package_url(conn, order.id),
      status_token: status_token,
      promo: current_slot_summary(lane),
      refund_policy: refund_policy(lane, order.accepted_max_cents)
    })
  end

  defp send_stripe_create_error(conn, :promo_sold_out, message, hint, lane) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_status(410)
    |> json(%{
      error: %{code: "promo_sold_out", message: message, hint: hint},
      promo: current_slot_summary(lane)
    })
  end

  defp send_stripe_create_error(conn, code, message, hint, _lane)
       when code in [:invalid_return_url] do
    ExactResponse.send_error(conn, 422, code, message, hint)
  end

  defp send_stripe_create_error(conn, code, message, hint, _lane)
       when code in [:request_conflict, :checkout_session_expired, :order_closed] do
    ExactResponse.send_error(conn, 409, code, message, hint)
  end

  defp send_stripe_create_error(conn, code, message, hint, _lane)
       when code in [:billing_provider_failed, :invalid_checkout_response] do
    ExactResponse.send_error(conn, 502, code, message, hint)
  end

  defp send_stripe_create_error(conn, code, message, hint, _lane) do
    ExactResponse.send_error(conn, 503, code, message, hint)
  end

  defp handle_unpaid_probe(conn, lane, mode, params) do
    price_cents = resolve_lane_price_cents(lane, params)

    with :ok <- admit_rate_limit(conn),
         {:ok, treasury, stripe_mpp} <- fetch_rail_config(mode),
         {:ok, promo} <- check_promo_slots(lane) do
      {payment_required, mpp_challenges} =
        build_mode_challenges(conn, lane, mode, treasury,
          stripe_mpp: stripe_mpp,
          price_cents: price_cents
        )

      send_payment_required(
        conn,
        lane,
        mode,
        {payment_required, mpp_challenges},
        treasury,
        nil,
        promo,
        price_cents
      )
    else
      error -> send_create_error(conn, error, lane)
    end
  end

  defp handle_submission(conn, lane, params, mode, payment_submission) do
    with :ok <- admit_rate_limit(conn),
         {:ok, treasury, stripe_mpp} <- fetch_rail_config(mode),
         {:ok, material} <- validate_archive(lane, params),
         {:ok, buyer_attrs} <- validate_buyer_fields(lane, params, material, conn) do
      mode_or_tier =
        lane_mode_or_tier_from_params(lane, params) ||
          material[:gate_tier] ||
          material[:env_mode]

      price_cents =
        if lane == :skills and
             (adoption_gate_requested?(params) or material[:skill_mode] == "adoption_gate"),
           do: SelfServe.price_cents_for_mode(:skills, mode_or_tier),
           else: resolve_lane_price_cents(lane, params)

      cogs_cap_cents = SelfServe.cogs_cap_cents_for_mode(lane, mode_or_tier)

      buyer_attrs =
        buyer_attrs
        |> attach_optional_recipient(conn)
        |> maybe_put_lane_mode_pricing(lane, material)

      {payment_required, mpp_challenges} =
        build_mode_challenges(conn, lane, mode, treasury,
          material_sha256: material.sha256,
          stripe_mpp: stripe_mpp,
          price_cents: price_cents
        )

      all_x402_requirements =
        if is_binary(treasury) do
          PaymentRails.x402_requirements(treasury, @max_timeout_seconds, price_cents)
        else
          []
        end

      sub = %{
        lane: lane,
        offer: SelfServe.offer_for_lane(lane),
        price_cents: price_cents,
        diagnostic_fee_cents: SelfServe.diagnostic_fee_cents(lane),
        cogs_cap_cents: cogs_cap_cents,
        mode: mode,
        treasury: treasury,
        stripe_mpp: stripe_mpp,
        requirements: all_x402_requirements,
        payment_required: payment_required,
        mpp_challenges: mpp_challenges,
        material: material,
        buyer_attrs: buyer_attrs,
        params: params
      }

      dispatch_payment_submission(conn, payment_submission, sub)
    else
      error -> send_create_error(conn, error, lane)
    end
  end

  defp resolve_lane_price_cents(:skills, params) do
    if adoption_gate_requested?(params) do
      SelfServe.price_cents_for_mode(:skills, lane_mode_or_tier_from_params(:skills, params))
    else
      SelfServe.price_cents(:skills)
    end
  end

  defp resolve_lane_price_cents(:trace_autofa, params) do
    SelfServe.price_cents_for_mode(
      :trace_autofa,
      lane_mode_or_tier_from_params(:trace_autofa, params)
    )
  end

  defp resolve_lane_price_cents(:codebase_rl, params) do
    SelfServe.price_cents_for_mode(
      :codebase_rl,
      lane_mode_or_tier_from_params(:codebase_rl, params)
    )
  end

  defp resolve_lane_price_cents(lane, _params), do: SelfServe.price_cents(lane)

  defp lane_mode_or_tier_from_params(:skills, params) when is_map(params) do
    if adoption_gate_requested?(params) do
      raw = params["gate_tier"] || params["tier"] || params["env_mode"] || "standard"

      case AdoptionGate.normalize_tier(raw) do
        {:ok, tier} -> AdoptionGate.env_mode_for_tier(tier)
        _ -> "adoption_gate"
      end
    end
  end

  defp lane_mode_or_tier_from_params(:trace_autofa, %{"mode" => mode}) when is_binary(mode),
    do: mode |> String.trim() |> String.downcase()

  defp lane_mode_or_tier_from_params(:codebase_rl, %{"model_tier" => tier}) when is_binary(tier),
    do: tier |> String.trim() |> String.downcase()

  defp lane_mode_or_tier_from_params(:codebase_rl, _params), do: "standard"
  defp lane_mode_or_tier_from_params(_, _), do: nil

  defp maybe_put_lane_mode_pricing(buyer_attrs, :skills, material) do
    if material[:skill_mode] == "adoption_gate" or
         AdoptionGate.adoption_gate_env_mode?(buyer_attrs[:env_mode]) do
      tier = material[:gate_tier] || buyer_attrs[:env_mode] || "standard"

      buyer_attrs
      |> Map.put(:price_cents, SelfServe.price_cents_for_mode(:skills, tier))
      |> Map.put(:cogs_cap_cents, SelfServe.cogs_cap_cents_for_mode(:skills, tier))
    else
      buyer_attrs
    end
  end

  defp maybe_put_lane_mode_pricing(buyer_attrs, :trace_autofa, material) do
    mode = material[:autofa_mode]

    buyer_attrs
    |> Map.put(:price_cents, SelfServe.price_cents_for_mode(:trace_autofa, mode))
    |> Map.put(:cogs_cap_cents, SelfServe.cogs_cap_cents_for_mode(:trace_autofa, mode))
  end

  defp maybe_put_lane_mode_pricing(buyer_attrs, :codebase_rl, material) do
    tier = material[:model_tier] || "standard"

    buyer_attrs
    |> Map.put(:model_tier, tier)
    |> Map.put(:preferred_model, material[:codebase_rl_model] || buyer_attrs[:preferred_model])
    |> Map.put(:price_cents, SelfServe.price_cents_for_mode(:codebase_rl, tier))
    |> Map.put(:cogs_cap_cents, SelfServe.cogs_cap_cents_for_mode(:codebase_rl, tier))
  end

  defp maybe_put_lane_mode_pricing(buyer_attrs, _lane, _material), do: buyer_attrs

  defp dispatch_payment_submission(conn, :none, sub), do: handle_unpaid_challenge(conn, sub)

  defp dispatch_payment_submission(conn, {:x402, raw_payment}, %{treasury: t} = sub)
       when is_binary(t),
       do: handle_x402_submission(conn, raw_payment, sub)

  defp dispatch_payment_submission(conn, {:x402, _raw_payment}, sub),
    do: send_create_error(conn, :treasury_unconfigured, sub.lane)

  defp dispatch_payment_submission(conn, {:mpp, raw_token}, sub),
    do: handle_mpp_submission(conn, raw_token, sub)

  defp dispatch_payment_submission(conn, {:arc_tx_hash, raw_hash}, %{treasury: t} = sub)
       when is_binary(t),
       do: dispatch_arc_tx_submission(conn, raw_hash, sub)

  defp dispatch_payment_submission(conn, {:arc_tx_hash, _raw_hash}, sub),
    do: send_create_error(conn, :treasury_unconfigured, sub.lane)

  defp handle_unpaid_challenge(conn, sub) do
    case check_promo_slots(sub.lane) do
      {:ok, promo} ->
        send_payment_required(
          conn,
          sub.lane,
          sub.mode,
          {sub.payment_required, sub.mpp_challenges},
          sub.treasury,
          sub.material
          |> Map.put(:preferred_model, sub.buyer_attrs[:preferred_model])
          |> Map.put(:target_effort, sub.buyer_attrs[:target_effort])
          |> Map.put(:env_mode, sub.buyer_attrs[:env_mode])
          |> Map.put(:repo_url, sub.buyer_attrs[:repo_url]),
          promo,
          sub.price_cents
        )

      error ->
        send_create_error(conn, error, sub.lane)
    end
  end

  defp dispatch_arc_tx_submission(conn, raw_hash, sub) do
    case check_promo_slots(sub.lane) do
      {:ok, _promo} -> handle_arc_tx_submission(conn, raw_hash, sub)
      error -> send_create_error(conn, error, sub.lane)
    end
  end

  defp send_create_error(conn, error, lane \\ :skills)

  defp send_create_error(conn, {tag, retry_after}, lane) when tag in [:limited, :rate_limited] do
    label = lane_label(lane)

    conn
    |> put_resp_header("retry-after", Integer.to_string(retry_after))
    |> ExactResponse.send_error(
      429,
      :rate_limited,
      "Too many #{label} requests from this address.",
      "Wait #{retry_after} seconds and try again."
    )
  end

  defp send_create_error(conn, :treasury_unconfigured, lane) do
    label = lane_label(lane)
    {dual_url, _, _, _} = lane_endpoint_urls(lane)

    ExactResponse.send_error(
      conn,
      503,
      :x402_not_configured,
      "Call-less #{label} payments are not configured on this host.",
      "Configure TECHTREE_SKILLS_PILOT_TREASURY (or TECHTREE_STRIPE_NETWORK_ID for Stripe MPP) or check GET #{dual_url}."
    )
  end

  defp send_create_error(conn, {:unprocessable, code, message, hint}, _lane) do
    ExactResponse.send_error(conn, 422, code, message, hint)
  end

  defp send_create_error(conn, {:promo_sold_out, promo}, lane) do
    label = lane_label(lane)
    {dual_url, _, _, _} = lane_endpoint_urls(lane)

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_status(410)
    |> json(%{
      error: %{
        code: "promo_sold_out",
        message:
          "All #{promo.max_slots} self-serve $#{promo.price_usdc} #{label} slots are currently filled.",
        hint: "No payment was charged. Check GET #{dual_url} later or contact build@regents.sh."
      },
      promo: promo
    })
  end

  defp send_create_error(conn, :database_down, _lane), do: unavailable(conn)

  defp lane_label(:environments), do: "Environment Uplift"
  defp lane_label(:trace_autofa), do: "Trace Failure Analysis"
  defp lane_label(:codebase_rl), do: "Tier 1 Codebase RL"
  defp lane_label(:evals), do: "Personal Agent Setup Judgment"
  defp lane_label(_), do: "Skill Uplift"

  def show(conn, %{"id" => id}) do
    conn =
      conn
      |> ExactResponse.put_api_headers()
      |> put_cors_headers()

    case authorize_status_order(conn, id) do
      {:ok, order} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> json(serialize_status(order, conn))

      error ->
        send_status_auth_error(conn, error)
    end
  end

  def events(conn, %{"id" => id} = params) do
    conn = put_cors_headers(conn)

    case authorize_status_order(conn, id) do
      {:ok, order} ->
        once? = params["once"] in ["1", "true", true]

        OrderEventsStream.stream(
          conn,
          order,
          fn uuid -> fetch_x402_order(uuid) end,
          fn current -> serialize_status(current, conn) end,
          once: once?
        )

      error ->
        conn
        |> ExactResponse.put_api_headers()
        |> send_status_auth_error(error)
    end
  end

  @doc "POST download variant used by forms submitting `status_token` in the request body."
  def download_package(conn, params), do: package(conn, params)

  def package(conn, %{"id" => id} = params) do
    conn =
      conn
      |> ExactResponse.put_api_headers()
      |> put_cors_headers()

    with {:ok, order} <- authorize_status_order(conn, id, params),
         {:ok, deliverable} <- load_deliverable_package(order) do
      conn
      |> put_resp_header("x-package-sha256", deliverable.package_sha256)
      |> ProjectPackageController.send_package(deliverable)
    else
      {:not_delivered, state} ->
        ExactResponse.send_error(
          conn,
          409,
          :package_not_delivered,
          "This #{lane_label(endpoint_lane(conn))} order is currently #{state}; the package is not ready to download yet.",
          "Poll status_url until state is delivered, then retry GET #{package_url(conn, id)}."
        )

      :package_not_found ->
        ExactResponse.send_error(
          conn,
          404,
          :package_not_found,
          "The delivered package for this order could not be found.",
          "Check your status_url Fileverse links or contact build@regents.sh with your order_id."
        )

      error ->
        send_status_auth_error(conn, error)
    end
  end

  defp load_deliverable_package(%{
         state: :delivered,
         delivered_project_id: project_id,
         human_account_id: owner_id
       })
       when is_binary(project_id) and is_integer(owner_id) do
    case Outage.read(fn ->
           ProjectPackageController.read_package(project_id,
             actor: %Human{human_account_id: owner_id}
           )
         end) do
      {:ok, %{} = project} -> {:ok, project}
      {:ok, nil} -> :package_not_found
      :database_down -> :database_down
    end
  end

  defp load_deliverable_package(%{state: :delivered, id: order_id, title: title}) do
    case Outage.read(fn -> Factory.get_x402_delivered_package(order_id) end) do
      {:ok, {:ok, %{staged_archive: bytes, staged_sha256: sha}}}
      when is_binary(bytes) and is_binary(sha) ->
        {:ok,
         %{id: order_id, title: title || "skill-uplift", package: bytes, package_sha256: sha}}

      {:ok, _} ->
        :package_not_found

      :database_down ->
        :database_down
    end
  end

  defp load_deliverable_package(%{state: state}), do: {:not_delivered, state}

  defp authorize_status_order(conn, id, params \\ %{}) do
    case extract_status_token(conn, params) do
      {:ok, token} ->
        with {:ok, %{order_id: token_order_id} = token_data} <- verify_status_token(token),
             {:ok, uuid} <- cast_uuid(id),
             true <- token_order_id == uuid,
             {:ok, order} <- fetch_x402_order(uuid),
             true <- token_matches_order?(token_data, order) do
          {:ok, order}
        end

      :unauthorized ->
        authorize_authenticated_owner(conn, id)
    end
  end

  defp authorize_authenticated_owner(conn, id) do
    account = conn.assigns[:current_human_account]

    case recipient_human_account_id(conn.assigns) do
      owner_id when is_integer(owner_id) ->
        with {:ok, uuid} <- cast_uuid(id),
             {:ok, order} <- fetch_x402_order(uuid),
             true <-
               order.human_account_id == owner_id or Factory.account_owns_order?(account, order) do
          {:ok, order}
        end

      _ ->
        :unauthorized
    end
  end

  defp send_status_auth_error(conn, :unauthorized) do
    ExactResponse.send_error(
      conn,
      401,
      :unauthorized,
      "A valid order status token is required.",
      "Send Authorization: Bearer <status_token> or x-order-status-token from your 201 Created receipt."
    )
  end

  defp send_status_auth_error(conn, false) do
    ExactResponse.send_error(
      conn,
      401,
      :unauthorized,
      "That status token does not authorize this order.",
      "Use the status_token returned when this order was created."
    )
  end

  defp send_status_auth_error(conn, :not_found) do
    ExactResponse.send_error(
      conn,
      404,
      :order_not_found,
      "No Skill Uplift order has that id.",
      "Check the order_id returned in your 201 Created receipt."
    )
  end

  defp send_status_auth_error(conn, :database_down), do: unavailable(conn)

  # --- x402 v2 payment pipeline (Base & Arc) ---

  defp handle_x402_submission(conn, raw_payment, sub) do
    %{
      lane: lane,
      offer: offer,
      price_cents: price_cents,
      diagnostic_fee_cents: diagnostic_fee_cents,
      cogs_cap_cents: cogs_cap_cents,
      mode: mode,
      treasury: treasury,
      requirements: requirements,
      payment_required: payment_required,
      mpp_challenges: mpp_challenges,
      material: material,
      buyer_attrs: buyer_attrs
    } = sub

    with {:ok, payment, requirement, rail, payer, nonce} <-
           validate_x402_payment(raw_payment, requirements, treasury, price_cents),
         cred_digest = x402_request_digest(requirement["network"], payer, nonce, payment),
         :proceed <- check_existing_x402_attempt(cred_digest, payer, material, buyer_attrs),
         :ok <- check_durable_digest_replay(Atom.to_string(rail), cred_digest),
         {:ok, _promo} <- check_promo_slots(lane),
         replay_keys = build_x402_replay_keys(requirement["network"], payer, nonce, payment),
         :ok <- claim_replay_keys(replay_keys, material.sha256) do
      verify_and_settle_x402(conn, %{
        lane: lane,
        offer: offer,
        price_cents: price_cents,
        diagnostic_fee_cents: diagnostic_fee_cents,
        cogs_cap_cents: cogs_cap_cents,
        mode: mode,
        payment: payment,
        rail: rail,
        payer: payer,
        nonce: nonce,
        request_digest: cred_digest,
        treasury: treasury,
        requirement: requirement,
        payment_required: payment_required,
        mpp_challenges: mpp_challenges,
        replay_keys: replay_keys,
        material: material,
        buyer_attrs: buyer_attrs
      })
    else
      {:recover_paid, existing_order} ->
        {:ok, _payment, requirement, rail, _payer, _nonce} =
          validate_x402_payment(raw_payment, requirements, treasury, price_cents)

        send_already_paid_x402_order(conn, existing_order, %{
          requirement: requirement,
          rail: rail,
          material: material
        })

      :settlement_pending ->
        send_settlement_pending(conn)

      {:promo_sold_out, promo} ->
        send_create_error(conn, {:promo_sold_out, promo})

      :database_down ->
        unavailable(conn)

      {:payment_invalid, reason} ->
        send_payment_rejected(
          conn,
          lane,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          reason
        )

      :payment_replayed ->
        handle_x402_replay_or_recovery(
          conn,
          raw_payment,
          requirements,
          treasury,
          price_cents,
          material,
          buyer_attrs
        )

      :replay_cache_unavailable ->
        send_replay_cache_unavailable(conn)
    end
  end

  defp check_durable_digest_replay(rail, cred_digest) do
    case Outage.read(fn -> RailCoordinator.active_digest?(rail, cred_digest) end) do
      {:ok, true} -> :payment_replayed
      {:ok, false} -> :ok
      :database_down -> :database_down
    end
  end

  defp handle_x402_replay_or_recovery(
         conn,
         raw_payment,
         requirements,
         treasury,
         price_cents,
         material,
         buyer_attrs
       ) do
    with {:ok, payment, requirement, rail, payer, nonce} <-
           validate_x402_payment(raw_payment, requirements, treasury, price_cents),
         cred_digest = x402_request_digest(requirement["network"], payer, nonce, payment),
         {:recover_paid, existing_order} <-
           check_existing_x402_attempt(cred_digest, payer, material, buyer_attrs) do
      send_already_paid_x402_order(conn, existing_order, %{
        requirement: requirement,
        rail: rail,
        material: material
      })
    else
      :settlement_pending ->
        send_settlement_pending(conn)

      _ ->
        send_replay_conflict(
          conn,
          "This x402 payment authorization has already been submitted.",
          "Do not resubmit the same signed authorization. Sign a new EIP-3009 nonce for a new order."
        )
    end
  end

  defp check_existing_x402_attempt(cred_digest, payer, material, buyer_attrs) do
    case Outage.read(fn -> Factory.find_x402_order_by_request_digest(cred_digest) end) do
      {:ok, {:ok, nil}} ->
        :proceed

      {:ok, {:ok, %Order{paid_at: %DateTime{}} = existing}} ->
        if matching_recovery_request?(existing, buyer_attrs, material, payer) do
          {:recover_paid, existing}
        else
          :payment_replayed
        end

      {:ok, {:ok, %Order{state: :awaiting_payment}}} ->
        :settlement_pending

      {:ok, {:ok, %Order{}}} ->
        :payment_replayed

      _ ->
        :database_down
    end
  end

  defp matching_recovery_request?(existing, buyer_attrs, material, payer) do
    req_id = buyer_attrs[:request_id]
    preferred = buyer_attrs[:preferred_model]

    is_binary(req_id) and req_id != "" and
      existing.request_id == req_id and
      existing.material_sha256 == material.sha256 and
      existing.preferred_model == preferred and
      is_binary(existing.payer_wallet) and
      is_binary(payer) and
      String.downcase(existing.payer_wallet) == String.downcase(payer)
  end

  defp send_settlement_pending(conn) do
    ExactResponse.send_error(
      conn,
      409,
      :settlement_pending,
      "Payment settlement is already pending for this authorization.",
      "Do not submit another payment until on-chain status settles. Retry with the same request_id and credential to reconcile."
    )
  end

  defp verify_and_settle_x402(conn, ctx) do
    case facilitator_verify(ctx.rail, ctx.payment, ctx.requirement) do
      {:ok, %{status: status, body: %{"isValid" => true}}} when status in 200..299 ->
        settle_and_create_x402_order(conn, ctx)

      {:ok, %{status: status, body: %{"isValid" => false} = body}} when status in 200..299 ->
        release_replay_keys(ctx.replay_keys)

        reason =
          refusal_message(body["invalidReason"], "Payment verification was rejected.", ctx.lane)

        send_payment_rejected(
          conn,
          ctx.lane,
          ctx.mode,
          ctx.payment_required,
          ctx.mpp_challenges,
          ctx.treasury,
          ctx.material,
          reason
        )

      {:error,
       %X402.Facilitator.Error{
         type: :http_error,
         status: status,
         body: %{"isValid" => false} = body
       }}
      when status in 400..499 ->
        release_replay_keys(ctx.replay_keys)

        reason =
          refusal_message(body["invalidReason"], "Payment verification was rejected.", ctx.lane)

        send_payment_rejected(
          conn,
          ctx.lane,
          ctx.mode,
          ctx.payment_required,
          ctx.mpp_challenges,
          ctx.treasury,
          ctx.material,
          reason
        )

      {:error,
       %X402.Facilitator.Error{
         type: :http_error,
         status: status,
         body: %{"invalidReason" => invalid_reason}
       }}
      when status in 400..499 and is_binary(invalid_reason) ->
        release_replay_keys(ctx.replay_keys)
        reason = refusal_message(invalid_reason, "Payment verification was rejected.", ctx.lane)

        send_payment_rejected(
          conn,
          ctx.lane,
          ctx.mode,
          ctx.payment_required,
          ctx.mpp_challenges,
          ctx.treasury,
          ctx.material,
          reason
        )

      _error ->
        release_replay_keys(ctx.replay_keys)

        ExactResponse.send_error(
          conn,
          502,
          :facilitator_unavailable,
          "The x402 facilitator could not verify this payment.",
          "No payment was settled. Retry in a moment."
        )
    end
  end

  # Reserve the `:awaiting_payment` order row BEFORE calling the facilitator so
  # database errors, duplicate `request_id` submissions, and cross-machine retries
  # fail cleanly before any USDC moves. Once settlement is attempted, NEVER release
  # the replay claim so retries cannot double-settle the same authorization.
  defp settle_and_create_x402_order(conn, ctx) do
    %{
      payer: payer,
      nonce: nonce,
      treasury: treasury,
      requirement: requirement,
      replay_keys: replay_keys,
      material: material,
      buyer_attrs: buyer_attrs
    } = ctx

    pending_ref = pending_x402_payment_reference(requirement["network"], payer, nonce)

    prepare_attrs =
      buyer_attrs
      |> Map.drop([:price_cents, :cogs_cap_cents])
      |> Map.merge(%{
        lane: SelfServe.db_lane(ctx.lane),
        offer: ctx.offer,
        payment_rail: Atom.to_string(ctx.rail),
        payer_wallet: payer,
        treasury_wallet: treasury,
        payment_reference: pending_ref,
        request_digest: ctx.request_digest,
        material_archive: material.bytes,
        material_sha256: material.sha256,
        material_size: material.size,
        price_cents: ctx.price_cents,
        diagnostic_fee_cents: ctx.diagnostic_fee_cents,
        cogs_cap_cents: ctx.cogs_cap_cents
      })
      |> maybe_put_signed_in_human(conn)
      |> maybe_put_wallet_matched_human(payer)

    case Outage.read(fn -> Factory.prepare_x402_skills_order(prepare_attrs) end) do
      {:ok, {:ok, prepared_order}} ->
        dispatch_x402_settlement(conn, prepared_order, ctx)

      {:ok, {:already_paid, existing_order}} ->
        send_already_paid_x402_order(conn, existing_order, ctx)

      {:ok, {:error, :duplicate_request_id}} ->
        release_replay_keys(replay_keys)

        ExactResponse.send_error(
          conn,
          409,
          :duplicate_request_id,
          "An order with this request_id already exists for this account.",
          "No payment was settled. Use a fresh UUID for request_id or omit it."
        )

      {:ok, {:error, :settlement_pending}} ->
        ExactResponse.send_error(
          conn,
          409,
          :settlement_pending,
          "Payment settlement is already pending for this authorization.",
          "Do not submit another payment until on-chain status settles."
        )

      {:ok, {:error, :payment_conflict}} ->
        send_replay_conflict(
          conn,
          "This x402 payment authorization has already been recorded.",
          "Do not resubmit the same signed authorization. Sign a new EIP-3009 nonce for a new order."
        )

      {:ok, {:error, reason}} ->
        release_replay_keys(replay_keys)

        ExactResponse.send_error(
          conn,
          422,
          :order_preparation_failed,
          Factory.format_error(reason, "Order could not be prepared before settlement."),
          "No payment was settled. Fix the order fields and retry."
        )

      :database_down ->
        release_replay_keys(replay_keys)
        unavailable(conn)
    end
  end

  defp dispatch_x402_settlement(conn, prepared_order, ctx) do
    case facilitator_settle(ctx.rail, ctx.payment, ctx.requirement) do
      {:ok,
       %{status: status, body: %{"success" => true, "transaction" => raw_tx_hash} = settle_body}}
      when status in 200..299 and is_binary(raw_tx_hash) and raw_tx_hash != "" ->
        verify_and_complete_x402_settlement(conn, prepared_order, raw_tx_hash, settle_body, ctx)

      result ->
        handle_non_settled_x402_response(conn, prepared_order, result, ctx)
    end
  end

  defp handle_non_settled_x402_response(conn, prepared_order, result, ctx) do
    cond do
      x402_settlement_pending?(result) ->
        ExactResponse.send_error(
          conn,
          409,
          :settlement_pending,
          "Payment settlement is still pending with the facilitator.",
          "Do not submit another payment until on-chain status settles."
        )

      match?({:rejected, _}, x402_settlement_rejection(result)) ->
        {:rejected, error_reason} = x402_settlement_rejection(result)
        cancel_prepared_x402_order(prepared_order)
        reason = refusal_message(error_reason, "Payment settlement was rejected.", ctx.lane)

        send_payment_rejected(
          conn,
          ctx.lane,
          ctx.mode,
          ctx.payment_required,
          ctx.mpp_challenges,
          ctx.treasury,
          ctx.material,
          reason
        )

      true ->
        ExactResponse.send_error(
          conn,
          502,
          :settlement_uncertain,
          "The x402 facilitator did not return a clear settlement receipt.",
          "Do not pay again before checking on-chain settlement for this authorization."
        )
    end
  end

  defp x402_settlement_pending?(
         {:ok,
          %{status: status, body: %{"success" => false, "errorReason" => "settlement_pending"}}}
       )
       when status in 200..299,
       do: true

  defp x402_settlement_pending?(
         {:error,
          %X402.Facilitator.Error{
            type: :http_error,
            status: status,
            body: %{"success" => false, "errorReason" => "settlement_pending"}
          }}
       )
       when status in 400..499,
       do: true

  defp x402_settlement_pending?(_result), do: false

  defp x402_settlement_rejection({:ok, %{status: status, body: %{"success" => false} = body}})
       when status in 200..299,
       do: {:rejected, body["errorReason"]}

  defp x402_settlement_rejection(
         {:error,
          %X402.Facilitator.Error{
            type: :http_error,
            status: status,
            body: %{"success" => false} = body
          }}
       )
       when status in 400..499,
       do: {:rejected, body["errorReason"]}

  defp x402_settlement_rejection(
         {:error,
          %X402.Facilitator.Error{
            type: :http_error,
            status: status,
            body: %{"errorReason" => error_reason}
          }}
       )
       when status in 400..499 and is_binary(error_reason),
       do: {:rejected, error_reason}

  defp x402_settlement_rejection(_result), do: :uncertain

  defp verify_and_complete_x402_settlement(conn, prepared_order, raw_tx_hash, settle_body, ctx) do
    %{
      lane: lane,
      mode: mode,
      rail: rail,
      payer: payer,
      treasury: treasury,
      requirement: requirement,
      payment_required: payment_required,
      mpp_challenges: mpp_challenges,
      material: material
    } = ctx

    case ReceiptVerifier.normalize_tx_hash(raw_tx_hash) do
      {:ok, tx_hash} ->
        payment_ref = PaymentRails.payment_reference(rail, tx_hash)

        case verify_x402_onchain(rail, tx_hash, payer, treasury, requirement) do
          :ok ->
            payment_response =
              settle_body
              |> Map.put("success", true)
              |> Map.put("transaction", tx_hash)
              |> Map.put_new("network", requirement["network"])
              |> Map.put_new("payer", payer)

            {:ok, encoded_response} = PaymentResponse.encode(payment_response)

            # Claim the canonical network+tx replay key so the settled tx hash cannot
            # be replayed across rails (e.g. Arc x402 tx replayed via X-Arc-Tx-Hash or Arc MPP).
            claim_and_complete_x402_settlement(
              conn,
              prepared_order,
              tx_hash,
              payment_ref,
              encoded_response,
              ctx
            )

          {:error, reason}
          when reason in [:receipt_not_found, :rpc_unavailable, :rpc_not_configured] ->
            # BUG 3A fix: Persist the broadcast tx_hash on the held order and in the
            # durable payment_settlements ledger BEFORE returning 502 so the receipt
            # can never be orphaned when RPC lags behind facilitator settlement.
            persist_uncertain_x402_broadcast(
              prepared_order,
              rail,
              tx_hash,
              payment_ref,
              payer,
              ctx,
              settle_body
            )

            Logger.warning(
              "Techtree x402 settlement for #{requirement["network"]} could not be confirmed on-chain (#{inspect(reason)}); holding prepared order #{prepared_order.id} with tx_hash=#{tx_hash}"
            )

            ExactResponse.send_error(
              conn,
              502,
              :settlement_uncertain,
              "The x402 settlement transaction could not yet be confirmed on-chain.",
              "Do not pay again before checking on-chain settlement for this authorization."
            )

          {:error, reason} ->
            Logger.warning(
              "Techtree x402 settlement rejected by independent on-chain verification (#{inspect(reason)})"
            )

            cancel_prepared_x402_order(prepared_order)

            send_payment_rejected(
              conn,
              lane,
              mode,
              payment_required,
              mpp_challenges,
              treasury,
              material,
              x402_onchain_rejection_message(reason)
            )
        end

      {:error, reason} ->
        Logger.warning(
          "Techtree x402 settlement rejected by independent on-chain verification (#{inspect(reason)})"
        )

        cancel_prepared_x402_order(prepared_order)

        send_payment_rejected(
          conn,
          lane,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          x402_onchain_rejection_message(reason)
        )
    end
  end

  defp claim_and_complete_x402_settlement(
         conn,
         prepared_order,
         tx_hash,
         payment_ref,
         encoded_response,
         ctx
       ) do
    %{
      rail: rail,
      payer: payer,
      treasury: treasury,
      requirement: requirement,
      material: material
    } = ctx

    case claim_replay_keys([tx_replay_key(requirement["network"], tx_hash)], material.sha256) do
      :payment_replayed ->
        cancel_prepared_x402_order(prepared_order)

        send_replay_conflict(
          conn,
          "This on-chain settlement transaction has already been redeemed for an uplift order.",
          "Submit a new payment transaction rather than reusing an already-redeemed transaction hash."
        )

      status ->
        maybe_warn_replay_cache_unavailable(status, tx_hash)

        complete_settled_x402_order(
          conn,
          prepared_order,
          %{
            payer: payer,
            treasury: treasury,
            tx_hash: tx_hash,
            log_index: 0,
            payment_reference: payment_ref,
            request_digest: ctx.request_digest,
            rail: Atom.to_string(rail),
            network: requirement["network"],
            asset: requirement["asset"],
            receipt_header: {"payment-response", encoded_response}
          },
          material
        )
    end
  end

  defp maybe_warn_replay_cache_unavailable(:replay_cache_unavailable, tx_hash) do
    Logger.warning(
      "Techtree x402 local replay cache unavailable for #{tx_hash}; relying on Postgres unique settlement constraint"
    )
  end

  defp maybe_warn_replay_cache_unavailable(_status, _tx_hash), do: :ok

  defp verify_x402_onchain(rail, tx_hash, payer, treasury, requirement) do
    amount_atomic =
      case Integer.parse(to_string(requirement["amount"])) do
        {n, ""} when n > 0 -> n
        _ -> 0
      end

    rpc_url =
      case rail do
        :arc_x402 ->
          PaymentRails.arc_rpc_url()

        _ ->
          Application.get_env(:regent_payments, :base_rpc_url) ||
            Application.get_env(:regents, :base_read_rpc_url)
      end

    poll_attempts = Application.get_env(:regents, :techtree_rpc_poll_attempts, 3)
    poll_interval_ms = Application.get_env(:regents, :techtree_rpc_poll_interval_ms, 1_000)

    ReceiptVerifier.verify_transfer(%{
      tx_hash: tx_hash,
      network: requirement["network"],
      asset: requirement["asset"],
      payer: payer,
      pay_to: treasury,
      amount_atomic: amount_atomic,
      rpc_url: rpc_url,
      rpc_client: PaymentRails.evm_rpc_module(),
      poll_attempts: poll_attempts,
      poll_interval_ms: poll_interval_ms
    })
  end

  defp x402_onchain_rejection_message(:invalid_transaction_hash),
    do: "The facilitator did not return a valid on-chain transaction hash."

  defp x402_onchain_rejection_message(:transaction_reverted),
    do: "The settlement transaction reverted on-chain."

  defp x402_onchain_rejection_message(:transfer_mismatch),
    do: "No matching on-chain USDC transfer to the Techtree treasury was found."

  defp x402_onchain_rejection_message(_reason),
    do: "On-chain verification of the x402 settlement failed."

  defp pending_x402_payment_reference(network, payer, nonce) do
    digest =
      :crypto.hash(:sha256, "#{network}:#{String.downcase(payer)}:#{String.downcase(nonce)}")
      |> Base.encode16(case: :lower)

    "pending:x402:" <> digest
  end

  defp x402_request_digest(network, payer, nonce, payment) do
    sig = get_in(payment, ["payload", "signature"]) || ""

    digest =
      :crypto.hash(
        :sha256,
        "#{network}:#{String.downcase(payer)}:#{String.downcase(nonce)}:#{String.downcase(sig)}"
      )
      |> Base.encode16(case: :lower)

    "x402:" <> digest
  end

  defp cancel_prepared_x402_order(prepared_order) do
    _ = Outage.read(fn -> Factory.cancel_unsettled_x402_order(prepared_order) end)
    _ = Outage.read(fn -> RailCoordinator.cancel_settlement(prepared_order, "cancelled") end)
    :ok
  end

  defp send_already_paid_x402_order(conn, existing_order, ctx) do
    tx_hash = existing_order.payment_transaction_hash || ""

    {:ok, encoded_response} =
      PaymentResponse.encode(%{
        "success" => true,
        "transaction" => tx_hash,
        "network" => ctx.requirement["network"],
        "payer" => existing_order.payer_wallet
      })

    send_order_created(
      conn,
      existing_order,
      %{
        rail: Atom.to_string(ctx.rail),
        network: ctx.requirement["network"],
        asset: ctx.requirement["asset"],
        receipt_header: {"payment-response", encoded_response}
      },
      ctx.material
    )
  end

  defp complete_settled_x402_order(conn, prepared_order, settlement, material) do
    complete_attrs =
      %{
        payment_transaction_hash: String.downcase(settlement.tx_hash),
        payment_log_index: settlement.log_index,
        payment_reference: settlement.payment_reference,
        payer_wallet: settlement.payer
      }
      |> maybe_put_completed_wallet_human(prepared_order, settlement.payer)

    case Outage.read(fn -> Factory.complete_x402_skills_order(prepared_order, complete_attrs) end) do
      {:ok, {:ok, order}} ->
        _ = record_durable_settled_payment(order, settlement)
        send_order_created(conn, order, settlement, material)

      {:ok, {:error, reason}} ->
        Logger.error(
          "x402 settled order finalization failed order_id=#{prepared_order.id} tx_hash=#{settlement.tx_hash} reason=#{inspect(reason)}"
        )

        ExactResponse.send_error(
          conn,
          409,
          :order_creation_failed,
          Factory.format_error(reason, "Settled payment could not finalize the reserved order."),
          "Your order (#{prepared_order.id}) is saved in awaiting_payment state. Contact build@regents.sh with order_id #{prepared_order.id} and payment_transaction_hash #{settlement.tx_hash}."
        )

      :database_down ->
        Logger.error(
          "x402 settled order finalization hit database outage order_id=#{prepared_order.id} tx_hash=#{settlement.tx_hash}"
        )

        unavailable(conn)
    end
  end

  # --- MPP payment pipeline (Tempo, Arc & Stripe SPT) ---

  defp handle_mpp_submission(conn, raw_token, sub) do
    case PaymentRails.decode_and_verify_mpp_credential(
           raw_token,
           sub.treasury,
           mpp_secret(),
           price_cents: sub.price_cents,
           stripe_mpp: sub.stripe_mpp
         ) do
      {:error, reason} ->
        send_payment_rejected(
          conn,
          sub.lane,
          sub.mode,
          sub.payment_required,
          sub.mpp_challenges,
          sub.treasury,
          sub.material,
          reason
        )

      {:ok, %{challenge_memo: memo}}
      when is_binary(memo) and memo != "0x" <> sub.material.sha256 ->
        ExactResponse.send_error(
          conn,
          403,
          :payer_mismatch,
          "MPP challenge memo does not match the submitted archive digest.",
          "Request a fresh 402 challenge for this archive before submitting payment."
        )

      {:ok, %{challenge_material_sha256: sha}}
      when is_binary(sha) and sha != sub.material.sha256 ->
        ExactResponse.send_error(
          conn,
          403,
          :payer_mismatch,
          "Stripe MPP challenge metadata digest does not match the submitted archive.",
          "Request a fresh 402 challenge for this archive before submitting a Shared Payment Token."
        )

      {:ok, %{payload_type: :spt} = cred} ->
        handle_stripe_mpp_spt(conn, cred, sub)

      {:ok, %{payload_type: :hash} = cred} ->
        handle_mpp_hash_credential(conn, cred, sub)

      {:ok, %{payload_type: :transaction} = cred} ->
        broadcast_and_record_mpp_tx(conn, cred, sub)
    end
  end

  defp handle_stripe_mpp_spt(conn, cred, sub) do
    case StripeConfig.get() do
      {:ok, %StripeConfig{} = cfg} ->
        execute_stripe_mpp_spt(conn, cfg, cred, sub)

      :error ->
        ExactResponse.send_error(
          conn,
          503,
          :stripe_not_configured,
          "Stripe MPP billing is not configured on this host.",
          "Retry via Base x402 or Tempo MPP, or configure Techtree Stripe billing."
        )
    end
  end

  defp execute_stripe_mpp_spt(conn, cfg, cred, sub) do
    spt_hash = :crypto.hash(:sha256, cred.spt) |> Base.encode16(case: :lower)
    spt_key = "stripe:spt:" <> spt_hash

    case Outage.read(fn ->
           RailCoordinator.execute_stripe_spt(sub.lane, cfg, cred, sub.material, sub.buyer_attrs)
         end) do
      {:ok, {:ok, _outcome, order}} ->
        _ = claim_replay_keys([spt_key], sub.material.sha256)
        send_stripe_spt_order_created(conn, order, cred, sub.material)

      {:ok, {:error, reason}} ->
        send_stripe_spt_error(conn, reason, sub)

      :database_down ->
        unavailable(conn)
    end
  end

  defp send_stripe_spt_error(conn, :payment_replayed, _sub) do
    send_replay_conflict(
      conn,
      "This Stripe Shared Payment Token has already been redeemed for an order.",
      "Mint a fresh single-use Shared Payment Token (spt_...) for a new order, or retry with the exact same request_id and archive to recover your receipt."
    )
  end

  defp send_stripe_spt_error(conn, :settlement_pending, _sub), do: send_settlement_pending(conn)

  defp send_stripe_spt_error(conn, :duplicate_request_id, _sub) do
    ExactResponse.send_error(
      conn,
      409,
      :duplicate_request_id,
      "This request_id is already bound to a different order or Stripe Checkout session.",
      "Use a fresh UUID request_id for a new submission."
    )
  end

  defp send_stripe_spt_error(conn, {:promo_sold_out, promo}, sub),
    do: send_create_error(conn, {:promo_sold_out, promo}, sub.lane)

  defp send_stripe_spt_error(conn, {:payment_rejected, reason}, sub) do
    send_payment_rejected(
      conn,
      sub.lane,
      sub.mode,
      sub.payment_required,
      sub.mpp_challenges,
      sub.treasury,
      sub.material,
      reason
    )
  end

  defp send_stripe_spt_error(conn, {:provider_unavailable, message}, _sub) do
    ExactResponse.send_error(
      conn,
      502,
      :billing_provider_failed,
      message,
      "Retry with the same request_id and Shared Payment Token to reconcile safely."
    )
  end

  defp send_stripe_spt_error(conn, {:order_failed, message}, _sub) do
    ExactResponse.send_error(
      conn,
      409,
      :order_creation_failed,
      message,
      "Contact build@regents.sh if your card was charged."
    )
  end

  defp send_stripe_spt_order_created(conn, order, cred, material) do
    reference = order.stripe_payment_intent_id || order.payment_reference || order.id

    receipt_header_value =
      PaymentRails.encode_payment_receipt(%{
        method: "stripe",
        reference: reference,
        amount:
          Integer.to_string(
            order.accepted_max_cents ||
              SelfServe.price_cents(SelfServe.lane_for_offer(order.offer) || order.lane)
          ),
        challenge_id: cred.challenge_id,
        external_id: cred[:external_id],
        timestamp: order.paid_at || DateTime.utc_now()
      })

    send_order_created(
      conn,
      order,
      %{
        rail: "stripe_mpp",
        network: "stripe",
        asset: "usd",
        receipt_header: {"payment-receipt", receipt_header_value}
      },
      material
    )
  end

  defp handle_mpp_hash_credential(conn, cred, sub) do
    if tempo_hash_disallowed?(cred) do
      send_payment_rejected(
        conn,
        sub.lane,
        sub.mode,
        sub.payment_required,
        sub.mpp_challenges,
        sub.treasury,
        sub.material,
        "Tempo MPP challenges with a server-supplied memo require pull mode (payload type \"transaction\"); push/hash credentials are rejected per draft-tempo-charge-00."
      )
    else
      case check_promo_slots(sub.lane) do
        {:ok, _promo} -> verify_and_record_mpp_hash(conn, cred, sub)
        error -> send_create_error(conn, error, sub.lane)
      end
    end
  end

  defp tempo_hash_disallowed?(%{method: "tempo"} = cred) do
    cred[:supported_modes] == ["pull"] or
      (is_binary(cred[:challenge_memo]) and SkillsX402Promo.tempo_pull_only?())
  end

  defp tempo_hash_disallowed?(_), do: false

  defp verify_and_record_mpp_hash(conn, cred, sub) do
    case verify_mpp_hash_onchain(cred.method, cred.tx_hash, sub.treasury, sub.price_cents) do
      {:ok, verified} ->
        finalize_onchain_order(
          conn,
          verified,
          sub,
          cred.challenge_id
        )

      {:error, reason} ->
        handle_rpc_verification_error(conn, sub, cred.method, reason)
    end
  end

  defp persist_uncertain_x402_broadcast(
         prepared_order,
         rail,
         tx_hash,
         payment_ref,
         payer,
         ctx,
         settle_body
       ) do
    _ =
      Outage.read(fn ->
        Factory.record_pending_x402_tx_hash(prepared_order, tx_hash, payment_ref)
      end)

    _ =
      Outage.read(fn ->
        RailCoordinator.reserve_settlement(prepared_order, %{
          rail: Atom.to_string(rail),
          external_id: payment_ref,
          credential_digest: ctx.request_digest,
          payer_ref: payer,
          amount_cents: prepared_order.accepted_max_cents || ctx.price_cents,
          status: "pending_broadcast",
          raw_receipt: settle_body
        })
      end)

    :ok
  end

  defp verify_mpp_hash_onchain("tempo", tx_hash, treasury, cents),
    do: PaymentRails.verify_tempo_hash(tx_hash, treasury, price_cents: cents)

  defp verify_mpp_hash_onchain("arc", tx_hash, treasury, cents),
    do: PaymentRails.verify_arc_hash(tx_hash, treasury, price_cents: cents)

  defp broadcast_and_record_mpp_tx(conn, cred, sub) do
    raw_tx_digest = Base.encode16(:crypto.hash(:sha256, cred.raw_tx), case: :lower)
    cred_digest = "mpp:" <> cred.network <> ":" <> raw_tx_digest
    pending_ref = "pending:mpp:" <> raw_tx_digest
    raw_tx_key = "mpp:rawtx:#{cred.network}:#{raw_tx_digest}"

    case Outage.read(fn -> Factory.find_x402_order_by_request_digest(cred_digest) end) do
      {:ok, {:ok, %Order{paid_at: %DateTime{}} = existing}} ->
        maybe_recover_paid_mpp_order(conn, existing, cred, sub)

      {:ok, {:ok, %Order{state: :awaiting_payment} = pending}} ->
        reconcile_pending_mpp_order(conn, pending, cred, sub, raw_tx_key)

      {:ok, {:ok, %Order{}}} ->
        send_mpp_tx_already_submitted(conn)

      {:ok, {:ok, nil}} ->
        mpp_rail = if cred.method == "tempo", do: "tempo_mpp", else: "arc_mpp"

        with :ok <- check_durable_digest_replay(mpp_rail, cred_digest),
             {:ok, _promo} <- check_promo_slots(sub.lane) do
          reserve_and_broadcast_mpp_tx(conn, cred, sub, %{
            cred_digest: cred_digest,
            pending_ref: pending_ref,
            raw_tx_key: raw_tx_key
          })
        else
          :payment_replayed -> send_mpp_tx_already_submitted(conn)
          error -> send_create_error(conn, error, sub.lane)
        end

      _ ->
        unavailable(conn)
    end
  end

  defp maybe_recover_paid_mpp_order(conn, existing, cred, sub) do
    if matching_recovery_request?(existing, sub.buyer_attrs, sub.material, existing.payer_wallet) do
      send_already_paid_mpp_order(conn, existing, cred, sub.material)
    else
      send_mpp_tx_already_submitted(conn)
    end
  end

  defp send_mpp_tx_already_submitted(conn) do
    send_replay_conflict(
      conn,
      "This signed payment transaction has already been submitted.",
      "Do not resubmit the same signed transaction. Sign a new transfer for a new order."
    )
  end

  defp reserve_and_broadcast_mpp_tx(
         conn,
         cred,
         sub,
         %{cred_digest: cred_digest, pending_ref: pending_ref, raw_tx_key: raw_tx_key}
       ) do
    case claim_replay_keys([raw_tx_key], sub.material.sha256) do
      :payment_replayed ->
        send_mpp_tx_already_submitted(conn)

      :replay_cache_unavailable ->
        send_replay_cache_unavailable(conn)

      :ok ->
        prepare_attrs = build_mpp_prepare_attrs(conn, sub, pending_ref, cred_digest)
        result = Outage.read(fn -> Factory.prepare_x402_skills_order(prepare_attrs) end)
        handle_prepared_mpp_order_result(conn, result, cred, sub, raw_tx_key)
    end
  end

  defp build_mpp_prepare_attrs(conn, sub, pending_ref, cred_digest) do
    sub.buyer_attrs
    |> Map.drop([:price_cents, :cogs_cap_cents])
    |> Map.merge(%{
      lane: SelfServe.db_lane(sub.lane),
      offer: sub.offer,
      payer_wallet: @zero_address,
      treasury_wallet: sub.treasury,
      payment_reference: pending_ref,
      request_digest: cred_digest,
      material_archive: sub.material.bytes,
      material_sha256: sub.material.sha256,
      material_size: sub.material.size,
      price_cents: sub.price_cents,
      diagnostic_fee_cents: sub.diagnostic_fee_cents,
      cogs_cap_cents: sub.cogs_cap_cents
    })
    |> maybe_put_signed_in_human(conn)
  end

  defp handle_prepared_mpp_order_result(conn, {:ok, {:ok, prepared_order}}, cred, sub, raw_tx_key) do
    execute_mpp_broadcast(conn, prepared_order, cred, sub, raw_tx_key)
  end

  defp handle_prepared_mpp_order_result(conn, {:ok, {:already_paid, existing}}, cred, sub, _key) do
    maybe_recover_paid_mpp_order(conn, existing, cred, sub)
  end

  defp handle_prepared_mpp_order_result(
         conn,
         {:ok, {:error, :settlement_pending}},
         _cred,
         _sub,
         _k
       ),
       do: send_settlement_pending(conn)

  defp handle_prepared_mpp_order_result(
         conn,
         {:ok, {:error, :duplicate_request_id}},
         _cred,
         _sub,
         raw_tx_key
       ) do
    release_replay_keys([raw_tx_key])

    ExactResponse.send_error(
      conn,
      409,
      :duplicate_request_id,
      "An order with this request_id already exists for this account.",
      "No transaction was broadcast. Use a fresh UUID for request_id or omit it."
    )
  end

  defp handle_prepared_mpp_order_result(conn, {:ok, {:error, :payment_conflict}}, _cred, _sub, _k) do
    send_replay_conflict(
      conn,
      "This signed payment transaction has already been recorded.",
      "Do not resubmit the same signed transaction. Sign a new transfer for a new order."
    )
  end

  defp handle_prepared_mpp_order_result(conn, {:ok, {:error, reason}}, _cred, _sub, raw_tx_key) do
    release_replay_keys([raw_tx_key])

    ExactResponse.send_error(
      conn,
      422,
      :order_preparation_failed,
      Factory.format_error(reason, "Order could not be prepared before broadcast."),
      "No transaction was broadcast. Fix the order fields and retry."
    )
  end

  defp handle_prepared_mpp_order_result(conn, :database_down, _cred, _sub, raw_tx_key) do
    release_replay_keys([raw_tx_key])
    unavailable(conn)
  end

  defp execute_mpp_broadcast(conn, prepared_order, cred, sub, raw_tx_key) do
    {rpc_url, chain_id} = mpp_rpc_target(cred.method)
    mpp_rail = if cred.method == "tempo", do: "tempo_mpp", else: "arc_mpp"

    on_broadcast = fn tx_hash ->
      _ = Outage.read(fn -> Factory.record_pending_x402_tx_hash(prepared_order, tx_hash) end)

      _ =
        Outage.read(fn ->
          RailCoordinator.reserve_settlement(prepared_order, %{
            rail: mpp_rail,
            external_id: "#{mpp_rail}:tx:" <> String.downcase(tx_hash),
            credential_digest: prepared_order.request_digest,
            amount_cents: prepared_order.accepted_max_cents || sub.price_cents,
            status: "pending_broadcast"
          })
        end)

      :ok
    end

    case PaymentRails.broadcast_and_fetch_receipt(
           rpc_url,
           chain_id,
           cred.raw_tx,
           on_broadcast: on_broadcast
         ) do
      {:ok, tx_hash, receipt} ->
        verify_res =
          verify_mpp_receipt(cred.method, tx_hash, receipt, sub.treasury, sub.price_cents)

        finalize_prepared_mpp_verification(conn, prepared_order, cred, verify_res, sub,
          broadcasted?: true
        )

      {:error, reason} ->
        handle_mpp_broadcast_error(conn, prepared_order, cred, reason, sub, raw_tx_key)
    end
  end

  defp mpp_rpc_target("tempo"), do: {PaymentRails.tempo_rpc_url(), PaymentRails.tempo_chain_id()}
  defp mpp_rpc_target("arc"), do: {PaymentRails.arc_rpc_url(), PaymentRails.arc_chain_id()}

  defp verify_mpp_receipt("tempo", tx_hash, receipt, treasury, cents),
    do: PaymentRails.verify_tempo_receipt(tx_hash, receipt, treasury, price_cents: cents)

  defp verify_mpp_receipt("arc", tx_hash, receipt, treasury, cents),
    do: PaymentRails.verify_arc_receipt(tx_hash, receipt, treasury, price_cents: cents)

  defp handle_mpp_broadcast_error(conn, prepared_order, cred, :wrong_chain_id, sub, raw_tx_key) do
    cancel_prepared_x402_order(prepared_order)
    release_replay_keys([raw_tx_key])
    handle_rpc_verification_error(conn, sub, cred.method, :wrong_chain_id)
  end

  defp handle_mpp_broadcast_error(conn, prepared_order, cred, {:rpc_error, _}, sub, raw_tx_key) do
    cancel_prepared_x402_order(prepared_order)
    release_replay_keys([raw_tx_key])

    send_payment_rejected(
      conn,
      sub.lane,
      sub.mode,
      sub.payment_required,
      sub.mpp_challenges,
      sub.treasury,
      sub.material,
      "The #{rail_label(cred.method)} RPC node rejected the signed transaction."
    )
  end

  defp handle_mpp_broadcast_error(
         conn,
         prepared_order,
         cred,
         {:receipt_timeout, tx_hash},
         _sub,
         _raw_tx_key
       ) do
    _ = Outage.read(fn -> Factory.record_pending_x402_tx_hash(prepared_order, tx_hash) end)
    send_mpp_receipt_timeout(conn, cred.method)
  end

  defp handle_mpp_broadcast_error(
         conn,
         _prepared_order,
         cred,
         :receipt_timeout,
         _sub,
         _raw_tx_key
       ) do
    send_mpp_receipt_timeout(conn, cred.method)
  end

  defp handle_mpp_broadcast_error(conn, _prepared_order, cred, reason, sub, _raw_tx_key) do
    handle_rpc_verification_error(conn, sub, cred.method, reason)
  end

  defp send_mpp_receipt_timeout(conn, method) do
    ExactResponse.send_error(
      conn,
      502,
      :settlement_uncertain,
      "The #{rail_label(method)} transaction was broadcast but did not return a confirmed receipt in time.",
      "Do not sign a new payment. Retry the exact same request_id and original signed transaction credential to reconcile the pending broadcast."
    )
  end

  defp reconcile_pending_mpp_order(conn, pending, cred, sub, raw_tx_key) do
    if pending_request_matches?(pending, sub.material, sub.buyer_attrs) do
      reconcile_matching_pending_mpp(conn, pending, cred, sub, raw_tx_key)
    else
      send_replay_conflict(
        conn,
        "This signed payment transaction is already reserved for a different Skill request.",
        "Do not resubmit the same signed transaction for different materials."
      )
    end
  end

  defp pending_request_matches?(pending, material, buyer_attrs) do
    pending.material_sha256 == material.sha256 and
      pending.preferred_model == buyer_attrs[:preferred_model] and
      (is_nil(pending.request_id) or pending.request_id == buyer_attrs[:request_id])
  end

  defp reconcile_matching_pending_mpp(conn, pending, cred, sub, raw_tx_key) do
    case pending.payment_transaction_hash || PaymentRails.raw_tx_hash(cred.raw_tx) do
      tx_hash when is_binary(tx_hash) ->
        verify_res = verify_mpp_hash_onchain(cred.method, tx_hash, sub.treasury, sub.price_cents)
        handle_pending_mpp_verify_result(conn, pending, cred, verify_res, sub, raw_tx_key)

      _ ->
        send_settlement_pending(conn)
    end
  end

  defp handle_pending_mpp_verify_result(conn, pending, cred, {:ok, verified}, sub, _raw_tx_key) do
    finalize_prepared_mpp_verification(conn, pending, cred, {:ok, verified}, sub,
      broadcasted?: true
    )
  end

  defp handle_pending_mpp_verify_result(conn, _pending, _cred, {:error, :tx_not_found}, _sub, _k) do
    send_settlement_pending(conn)
  end

  defp handle_pending_mpp_verify_result(
         conn,
         pending,
         cred,
         {:error, :tx_reverted},
         sub,
         raw_tx_key
       ) do
    cancel_prepared_x402_order(pending)
    release_replay_keys([raw_tx_key])
    handle_rpc_verification_error(conn, sub, cred.method, :tx_reverted)
  end

  defp handle_pending_mpp_verify_result(conn, _pending, cred, {:error, reason}, sub, _raw_tx_key) do
    handle_rpc_verification_error(conn, sub, cred.method, reason)
  end

  # BUG 3B fix: Once `eth_sendRawTransaction` has already broadcast on-chain
  # (`broadcasted?: true`), NEVER cancel `prepared_order` unless the receipt
  # explicitly proved `:tx_reverted`. Holding the order in `:awaiting_payment`
  # with its persisted `payment_transaction_hash` preserves buyer proof /
  # reconciliation / refund safety without stranding broadcast funds.
  defp finalize_prepared_mpp_verification(
         conn,
         prepared_order,
         cred,
         {:ok, verified},
         sub,
         opts
       ) do
    broadcasted? = Keyword.get(opts, :broadcasted?, false)

    case verify_onchain_payer_binding(conn, verified, sub.material, sub.params) do
      :ok ->
        claim_and_complete_prepared_mpp(conn, prepared_order, cred, verified, sub)

      {:error, {:payer_proof_required, proof_challenge}} ->
        unless broadcasted?, do: cancel_prepared_x402_order(prepared_order)

        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_status(401)
        |> json(%{
          error: %{
            code: "payer_proof_required",
            message:
              "Sign the EIP-712 wallet proof with the paying wallet (#{verified.payer}) to claim this on-chain payment.",
            hint:
              "Resubmit the same request with X-Payer-Challenge and X-Payer-Signature headers (or payer_challenge / payer_signature JSON fields), or embed the archive memo in a Tempo transferWithMemo / Arc transfer."
          },
          wallet_proof: proof_challenge
        })

      {:error, {:payer_mismatch, message, hint}} ->
        unless broadcasted?, do: cancel_prepared_x402_order(prepared_order)
        ExactResponse.send_error(conn, 403, :payer_mismatch, message, hint)
    end
  end

  defp finalize_prepared_mpp_verification(
         conn,
         prepared_order,
         cred,
         {:error, :tx_reverted},
         sub,
         _opts
       ) do
    cancel_prepared_x402_order(prepared_order)
    handle_rpc_verification_error(conn, sub, cred.method, :tx_reverted)
  end

  defp finalize_prepared_mpp_verification(
         conn,
         prepared_order,
         cred,
         {:error, reason},
         sub,
         opts
       ) do
    unless Keyword.get(opts, :broadcasted?, false) do
      cancel_prepared_x402_order(prepared_order)
    end

    handle_rpc_verification_error(conn, sub, cred.method, reason)
  end

  defp claim_and_complete_prepared_mpp(conn, prepared_order, cred, verified, sub) do
    replay_keys = [
      onchain_replay_key(verified),
      tx_replay_key(verified.network, verified.tx_hash)
    ]

    case claim_replay_keys(replay_keys, sub.material.sha256) do
      :ok ->
        receipt_header_value =
          PaymentRails.encode_payment_receipt(%{
            method: verified.method,
            tx_hash: verified.tx_hash,
            network: verified.network,
            asset: verified.asset,
            payer: verified.payer,
            challenge_id: cred.challenge_id
          })

        complete_settled_x402_order(
          conn,
          prepared_order,
          %{
            payer: verified.payer,
            treasury: sub.treasury,
            tx_hash: verified.tx_hash,
            log_index: verified.log_index,
            payment_reference: verified.payment_reference,
            request_digest: prepared_order.request_digest,
            rail: Atom.to_string(verified.rail),
            network: verified.network,
            asset: verified.asset,
            receipt_header: {"payment-receipt", receipt_header_value}
          },
          sub.material
        )

      :payment_replayed ->
        cancel_prepared_x402_order(prepared_order)

        send_replay_conflict(
          conn,
          "This on-chain payment transaction has already been redeemed for an order.",
          "Do not reuse an already-redeemed transaction hash. Send a fresh $#{SelfServe.price_usdc(sub.lane)} transfer for a new order."
        )

      :replay_cache_unavailable ->
        send_replay_cache_unavailable(conn)
    end
  end

  defp send_already_paid_mpp_order(conn, existing_order, cred, material) do
    tx_hash = existing_order.payment_transaction_hash || ""

    receipt_header_value =
      PaymentRails.encode_payment_receipt(%{
        method: cred.method,
        tx_hash: tx_hash,
        network: cred.network,
        asset: cred.asset,
        payer: existing_order.payer_wallet || "",
        challenge_id: cred.challenge_id
      })

    rail = if cred.method == "tempo", do: "tempo_mpp", else: "arc_usdc"

    send_order_created(
      conn,
      existing_order,
      %{
        rail: rail,
        network: cred.network,
        asset: cred.asset,
        receipt_header: {"payment-receipt", receipt_header_value}
      },
      material
    )
  end

  # --- Direct Arc on-chain proof pipeline (X-Arc-Tx-Hash / JSON arc_tx_hash) ---

  defp handle_arc_tx_submission(conn, raw_hash, sub) do
    case PaymentRails.verify_arc_hash(raw_hash, sub.treasury, price_cents: sub.price_cents) do
      {:ok, verified} ->
        finalize_onchain_order(conn, verified, sub, nil)

      {:error, reason} ->
        handle_rpc_verification_error(conn, sub, "arc", reason)
    end
  end

  defp finalize_onchain_order(conn, verified, sub, challenge_id) do
    case verify_onchain_payer_binding(conn, verified, sub.material, sub.params) do
      :ok ->
        claim_and_create_onchain_order(conn, verified, sub, challenge_id)

      {:error, {:payer_proof_required, proof_challenge}} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_status(401)
        |> json(%{
          error: %{
            code: "payer_proof_required",
            message:
              "Sign the EIP-712 wallet proof with the paying wallet (#{verified.payer}) to claim this on-chain payment.",
            hint:
              "Resubmit the same request with X-Payer-Challenge and X-Payer-Signature headers (or payer_challenge / payer_signature JSON fields), or embed the archive memo in a Tempo transferWithMemo / Arc transfer."
          },
          wallet_proof: proof_challenge
        })

      {:error, {:payer_mismatch, message, hint}} ->
        ExactResponse.send_error(conn, 403, :payer_mismatch, message, hint)
    end
  end

  defp claim_and_create_onchain_order(conn, verified, sub, challenge_id) do
    replay_keys = [
      onchain_replay_key(verified),
      tx_replay_key(verified.network, verified.tx_hash)
    ]

    case claim_replay_keys(replay_keys, sub.material.sha256) do
      :ok ->
        receipt_header_value =
          PaymentRails.encode_payment_receipt(%{
            method: verified.method,
            tx_hash: verified.tx_hash,
            network: verified.network,
            asset: verified.asset,
            payer: verified.payer,
            challenge_id: challenge_id
          })

        create_settled_order(
          conn,
          %{
            payer: verified.payer,
            treasury: sub.treasury,
            tx_hash: verified.tx_hash,
            log_index: verified.log_index,
            payment_reference: verified.payment_reference,
            rail: Atom.to_string(verified.rail),
            network: verified.network,
            asset: verified.asset,
            lane: sub.lane,
            offer: sub.offer,
            price_cents: sub.price_cents,
            diagnostic_fee_cents: sub.diagnostic_fee_cents,
            cogs_cap_cents: sub.cogs_cap_cents,
            receipt_header: {"payment-receipt", receipt_header_value}
          },
          sub.material,
          sub.buyer_attrs
        )

      :payment_replayed ->
        send_replay_conflict(
          conn,
          "This on-chain payment transaction has already been redeemed for an order.",
          "Do not reuse an already-redeemed transaction hash. Send a fresh $#{SelfServe.price_usdc(sub.lane, sub.price_cents)} transfer for a new order."
        )

      :replay_cache_unavailable ->
        send_replay_cache_unavailable(conn)
    end
  end

  # Prevents mempool/treasury watchers from front-running another buyer's Arc or
  # Tempo tx hash. Accepts an on-chain claim only when at least one cryptographic
  # binding holds:
  # 1. On-chain memo (Tempo TIP-20 TransferWithMemo or Arc tx input) matches
  #    this exact Skill archive's SHA-256 digest.
  # 2. The authenticated caller (Privy human or SIWA agent) owns `verified.payer`.
  # 3. The caller presents a valid EIP-712 `RegentPayments.WalletProof` signed by
  #    `verified.payer` over `{txHash, materialSha256}`.
  defp verify_onchain_payer_binding(conn, verified, material, params) do
    expected_memo = PaymentRails.material_memo(material.sha256)
    onchain_memo = verified[:memo]

    cond do
      is_binary(onchain_memo) and onchain_memo == expected_memo ->
        :ok

      is_binary(onchain_memo) and onchain_memo != expected_memo ->
        {:error,
         {:payer_mismatch, "This on-chain payment is bound to a different Skill archive memo.",
          "Submit the exact Skill archive whose SHA-256 digest matches the on-chain transfer memo."}}

      caller_owns_wallet?(conn.assigns, verified.payer) ->
        :ok

      true ->
        verify_wallet_proof_or_refuse(conn, verified, material, params)
    end
  end

  defp verify_wallet_proof_or_refuse(conn, verified, material, params) do
    action = %{
      action: "techtree.skills.claim_payment",
      subjects: [
        {"txHash", verified.tx_hash},
        {"materialSha256", material.sha256}
      ],
      wallet: verified.payer
    }

    proof_params = extract_payer_proof_params(conn, params)

    case WalletProof.prove(action, proof_params) do
      :ok ->
        :ok

      {:sign, challenge_payload} ->
        if caller_authenticated?(conn.assigns) do
          {:error,
           {:payer_mismatch,
            "The signed-in account does not own the wallet (#{verified.payer}) that sent this payment.",
            "Submit from the account holding #{verified.payer}, or include an EIP-712 X-Payer-Signature signed by #{verified.payer}."}}
        else
          {:error, {:payer_proof_required, challenge_payload}}
        end

      {:error, reason} ->
        {:error,
         {:payer_mismatch,
          "Payer ownership proof failed (#{reason}) for wallet #{verified.payer}.",
          "Request a fresh challenge and sign the EIP-712 typed data with #{verified.payer}."}}
    end
  end

  defp extract_payer_proof_params(conn, params) do
    challenge =
      first_non_empty_header(conn, ["x-payer-challenge"]) ||
        non_empty_param(params, "payer_challenge")

    signature =
      first_non_empty_header(conn, ["x-payer-signature"]) ||
        non_empty_param(params, "payer_signature")

    %{}
    |> then(fn map -> if challenge, do: Map.put(map, "challenge", challenge), else: map end)
    |> then(fn map -> if signature, do: Map.put(map, "signature", signature), else: map end)
  end

  defp non_empty_param(params, key) when is_map(params) do
    case params[key] do
      v when is_binary(v) ->
        trimmed = String.trim(v)
        if trimmed != "", do: trimmed

      _ ->
        nil
    end
  end

  defp non_empty_param(_, _), do: nil

  defp caller_authenticated?(assigns) when is_map(assigns) do
    match?(%{actor: %Human{}}, assigns) or
      match?(%{actor: %Agent{}}, assigns) or
      is_map(assigns[:current_human_account]) or
      is_map(assigns[:current_human])
  end

  defp caller_owns_wallet?(assigns, payer) when is_map(assigns) and is_binary(payer) do
    normalized_payer = String.downcase(payer)
    normalized_payer in authenticated_caller_wallets(assigns)
  end

  defp caller_owns_wallet?(_, _), do: false

  defp authenticated_caller_wallets(assigns) do
    actor_wallets =
      case assigns[:actor] do
        %Human{wallet_addresses: ws} ->
          List.wrap(ws)

        %Agent{wallet_address: aw, wallet_addresses: ws, pairing: pairing} ->
          pairing_wallets =
            case pairing do
              %Human{wallet_addresses: pws} -> List.wrap(pws)
              _ -> []
            end

          [aw | List.wrap(ws) ++ pairing_wallets]

        _ ->
          []
      end

    account_wallets =
      [assigns[:current_human_account], assigns[:current_human]]
      |> Enum.flat_map(fn
        %{} = acct ->
          [Map.get(acct, :wallet_address) | List.wrap(Map.get(acct, :wallet_addresses))]

        _ ->
          []
      end)

    (actor_wallets ++ account_wallets)
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.downcase/1)
    |> Enum.uniq()
  end

  defp onchain_replay_key(%{
         rail: :tempo_mpp,
         network: network,
         tx_hash: tx_hash,
         log_index: idx
       }),
       do: "mpp:#{network}:#{tx_hash}:#{idx}"

  defp onchain_replay_key(%{rail: :arc_usdc, tx_hash: tx_hash, log_index: idx}),
    do: "arc:#{tx_hash}:#{idx}"

  defp tx_replay_key(network, tx_hash),
    do: "skills:tx:#{network}:#{String.downcase(tx_hash)}"

  defp handle_rpc_verification_error(conn, sub, method, reason) do
    label = rail_label(method)

    case rpc_verification_error_reply(reason, label, sub.lane) do
      {:rpc_502, message} ->
        ExactResponse.send_error(
          conn,
          502,
          :rpc_unavailable,
          message,
          "Retry in a moment with the same transaction hash."
        )

      {:payment_rejected, message} ->
        send_payment_rejected(
          conn,
          sub.lane,
          sub.mode,
          sub.payment_required,
          sub.mpp_challenges,
          sub.treasury,
          sub.material,
          message
        )
    end
  end

  defp rpc_verification_error_reply(r, label, _lane)
       when r in [:rpc_unavailable, :invalid_rpc_response],
       do: {:rpc_502, "The #{label} RPC node could not verify this transaction right now."}

  defp rpc_verification_error_reply({:rpc_http_status, _}, label, _lane),
    do: {:rpc_502, "The #{label} RPC node returned an unexpected HTTP error."}

  defp rpc_verification_error_reply({:rpc_error, _}, label, _lane),
    do:
      {:rpc_502,
       "The #{label} RPC node returned a JSON-RPC error while verifying the transaction."}

  defp rpc_verification_error_reply(:wrong_chain_id, label, _lane),
    do: {:payment_rejected, "RPC chain ID mismatch: expected #{label} mainnet."}

  defp rpc_verification_error_reply(:invalid_tx_hash, _label, _lane),
    do: {:payment_rejected, "Transaction hash must be a 0x-prefixed 32-byte hex string."}

  defp rpc_verification_error_reply(:tx_not_found, label, _lane),
    do: {:payment_rejected, "Transaction receipt was not found on #{label}."}

  defp rpc_verification_error_reply(:tx_reverted, label, _lane),
    do: {:payment_rejected, "Payment transaction reverted on #{label}."}

  defp rpc_verification_error_reply(:block_too_old, _label, _lane),
    do: {:payment_rejected, "Payment transaction block is older than 24 hours."}

  defp rpc_verification_error_reply(:invalid_block_timestamp, label, _lane),
    do: {:payment_rejected, "Could not verify block timestamp for this transaction on #{label}."}

  defp rpc_verification_error_reply(:transfer_not_found, label, lane),
    do:
      {:payment_rejected,
       "No qualifying >= $#{SelfServe.price_usdc(lane)} transfer to the Techtree treasury was found in that #{label} transaction."}

  defp rpc_verification_error_reply(_other, label, _lane),
    do: {:payment_rejected, "Payment transaction could not be verified on #{label}."}

  defp rail_label("tempo"), do: "Tempo Mainnet (eip155:4217)"
  defp rail_label("arc"), do: "Arc Mainnet (eip155:5042)"
  defp rail_label(_), do: "EVM"

  # --- Shared settled order creation ---

  defp create_settled_order(conn, settlement, material, buyer_attrs) do
    lane = settlement[:lane] || :skills
    price_cents = settlement[:price_cents] || SelfServe.price_cents(lane)

    order_attrs =
      buyer_attrs
      |> Map.drop([:price_cents, :cogs_cap_cents])
      |> Map.merge(%{
        lane: SelfServe.db_lane(lane),
        offer: settlement[:offer] || SelfServe.offer_for_lane(lane),
        payment_rail: canonical_settlement_rail(settlement.rail),
        payer_wallet: settlement.payer,
        treasury_wallet: settlement.treasury,
        payment_transaction_hash: String.downcase(settlement.tx_hash),
        payment_log_index: settlement.log_index,
        payment_reference: settlement.payment_reference,
        material_archive: material.bytes,
        material_sha256: material.sha256,
        material_size: material.size,
        price_cents: price_cents,
        diagnostic_fee_cents:
          settlement[:diagnostic_fee_cents] || SelfServe.diagnostic_fee_cents(lane),
        cogs_cap_cents: settlement[:cogs_cap_cents] || SelfServe.cogs_cap_cents(lane)
      })
      |> maybe_put_signed_in_human(conn)
      |> maybe_put_wallet_matched_human(settlement.payer)

    case Outage.read(fn -> Factory.open_x402_skills_order(order_attrs) end) do
      {:ok, {:ok, order}} ->
        _ = record_durable_settled_payment(order, settlement)
        send_order_created(conn, order, settlement, material)

      {:ok, {:error, reason}} ->
        ExactResponse.send_error(
          conn,
          409,
          :order_creation_failed,
          Factory.format_error(reason, "Settled payment could not create an order."),
          "Contact build@regents.sh with payment_transaction_hash #{settlement.tx_hash}."
        )

      :database_down ->
        unavailable(conn)
    end
  end

  defp canonical_settlement_rail("arc_usdc"), do: "arc_direct"
  defp canonical_settlement_rail(rail) when is_binary(rail), do: rail
  defp canonical_settlement_rail(_), do: "base_x402"

  defp record_durable_settled_payment(order, settlement) do
    Outage.read(fn ->
      RailCoordinator.settle_settlement(order, %{
        rail: canonical_settlement_rail(settlement[:rail]),
        external_id: order.payment_reference || settlement[:payment_reference] || order.id,
        credential_digest: settlement[:request_digest] || order.request_digest,
        payer_ref: order.payer_wallet,
        amount_cents: order.accepted_max_cents || 100,
        settled_at: order.paid_at || DateTime.utc_now()
      })
    end)
  end

  defp send_order_created(conn, order, settlement, material) do
    lane = order.lane || :skills
    catalog_lane = SelfServe.lane_for_offer(order.offer) || lane
    emit_x402_mpp_settled_telemetry(order, catalog_lane)
    order = maybe_publish_initial_fileverse(order, material)
    status_token = sign_status_token(order)
    preflight = skill_preflight_for_lane(lane, order, material)
    {receipt_header_name, receipt_header_value} = settlement.receipt_header
    runbook_meta = runbook_metadata(order.runbook)

    conn
    |> put_resp_header(receipt_header_name, receipt_header_value)
    |> maybe_put_legacy_x402_response(receipt_header_name, receipt_header_value)
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("vary", "Authorization")
    |> put_status(201)
    |> json(%{
      order_id: order.id,
      offer: order.offer,
      lane: Atom.to_string(lane),
      state: order.state,
      active: Order.active?(order),
      preferred_model: order.preferred_model,
      target_model: order.preferred_model,
      target_harness: material[:target_harness],
      skill_mode: skill_mode_for_env_mode(runbook_meta.env_mode),
      target_effort: runbook_meta.target_effort,
      env_mode: runbook_meta.env_mode,
      repo_url: runbook_meta.repo_url,
      evaluation_mode: SkillsX402Promo.evaluation_mode_for(order.preferred_model),
      collateral_urls: order.collateral_urls || [],
      payment_rail: settlement.rail,
      payment_network: settlement.network,
      payment_asset: settlement.asset,
      payment_reference: order.payment_reference,
      payment: RailCoordinator.serialize_payment(order),
      entitlement: RailCoordinator.serialize_entitlement(order),
      payer_wallet: order.payer_wallet,
      agent_wallet: order.agent_wallet,
      owner_linked: is_integer(order.human_account_id),
      owner_order_url: owner_order_url_for(order),
      treasury_wallet: order.treasury_wallet,
      payment_transaction_hash: order.payment_transaction_hash,
      material_sha256: order.material_sha256,
      material_size: order.material_size,
      initial_output_url: order.input_fileverse_url,
      input_fileverse_ddoc_id: order.input_fileverse_ddoc_id,
      input_fileverse_url: order.input_fileverse_url,
      input_fileverse_sync_status: order.input_fileverse_sync_status,
      paid_at: order.paid_at,
      tracking_url: "#{url(~p"/techtree/track/#{order.id}")}#token=#{status_token}",
      status_url: status_url(conn, order.id),
      events_url: events_url(conn, order.id),
      status_token: status_token,
      package_download_url: package_url(conn, order.id),
      preflight: preflight,
      progress_summary: LiveTelemetry.summary(order.state, order.live_progress),
      promo: current_slot_summary(catalog_lane),
      refund_policy: refund_policy(catalog_lane, order.accepted_max_cents)
    })
  end

  # --- Payment extraction & validation helpers ---

  defp extract_payment(conn, params) do
    cond do
      x402_hdr = first_non_empty_header(conn, ["payment-signature", "x-payment"]) ->
        {:x402, x402_hdr}

      mpp_token = extract_mpp_authorization(conn) ->
        {:mpp, mpp_token}

      arc_hash = extract_arc_tx_hash(conn, params) ->
        {:arc_tx_hash, arc_hash}

      body_payment = extract_body_x402_payment(params) ->
        {:x402, body_payment}

      true ->
        :none
    end
  end

  defp extract_mpp_authorization(conn) do
    case get_req_header(conn, "authorization") do
      [value | _] when is_binary(value) -> parse_payment_auth_header(String.trim(value))
      _ -> nil
    end
  end

  defp parse_payment_auth_header(trimmed) do
    case String.split(trimmed, ~r/\s+/, parts: 2) do
      [scheme, token] ->
        if String.downcase(scheme) == "payment", do: String.trim(token), else: nil

      [scheme] ->
        if String.downcase(scheme) == "payment", do: "", else: nil

      _ ->
        nil
    end
  end

  defp extract_arc_tx_hash(conn, params) do
    first_non_empty_header(conn, ["x-arc-tx-hash"]) || non_empty_trimmed(params["arc_tx_hash"])
  end

  defp non_empty_trimmed(value) when is_binary(value) do
    trimmed = String.trim(value)
    if trimmed == "", do: nil, else: trimmed
  end

  defp non_empty_trimmed(_value), do: nil

  defp extract_body_x402_payment(params) do
    case params["payment"] do
      value when is_binary(value) -> non_empty_trimmed(value)
      %{} = map when map_size(map) > 0 -> map
      _ -> nil
    end
  end

  defp first_non_empty_header(conn, names) do
    Enum.find_value(names, &read_trimmed_header(conn, &1))
  end

  defp read_trimmed_header(conn, name) do
    case get_req_header(conn, name) do
      [value | _] -> non_empty_trimmed(value)
      _ -> nil
    end
  end

  defp validate_x402_payment(raw_payment, requirements, treasury, price_cents) do
    with {:ok, decoded} <- decode_x402_payload(raw_payment),
         {:ok, payment, requirement, rail} <- match_x402_requirement(decoded, requirements),
         {:ok, payer, nonce} <- validate_evm_authorization(payment, treasury, price_cents),
         :ok <- run_exact_evm_precheck(payment, requirement, price_cents) do
      {:ok, payment, requirement, rail, payer, nonce}
    end
  end

  defp decode_x402_payload(raw) when is_binary(raw) do
    case PaymentSignature.decode(raw) do
      {:ok, decoded} -> {:ok, decoded}
      {:error, _} -> {:payment_invalid, "Invalid x402 v2 payment signature payload."}
    end
  end

  defp decode_x402_payload(raw) when is_map(raw), do: {:ok, raw}

  defp decode_x402_payload(_),
    do: {:payment_invalid, "Invalid x402 v2 payment signature payload."}

  defp match_x402_requirement(decoded, requirements) do
    case Enum.find_value(requirements, &match_single_x402_req(decoded, &1)) do
      {:ok, payment, req, rail} ->
        {:ok, payment, req, rail}

      nil ->
        case PaymentSignature.validate(decoded) do
          {:ok, _} -> {:payment_invalid, "Payment terms do not match."}
          {:error, _} -> {:payment_invalid, "Invalid x402 v2 payment signature payload."}
        end
    end
  end

  defp match_single_x402_req(decoded, req) do
    case PaymentSignature.validate(decoded, req) do
      {:ok, payment} ->
        rail = if req["network"] == PaymentRails.arc_network(), do: :arc_x402, else: :base_x402
        {:ok, payment, req, rail}

      {:error, _} ->
        nil
    end
  end

  defp validate_evm_authorization(payment, treasury, price_cents) do
    expected_atomic = PaymentRails.price_atomic(price_cents)

    with %{
           "signature" => signature,
           "authorization" => %{
             "from" => raw_from,
             "to" => raw_to,
             "value" => value,
             "nonce" => nonce
           }
         } <- Map.get(payment, "payload"),
         true <- is_binary(signature) and Regex.match?(@hex_sig_pattern, signature),
         {:ok, payer} <- Address.normalize(raw_from),
         true <- payer != @zero_address,
         true <- payer != treasury,
         {:ok, recipient} <- Address.normalize(raw_to),
         true <- recipient == treasury,
         true <- value == expected_atomic,
         true <- is_binary(nonce) and Regex.match?(@nonce_pattern, nonce) do
      {:ok, payer, String.downcase(nonce)}
    else
      _ ->
        {:payment_invalid,
         "Payment authorization must be an exact USDC EIP-3009 transfer of #{expected_atomic} atomic units to the Techtree treasury from a distinct payer wallet."}
    end
  end

  defp run_exact_evm_precheck(payment, requirement, price_cents) do
    expected_atomic = PaymentRails.price_atomic(price_cents)

    case ExactEVM.precheck(payment, requirement, []) do
      :ok ->
        :ok

      {:error, {:precheck_failed, :pay_to_mismatch}} ->
        {:payment_invalid, "Payment authorization pays a different wallet than the treasury."}

      {:error, {:precheck_failed, :amount_mismatch}} ->
        {:payment_invalid, "Payment authorization amount does not equal #{expected_atomic}."}

      {:error, {:precheck_failed, :authorization_expired}} ->
        {:payment_invalid, "Payment authorization has expired."}

      {:error, {:precheck_failed, :authorization_not_yet_valid}} ->
        {:payment_invalid, "Payment authorization is not valid yet."}

      {:error, _} ->
        {:payment_invalid, "Payment authorization failed precheck."}
    end
  end

  defp build_x402_replay_keys(network, payer, nonce, payment) do
    base = ["x402:#{network}:#{payer}:#{nonce}"]

    case get_in(payment, ["extensions", "payment-identifier", "info", "id"]) do
      pid when is_binary(pid) and byte_size(pid) in 1..256 ->
        base ++ ["x402:pid:#{pid}"]

      _ ->
        base
    end
  end

  defp claim_replay_keys(keys, sha256) do
    claim_replay_keys(keys, sha256, [])
  end

  defp claim_replay_keys([], _sha256, _claimed), do: :ok

  defp claim_replay_keys([key | rest], sha256, claimed) do
    case safe_cache_put_new(key, {:bound, sha256}) do
      :ok ->
        claim_replay_keys(rest, sha256, [key | claimed])

      {:error, :already_exists} ->
        release_replay_keys(claimed)
        :payment_replayed

      _error ->
        release_replay_keys(claimed)
        :replay_cache_unavailable
    end
  end

  defp safe_cache_put_new(key, value) do
    ETSCache.put_new(@replay_cache, key, value)
  catch
    :exit, _ -> {:error, :unavailable}
  end

  defp release_replay_keys(keys) do
    Enum.each(keys, fn key ->
      try do
        ETSCache.delete(@replay_cache, key)
      catch
        :exit, _ -> :ok
      end
    end)
  end

  defp facilitator_verify(rail, payment, requirement) do
    facilitator = configured_facilitator(rail)

    if is_atom(facilitator) and Code.ensure_loaded?(facilitator) and
         function_exported?(facilitator, :verify, 2) do
      facilitator.verify(payment, requirement)
    else
      X402.Facilitator.verify(facilitator, payment, requirement)
    end
  catch
    :exit, reason -> {:error, {:facilitator_exit, reason}}
  end

  defp facilitator_settle(rail, payment, requirement) do
    facilitator = configured_facilitator(rail)

    if is_atom(facilitator) and Code.ensure_loaded?(facilitator) and
         function_exported?(facilitator, :settle, 2) do
      facilitator.settle(payment, requirement)
    else
      X402.Facilitator.settle(facilitator, payment, requirement)
    end
  catch
    :exit, reason -> {:error, {:facilitator_exit, reason}}
  end

  defp configured_facilitator(:arc_x402) do
    Application.get_env(:regents, :techtree_arc_x402_facilitator) ||
      Application.get_env(:regents, :techtree_x402_facilitator) ||
      Regents.Techtree.ArcX402Facilitator
  end

  defp configured_facilitator(_rail) do
    Application.get_env(:regents, :techtree_x402_facilitator, RegentPayments.Facilitator)
  end

  # --- Archive & buyer input validation (runs BEFORE facilitator or RPC) ---

  defp has_submission_input?(params) when is_map(params) do
    Enum.any?(
      [
        "material_archive_base64",
        "skill_md",
        "current_skill_md",
        "proposed_skill_md",
        "cases",
        "mode",
        "gate_tier",
        "description_md",
        "harbor_tasks",
        "tasks",
        "target_harness",
        "target_model",
        "synthesize_env",
        "env_mode",
        "repo_url",
        "traces",
        "preferred_model",
        "target_effort",
        "collateral_urls",
        "instructions_md",
        "soul_md",
        "agents_md",
        "rules_md",
        "claude_md",
        "skills",
        "tool_policy",
        "mcp_servers",
        "harness",
        "pack",
        "traces_jsonl",
        "rollouts",
        "benchmark",
        "model_under_test",
        "scrub_secrets"
      ],
      &Map.has_key?(params, &1)
    )
  end

  defp has_submission_input?(_), do: false

  defp validate_archive(:environments, params) do
    case Intake.extract_environment_material(params) do
      {:ok, material} -> {:ok, material}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp validate_archive(:evals, params) do
    case Intake.extract_agent_bench_material(params) do
      {:ok, material} -> {:ok, material}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp validate_archive(:trace_autofa, params) do
    case Intake.extract_trace_autofa_material(params) do
      {:ok, material} -> {:ok, material}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp validate_archive(:codebase_rl, params) do
    case Intake.extract_codebase_rl_material(params) do
      {:ok, material} -> {:ok, material}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp validate_archive(:skills, params) do
    encoded = params["material_archive_base64"]
    synth? = synthesize_env_requested?(params)
    gate? = adoption_gate_requested?(params)

    cond do
      is_binary(encoded) and encoded != "" ->
        validate_base64_archive(encoded, params["material_sha256"], synth?, gate?)

      gate? ->
        build_inline_adoption_gate_archive(params)

      Map.has_key?(params, "skill_md") or Map.has_key?(params, "cases") ->
        build_inline_json_archive(params, synth?)

      true ->
        {:unprocessable, :missing_materials,
         "Provide either inline JSON (skill_md + cases, skill_md + synthesize_env: true, or adoption_gate current_skill_md + proposed_skill_md) or material_archive_base64.",
         "Send JSON with skill_md and >= 3 cases, OR skill_md with synthesize_env: true, OR mode: \"adoption_gate\" with current_skill_md and proposed_skill_md, OR base64-encode a <= 5 MiB .tar.gz."}
    end
  end

  defp adoption_gate_requested?(params) when is_map(params) do
    mode =
      case params["mode"] do
        v when is_binary(v) -> v |> String.trim() |> String.downcase()
        _ -> nil
      end

    mode in ["adoption_gate", "adoption-gate", "gate"] or
      AdoptionGate.adoption_gate_env_mode?(params["env_mode"]) or
      Map.has_key?(params, "current_skill_md") or
      Map.has_key?(params, "proposed_skill_md")
  end

  defp adoption_gate_requested?(_), do: false

  defp synthesize_env_requested?(params) when is_map(params) do
    params["synthesize_env"] in [true, "true", "1"] or
      params["env_mode"] == "synthesized_skill2env"
  end

  defp synthesize_env_requested?(_), do: false

  defp validate_base64_archive(encoded, declared_sha256, synth?, gate?) do
    if byte_size(encoded) > @max_intake_base64 do
      {:unprocessable, :materials_too_large, "The material archive is over 5 MB.",
       "Reduce the .tar.gz archive to 5 MiB or less before base64-encoding."}
    else
      with {:ok, bytes} <- decode_base64_archive(encoded),
           {:ok, inspection} <-
             check_skills_archive(bytes,
               allow_synthesized_env: synth?,
               allow_adoption_gate: gate?
             ),
           :ok <- maybe_scan_gate_archive_secrets(gate?, inspection),
           :ok <- check_optional_sha256(declared_sha256, inspection.sha256) do
        {:ok, Map.put(inspection, :bytes, bytes)}
      end
    end
  end

  defp maybe_scan_gate_archive_secrets(gate?, inspection) do
    if gate? or inspection[:skill_mode] == "adoption_gate" do
      with :ok <- scan_skill_text_for_secrets(inspection[:skill_md], "SKILL.md") do
        scan_skill_text_for_secrets(inspection[:proposed_skill_md], "PROPOSED_SKILL.md")
      end
    else
      :ok
    end
  end

  defp build_inline_adoption_gate_archive(params) do
    current_raw = params["current_skill_md"] || params["skill_md"]
    proposed_raw = params["proposed_skill_md"]

    with {:ok, current_md} <- validate_named_skill_md(current_raw, "current_skill_md"),
         {:ok, proposed_md} <- validate_named_skill_md(proposed_raw, "proposed_skill_md"),
         :ok <- check_distinct_gate_skills(current_md, proposed_md),
         :ok <- scan_skill_text_for_secrets(current_md, "current_skill_md"),
         :ok <- scan_skill_text_for_secrets(proposed_md, "proposed_skill_md"),
         {:ok, gate_tier} <-
           validate_gate_tier(params["gate_tier"] || params["tier"] || params["env_mode"]),
         {:ok, target_harness} <-
           validate_target_harness(params["target_harness"] || params["harness"]),
         {:ok, raw_model} <- resolve_requested_model_param(params),
         {:ok, target_model} <- validate_preferred_model(:skills, raw_model, %{}),
         {:ok, case_entries} <- validate_inline_cases(params["cases"], true),
         :ok <- scan_inline_case_entries_for_secrets(case_entries),
         {:ok, ref_entries} <-
           validate_inline_references(params["references"] || params["collateral"]),
         {:ok, trace_entries} <- validate_inline_traces(params["traces"]),
         env_mode = AdoptionGate.env_mode_for_tier(gate_tier),
         gate_req_json =
           Jason.encode!(%{
             "schema" => "techtree.adoption-gate-request.v1",
             "output_schema" => AdoptionGate.schema_version(),
             "mode" => "adoption_gate",
             "gate_tier" => gate_tier,
             "env_mode" => env_mode,
             "target_model" => target_model,
             "target_harness" => target_harness,
             "repo_url" => non_empty_trimmed(params["repo_url"])
           }),
         bytes =
           pack_ustar_gzip([
             {"SKILL.md", current_md},
             {"PROPOSED_SKILL.md", proposed_md},
             {"adoption_gate_request.json", gate_req_json}
             | case_entries ++ ref_entries ++ trace_entries
           ]),
         true <- byte_size(bytes) <= @max_intake_bytes,
         {:ok, inspection} <- check_skills_archive(bytes, allow_adoption_gate: true),
         :ok <- check_optional_sha256(params["material_sha256"], inspection.sha256) do
      {:ok,
       inspection
       |> Map.put(:bytes, bytes)
       |> Map.put(:skill_mode, "adoption_gate")
       |> Map.put(:gate_tier, gate_tier)
       |> Map.put(:target_harness, target_harness)
       |> Map.put(:env_mode, env_mode)
       |> Map.put(:case_format, "paired_contrast")}
    else
      false ->
        {:unprocessable, :materials_too_large,
         "The generated Adoption Gate archive is over 5 MB.",
         "Trim current_skill_md, proposed_skill_md, cases, or references so the archive stays under 5 MiB."}

      {:unprocessable, _code, _msg, _hint} = err ->
        err
    end
  end

  defp validate_named_skill_md(value, field_name) when is_binary(value) do
    trimmed = String.trim(value)

    cond do
      trimmed == "" ->
        {:unprocessable, :missing_materials, "#{field_name} cannot be empty.",
         "Pass non-empty UTF-8 markdown rules in #{field_name}."}

      not String.valid?(value) ->
        {:unprocessable, :invalid_materials, "#{field_name} must be valid UTF-8 text.",
         "Send UTF-8 markdown text in #{field_name}."}

      byte_size(value) > @max_inline_skill_md_bytes ->
        {:unprocessable, :materials_too_large, "#{field_name} exceeds the 512 KiB inline limit.",
         "Shorten #{field_name} or upload a compressed .tar.gz via material_archive_base64."}

      true ->
        {:ok, value}
    end
  end

  defp validate_named_skill_md(_, field_name) do
    {:unprocessable, :missing_materials,
     "#{field_name} is required for Skill Adoption Gate submissions.",
     "Send both current_skill_md and proposed_skill_md as UTF-8 strings."}
  end

  defp check_distinct_gate_skills(current_md, proposed_md) do
    if String.trim(current_md) == String.trim(proposed_md) do
      {:unprocessable, :identical_skills, "proposed_skill_md is identical to current_skill_md.",
       "Edit proposed_skill_md so the Adoption Gate has a real candidate diff to test against your baseline."}
    else
      :ok
    end
  end

  defp scan_skill_text_for_secrets(nil, _label), do: :ok
  defp scan_skill_text_for_secrets("", _label), do: :ok

  defp scan_skill_text_for_secrets(text, label) when is_binary(text) do
    case Intake.scan_for_secrets(text) do
      :ok ->
        :ok

      {:secret, kind} ->
        {:unprocessable, :secret_detected,
         "Possible #{kind} detected in #{label} at $0 preflight.",
         "Remove live API keys, tokens, or private keys from #{label} before submitting payment."}
    end
  end

  defp scan_inline_case_entries_for_secrets(entries) do
    Enum.reduce_while(entries, :ok, fn {path, raw}, :ok ->
      case scan_skill_text_for_secrets(raw, path) do
        :ok -> {:cont, :ok}
        err -> {:halt, err}
      end
    end)
  end

  defp validate_gate_tier(raw) do
    case AdoptionGate.normalize_tier(raw) do
      {:ok, tier} -> {:ok, tier}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp validate_target_harness(raw) do
    case AdoptionGate.validate_target_harness(raw) do
      {:ok, harness} -> {:ok, harness}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp build_inline_json_archive(params, synth?) do
    with {:ok, skill_md} <- validate_inline_skill_md(params["skill_md"]),
         {:ok, case_entries} <- validate_inline_cases(params["cases"], synth?),
         {:ok, ref_entries} <-
           validate_inline_references(params["references"] || params["collateral"]),
         {:ok, trace_entries} <- validate_inline_traces(params["traces"]),
         env_req_entries = inline_env_request_entries(params, synth?),
         bytes =
           pack_ustar_gzip([
             {"SKILL.md", skill_md}
             | env_req_entries ++ case_entries ++ ref_entries ++ trace_entries
           ]),
         true <- byte_size(bytes) <= @max_intake_bytes,
         {:ok, inspection} <- check_skills_archive(bytes, allow_synthesized_env: synth?),
         :ok <- check_optional_sha256(params["material_sha256"], inspection.sha256) do
      {:ok, Map.put(inspection, :bytes, bytes)}
    else
      false ->
        {:unprocessable, :materials_too_large, "The generated Skill archive is over 5 MB.",
         "Trim skill_md, cases, traces, or references so the compressed archive stays under 5 MiB."}

      {:unprocessable, _code, _msg, _hint} = err ->
        err
    end
  end

  defp inline_env_request_entries(_params, false), do: []

  defp inline_env_request_entries(params, true) do
    payload =
      %{
        "schema" => "techtree.skill-env-request.v1",
        "env_mode" => "synthesized_skill2env",
        "repo_url" => if(is_binary(params["repo_url"]), do: String.trim(params["repo_url"]))
      }
      |> Enum.reject(fn {_k, v} -> is_nil(v) or v == "" end)
      |> Map.new()

    [{"env_request.json", Jason.encode!(payload)}]
  end

  defp validate_inline_skill_md(value) when is_binary(value) do
    trimmed = String.trim(value)

    cond do
      trimmed == "" ->
        {:unprocessable, :missing_materials, "skill_md cannot be empty.",
         "Pass your SKILL.md markdown instructions as a non-empty UTF-8 string."}

      not String.valid?(value) ->
        {:unprocessable, :invalid_materials, "skill_md must be valid UTF-8 text.",
         "Send UTF-8 markdown text in skill_md."}

      byte_size(value) > @max_inline_skill_md_bytes ->
        {:unprocessable, :materials_too_large, "skill_md exceeds the 512 KiB inline limit.",
         "Shorten skill_md or upload a compressed .tar.gz via material_archive_base64."}

      true ->
        {:ok, value}
    end
  end

  defp validate_inline_skill_md(_) do
    {:unprocessable, :missing_materials, "skill_md is required when submitting inline JSON.",
     "Send skill_md (string) alongside cases or synthesize_env: true, or use material_archive_base64."}
  end

  defp validate_inline_cases(nil, true), do: {:ok, []}
  defp validate_inline_cases([], true), do: {:ok, []}

  defp validate_inline_cases(cases, synth?) when is_list(cases) do
    cond do
      not synth? and fewer_than_three?(cases) ->
        {:unprocessable, :invalid_materials,
         "At least 3 distinct evaluation cases are required in cases (or set synthesize_env: true for Skill2Env auto-synthesis).",
         "Send cases as an array of >= 3 objects: [{\"prompt\":\"...\",\"answer\":\"...\",\"wrong\":\"...\"}] or Skill2Env rubric {\"prompt\":\"...\",\"checks\":[...]}, or pass synthesize_env: true."}

      Enum.count_until(cases, @max_inline_cases + 1) > @max_inline_cases ->
        {:unprocessable, :invalid_materials,
         "At most #{@max_inline_cases} inline cases may be submitted in JSON.",
         "Trim cases to #{@max_inline_cases} or fewer entries."}

      true ->
        normalize_inline_cases(cases)
    end
  end

  defp validate_inline_cases(_, _synth?) do
    {:unprocessable, :invalid_materials,
     "cases must be a JSON array of at least 3 {prompt, answer, wrong} or Skill2Env {prompt, checks} objects (or omit cases with synthesize_env: true).",
     "Send cases as [{\"prompt\":\"...\",\"answer\":\"...\",\"wrong\":\"...\"}, ...] or pass synthesize_env: true."}
  end

  defp fewer_than_three?([_, _, _ | _]), do: false
  defp fewer_than_three?(_cases), do: true

  defp normalize_inline_cases(cases) do
    cases
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {item, idx}, {:ok, acc} ->
      case normalize_inline_case(item, idx) do
        {:ok, entry} ->
          {:cont, {:ok, [entry | acc]}}

        {:error, msg} ->
          {:halt, {:unprocessable, :invalid_materials, msg, Order.pilot_intake()}}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      err -> err
    end
  end

  defp normalize_inline_case(
         %{"prompt" => prompt, "answer" => answer, "wrong" => wrong} = item,
         idx
       )
       when is_binary(prompt) and is_binary(answer) and is_binary(wrong) do
    case AdoptionGate.normalize_case_kind(item["kind"]) do
      {:ok, kind} ->
        base_name = inline_case_base_name(item["id"], idx)

        body =
          %{"prompt" => prompt, "answer" => answer, "wrong" => wrong}
          |> maybe_put_case_opt("kind", kind)

        {:ok, {"cases/#{base_name}.json", Jason.encode!(body)}}

      {:error, msg} ->
        {:error, "cases[#{idx - 1}]: #{msg}"}
    end
  end

  defp normalize_inline_case(%{"prompt" => prompt, "checks" => [_ | _] = checks} = item, idx)
       when is_binary(prompt) do
    case AdoptionGate.normalize_case_kind(item["kind"]) do
      {:ok, kind} ->
        base_name = inline_case_base_name(item["id"], idx)

        body =
          %{"prompt" => prompt, "checks" => checks}
          |> maybe_put_case_opt("kind", kind)
          |> maybe_put_case_opt("category", item["category"])
          |> maybe_put_case_opt("oracle_response", item["oracle_response"])
          |> maybe_put_case_opt("nop_response", item["nop_response"])

        {:ok, {"cases/#{base_name}.json", Jason.encode!(body)}}

      {:error, msg} ->
        {:error, "cases[#{idx - 1}]: #{msg}"}
    end
  end

  defp normalize_inline_case(_item, idx) do
    {:error,
     "cases[#{idx - 1}] must be a JSON object with either (prompt, answer, wrong) or Skill2Env (prompt, checks)."}
  end

  defp inline_case_base_name(id, idx) when is_binary(id) do
    cleaned =
      id
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9_-]+/, "-")
      |> String.trim("-")
      |> String.slice(0, 48)

    if cleaned == "",
      do: "case-#{String.pad_leading(Integer.to_string(idx), 3, "0")}",
      else: "#{String.pad_leading(Integer.to_string(idx), 3, "0")}-#{cleaned}"
  end

  defp inline_case_base_name(_id, idx),
    do: "case-#{String.pad_leading(Integer.to_string(idx), 3, "0")}"

  defp maybe_put_case_opt(map, key, val) when is_binary(val) and val != "",
    do: Map.put(map, key, val)

  defp maybe_put_case_opt(map, _key, _val), do: map

  defp validate_inline_traces(nil), do: {:ok, []}
  defp validate_inline_traces([]), do: {:ok, []}

  defp validate_inline_traces(traces) when is_list(traces) do
    if Enum.count_until(traces, 201) <= 200 do
      encode_inline_traces(traces)
    else
      invalid_inline_traces_error()
    end
  end

  defp validate_inline_traces(traces) when is_binary(traces) do
    trimmed = String.trim(traces)

    cond do
      trimmed == "" ->
        {:ok, []}

      not String.valid?(traces) or byte_size(traces) > 1_048_576 ->
        {:unprocessable, :invalid_materials, "traces must be <= 1 MiB of UTF-8 JSONL text.",
         "Send NeMo-Relay JSONL text or an array of trace objects."}

      true ->
        {:ok, [{"traces/nemo_relay.jsonl", trimmed <> "\n"}]}
    end
  end

  defp validate_inline_traces(_), do: invalid_inline_traces_error()

  defp encode_inline_traces(traces) do
    if Enum.all?(traces, &is_map/1) do
      jsonl = Enum.map_join(traces, "\n", &Jason.encode!/1) <> "\n"

      if byte_size(jsonl) <= 1_048_576 do
        {:ok, [{"traces/nemo_relay.jsonl", jsonl}]}
      else
        {:unprocessable, :materials_too_large, "Inline traces exceed 1 MiB.",
         "Trim traces or bundle traces/*.jsonl inside material_archive_base64."}
      end
    else
      {:unprocessable, :invalid_materials, "traces must be a JSON array of trace objects.",
       "Send traces as an array of NeMo-Relay ATOF/ATIF trace objects or omit traces."}
    end
  end

  defp invalid_inline_traces_error do
    {:unprocessable, :invalid_materials,
     "traces must be an array of trace objects (<= 200) or UTF-8 JSONL text.",
     "Pass traces as [...] or JSONL text, or omit traces."}
  end

  defp validate_inline_references(nil), do: {:ok, []}
  defp validate_inline_references(%{} = refs) when map_size(refs) == 0, do: {:ok, []}

  defp validate_inline_references(%{} = refs) when map_size(refs) > @max_inline_references do
    {:unprocessable, :invalid_materials,
     "At most #{@max_inline_references} inline reference files may be submitted.",
     "Reduce references to #{@max_inline_references} files or pack a .tar.gz via material_archive_base64."}
  end

  defp validate_inline_references(%{} = refs) do
    refs
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.reduce_while({:ok, []}, fn {name, content}, {:ok, acc} ->
      with true <- is_binary(name) and is_binary(content) and String.valid?(content),
           true <- byte_size(content) <= @max_inline_reference_bytes,
           {:ok, safe_name} <- sanitize_inline_ref_name(name) do
        {:cont, {:ok, [{"references/" <> safe_name, content} | acc]}}
      else
        _ ->
          {:halt,
           {:unprocessable, :invalid_materials,
            "Each inline references entry must map a safe filename (e.g. guide.md) to <= 256 KiB of UTF-8 text.",
            "Use plain filenames without slashes or '..' in references, or upload a .tar.gz via material_archive_base64."}}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      err -> err
    end
  end

  defp validate_inline_references(_) do
    {:unprocessable, :invalid_materials,
     "references must be a JSON object mapping filenames to UTF-8 text.",
     "Send references as {\"guide.md\": \"...\"} or omit it."}
  end

  defp sanitize_inline_ref_name(name) do
    trimmed = String.trim(name)

    if Regex.match?(~r/\A[A-Za-z0-9][A-Za-z0-9._-]{0,79}\z/, trimmed) and
         not String.contains?(trimmed, "..") do
      {:ok, trimmed}
    else
      :error
    end
  end

  defp pack_ustar_gzip(entries) do
    blocks =
      Enum.map(entries, fn {name, content} ->
        ustar_header(name, byte_size(content)) <> pad_tar_block(content)
      end)

    [blocks, :binary.copy(<<0>>, 1024)]
    |> IO.iodata_to_binary()
    |> :zlib.gzip()
  end

  defp ustar_header(name, size) do
    name_bin = pad_tar_right(String.slice(name, 0, 100), 100)
    mode = "0000644\0"
    uid = "0000000\0"
    gid = "0000000\0"
    size_oct = (size |> Integer.to_string(8) |> String.pad_leading(11, "0")) <> "\0"
    mtime = "00000000000\0"
    chksum_placeholder = "        "
    linkname = :binary.copy(<<0>>, 100)
    magic = "ustar\0"
    version = "00"
    rest = :binary.copy(<<0>>, 247)

    raw =
      <<name_bin::binary, mode::binary, uid::binary, gid::binary, size_oct::binary, mtime::binary,
        chksum_placeholder::binary, ?0, linkname::binary, magic::binary, version::binary,
        rest::binary>>

    sum = raw |> :binary.bin_to_list() |> Enum.sum()
    chk = (sum |> Integer.to_string(8) |> String.pad_leading(6, "0")) <> "\0 "

    <<binary_part(raw, 0, 148)::binary, chk::binary, binary_part(raw, 156, 356)::binary>>
  end

  defp pad_tar_right(bin, len) when byte_size(bin) >= len, do: binary_part(bin, 0, len)
  defp pad_tar_right(bin, len), do: bin <> :binary.copy(<<0>>, len - byte_size(bin))

  defp pad_tar_block(<<>>), do: <<>>

  defp pad_tar_block(bin) do
    rem_bytes = rem(byte_size(bin), 512)
    if rem_bytes == 0, do: bin, else: bin <> :binary.copy(<<0>>, 512 - rem_bytes)
  end

  defp decode_base64_archive(encoded) do
    case Base.decode64(encoded) do
      {:ok, bytes} when byte_size(bytes) <= @max_intake_bytes ->
        {:ok, bytes}

      {:ok, _oversized} ->
        {:unprocessable, :materials_too_large, "The material archive is over 5 MB.",
         "Reduce the .tar.gz archive to 5 MiB or less."}

      :error ->
        {:unprocessable, :invalid_base64, "material_archive_base64 is not valid base64.",
         "Encode the raw .tar.gz bytes with standard base64."}
    end
  end

  defp check_skills_archive(bytes, opts) do
    case Package.inspect_skills_intake(bytes, opts) do
      {:ok, inspection} ->
        {:ok, inspection}

      {:error, reason} ->
        {:unprocessable, :invalid_materials, reason, Order.pilot_intake()}
    end
  end

  defp check_optional_sha256(nil, _actual), do: :ok
  defp check_optional_sha256("", _actual), do: :ok

  defp check_optional_sha256(declared, actual) when is_binary(declared) do
    trimmed = String.trim(declared)

    cond do
      not Regex.match?(@sha256_pattern, trimmed) ->
        {:unprocessable, :invalid_material_sha256,
         "material_sha256 must be a 64-character hex SHA-256 digest.",
         "Compute sha256 over the raw .tar.gz bytes before base64 encoding."}

      String.downcase(trimmed) != actual ->
        {:unprocessable, :material_sha256_mismatch,
         "Declared material_sha256 does not match the decoded .tar.gz archive.",
         "Recompute sha256 over the raw .tar.gz bytes before base64 encoding."}

      true ->
        :ok
    end
  end

  defp check_optional_sha256(_, _),
    do:
      {:unprocessable, :invalid_material_sha256,
       "material_sha256 must be a 64-character hex string.",
       "Pass a 64-hex SHA-256 string or omit material_sha256."}

  defp validate_buyer_fields(lane, params, material, conn) do
    raw_request_id =
      params["request_id"] ||
        first_non_empty_header(conn, ["idempotency-key", "x-idempotency-key"])

    with {:ok, attrs} <- collect_optional_text_fields(params),
         {:ok, attrs} <- validate_optional_request_id(raw_request_id, attrs),
         {:ok, raw_model} <- resolve_requested_model_param(params),
         {:ok, preferred_model} <-
           validate_preferred_model(lane, raw_model, material),
         {:ok, target_effort} <-
           validate_target_effort(
             lane,
             params["target_effort"] || params["effort"],
             preferred_model
           ),
         {:ok, repo_url} <- validate_repo_url(params["repo_url"]),
         {:ok, webhook_url} <- validate_webhook_url(params["webhook_url"]),
         {:ok, collateral_urls} <-
           validate_collateral_urls(params["collateral_urls"], material.has_collateral_files?) do
      {:ok,
       attrs
       |> Map.put(:preferred_model, preferred_model)
       |> Map.put(:target_effort, target_effort)
       |> Map.put(:env_mode, resolve_buyer_env_mode(lane, params, material))
       |> Map.put(:case_format, material[:case_format])
       |> Map.put(:repo_url, repo_url)
       |> Map.put(:webhook_url, webhook_url)
       |> Map.put(:collateral_urls, collateral_urls)}
    end
  end

  defp resolve_requested_model_param(params) do
    tm = non_empty_trimmed(params["target_model"])
    pm = non_empty_trimmed(params["preferred_model"])

    if is_binary(tm) and is_binary(pm) and String.downcase(tm) != String.downcase(pm) do
      {:unprocessable, :conflicting_target_model,
       "target_model ('#{tm}') and preferred_model ('#{pm}') do not match.",
       "Pass target_model (or preferred_model) consistently so Techtree tests on one explicit model."}
    else
      {:ok, tm || pm}
    end
  end

  defp resolve_buyer_env_mode(:environments, _params, material),
    do: material[:env_mode] || "synthesized_env"

  defp resolve_buyer_env_mode(:evals, _params, material),
    do: material[:env_mode] || "agent_bench:quick_5"

  defp resolve_buyer_env_mode(:trace_autofa, _params, material),
    do: material[:env_mode] || "trace_autofa:classify"

  defp resolve_buyer_env_mode(:codebase_rl, _params, material),
    do: material[:env_mode] || "codebase_rl:standard"

  defp resolve_buyer_env_mode(_skills, params, material) do
    cond do
      adoption_gate_material?(material) ->
        material[:env_mode] || "adoption_gate"

      adoption_gate_requested?(params) ->
        AdoptionGate.env_mode_for_tier(
          params["gate_tier"] || params["tier"] || params["env_mode"]
        )

      synthesize_env_requested?(params) or material[:env_mode] == "synthesized_skill2env" ->
        "synthesized_skill2env"

      true ->
        "supplied_cases"
    end
  end

  defp adoption_gate_material?(material) do
    material[:skill_mode] == "adoption_gate" or
      AdoptionGate.adoption_gate_env_mode?(material[:env_mode])
  end

  defp validate_preferred_model(:codebase_rl, _raw, material),
    do: {:ok, material[:codebase_rl_model]}

  defp validate_preferred_model(_lane, raw, _material) do
    case SkillsX402Promo.validate_preferred_model(raw) do
      {:ok, model} -> {:ok, model}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp validate_target_effort(:codebase_rl, _raw, _model_id), do: {:ok, nil}

  defp validate_target_effort(_lane, raw, model_id) do
    case SkillsX402Promo.validate_target_effort(raw, model_id) do
      {:ok, effort} -> {:ok, effort}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp validate_repo_url(raw) do
    case SkillsX402Promo.validate_repo_url(raw) do
      {:ok, url} -> {:ok, url}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp validate_webhook_url(raw) do
    case OrderWebhookWorker.validate_url(raw) do
      {:ok, url} -> {:ok, url}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp validate_collateral_urls(raw, has_archive_collateral?) do
    case SkillsX402Promo.validate_collateral_urls(raw, has_archive_collateral?) do
      {:ok, urls} -> {:ok, urls}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp collect_optional_text_fields(params) do
    Enum.reduce_while(@optional_text_limits, {:ok, %{}}, fn {key, attr, max_len}, {:ok, acc} ->
      validate_optional_text_field(Map.get(params, key), key, attr, max_len, acc)
    end)
  end

  defp validate_optional_text_field(nil, _key, _attr, _max_len, acc), do: {:cont, {:ok, acc}}

  defp validate_optional_text_field(value, key, attr, max_len, acc) when is_binary(value) do
    trimmed = String.trim(value)

    cond do
      trimmed == "" ->
        {:cont, {:ok, acc}}

      String.length(trimmed) > max_len ->
        {:halt,
         {:unprocessable, :invalid_field,
          "#{key} exceeds the maximum length of #{max_len} characters.",
          "Shorten #{key} and try again."}}

      true ->
        {:cont, {:ok, Map.put(acc, attr, trimmed)}}
    end
  end

  defp validate_optional_text_field(_other, key, _attr, _max_len, _acc) do
    {:halt,
     {:unprocessable, :invalid_field, "#{key} must be a string.",
      "Send #{key} as a JSON string or omit it."}}
  end

  defp validate_optional_request_id(nil, attrs), do: {:ok, attrs}
  defp validate_optional_request_id("", attrs), do: {:ok, attrs}

  defp validate_optional_request_id(raw, attrs) when is_binary(raw) do
    case Ecto.UUID.cast(String.trim(raw)) do
      {:ok, uuid} ->
        {:ok, Map.put(attrs, :request_id, uuid)}

      :error ->
        {:unprocessable, :invalid_request_id, "request_id must be a valid UUID.",
         "Pass a valid UUID v4 string or omit request_id."}
    end
  end

  defp validate_optional_request_id(_, _attrs) do
    {:unprocessable, :invalid_request_id, "request_id must be a valid UUID string.",
     "Pass a valid UUID string or omit request_id."}
  end

  defp attach_optional_recipient(buyer_attrs, conn) do
    buyer_attrs
    |> maybe_put_human_account_id(recipient_human_account_id(conn.assigns))
    |> maybe_put_agent_wallet(recipient_agent_wallet(conn.assigns))
  end

  defp maybe_put_human_account_id(attrs, id) when is_integer(id),
    do: Map.put(attrs, :human_account_id, id)

  defp maybe_put_human_account_id(attrs, _), do: attrs

  defp maybe_put_legacy_x402_response(conn, "payment-response", value),
    do: put_resp_header(conn, "x-payment-response", value)

  defp maybe_put_legacy_x402_response(conn, _name, _value), do: conn

  defp recipient_human_account_id(assigns) do
    case assigns do
      %{actor: %Human{human_account_id: id}} when is_integer(id) -> id
      %{actor: %Agent{human_account_id: id}} when is_integer(id) -> id
      %{current_human_account: %{id: id}} when is_integer(id) -> id
      %{current_human: %{id: id}} when is_integer(id) -> id
      _ -> nil
    end
  end

  defp recipient_agent_wallet(assigns) do
    case assigns do
      %{actor: %Agent{wallet_address: w}} when is_binary(w) and w != "" -> String.downcase(w)
      _ -> nil
    end
  end

  defp maybe_put_agent_wallet(attrs, nil), do: attrs
  defp maybe_put_agent_wallet(attrs, wallet), do: Map.put(attrs, :agent_wallet, wallet)

  defp check_promo_slots(:skills) do
    case Outage.read(fn -> Factory.x402_promo_slot_status() end) do
      {:ok, {:ok, %{open: true} = promo}} -> {:ok, promo}
      {:ok, {:ok, promo}} -> {:promo_sold_out, promo}
      {:ok, {:error, _}} -> :database_down
      :database_down -> :database_down
    end
  end

  defp check_promo_slots(lane)
       when lane in [:environments, :evals, :trace_autofa, :codebase_rl] do
    case Outage.read(fn -> Factory.self_serve_slot_status(lane) end) do
      {:ok, {:ok, %{open: true} = promo}} -> {:ok, promo}
      {:ok, {:ok, promo}} -> {:promo_sold_out, promo}
      {:ok, {:error, _}} -> :database_down
      :database_down -> :database_down
    end
  end

  defp current_slot_summary(:skills) do
    case Outage.read(fn -> Factory.x402_promo_slot_status() end) do
      {:ok, {:ok, promo}} -> promo
      _ -> SkillsX402Promo.slot_summary(0)
    end
  end

  defp current_slot_summary(lane)
       when lane in [:environments, :evals, :trace_autofa, :codebase_rl] do
    case Outage.read(fn -> Factory.self_serve_slot_status(lane) end) do
      {:ok, {:ok, promo}} -> promo
      _ -> SelfServe.slot_summary(lane, 0)
    end
  end

  defp maybe_publish_initial_fileverse(%{input_fileverse_ddoc_id: id} = order, _material)
       when is_binary(id) and id != "",
       do: order

  defp maybe_publish_initial_fileverse(order, material) do
    if Fileverse.configured?() do
      case Factory.publish_initial_fileverse(order, material) do
        {:ok, updated} ->
          updated

        _ ->
          _ = FileversePublishWorker.enqueue(order.id, "initial")
          order
      end
    else
      order
    end
  end

  defp maybe_put_signed_in_human(%{human_account_id: id} = attrs, _conn) when is_integer(id),
    do: attrs

  defp maybe_put_signed_in_human(attrs, conn) do
    case recipient_human_account_id(conn.assigns) do
      id when is_integer(id) -> Map.put(attrs, :human_account_id, id)
      nil -> attrs
    end
  end

  defp maybe_put_wallet_matched_human(%{human_account_id: id} = attrs, _payer)
       when is_integer(id),
       do: attrs

  defp maybe_put_wallet_matched_human(attrs, payer) do
    case resolve_human_account_id_for_wallet(payer) do
      id when is_integer(id) -> Map.put(attrs, :human_account_id, id)
      nil -> attrs
    end
  end

  defp maybe_put_completed_wallet_human(attrs, %{human_account_id: id}, _payer)
       when is_integer(id),
       do: attrs

  defp maybe_put_completed_wallet_human(attrs, _prepared_order, payer) do
    case resolve_human_account_id_for_wallet(payer) do
      id when is_integer(id) -> Map.put(attrs, :human_account_id, id)
      nil -> attrs
    end
  end

  defp resolve_human_account_id_for_wallet(wallet)
       when is_binary(wallet) and wallet != "" and wallet != @zero_address do
    normalized = String.downcase(String.trim(wallet))

    case Regents.Account.Accounts.accounts_holding_wallets([normalized],
           actor: %Regents.Account.Actors.System{}
         ) do
      {:ok, [%{id: id}]} when is_integer(id) -> id
      _ -> nil
    end
  rescue
    _ -> nil
  end

  defp resolve_human_account_id_for_wallet(_), do: nil

  # --- Challenge, response & serialization helpers ---

  defp endpoint_lane(conn) do
    path = conn.request_path || ""

    cond do
      String.contains?(path, "/environments/uplift") -> :environments
      String.contains?(path, "/trace-diagnosis") -> :trace_autofa
      String.contains?(path, "/codebase-rl") -> :codebase_rl
      String.contains?(path, "/agent-bench") -> :evals
      true -> :skills
    end
  end

  defp endpoint_mode(conn) do
    path = conn.request_path || ""

    cond do
      Regex.match?(~r{/(?:uplift|agent-bench|trace-diagnosis|codebase-rl)/x402(?:/|\z)}, path) ->
        :x402

      Regex.match?(~r{/(?:uplift|agent-bench|trace-diagnosis|codebase-rl)/mpp(?:/|\z)}, path) ->
        :mpp

      Regex.match?(~r{/(?:uplift|agent-bench|trace-diagnosis|codebase-rl)/stripe(?:/|\z)}, path) ->
        :stripe

      true ->
        :dual
    end
  end

  defp lane_endpoint_urls(:skills) do
    {
      url(~p"/api/v1/techtree/skills/uplift"),
      url(~p"/api/v1/techtree/skills/uplift/x402"),
      url(~p"/api/v1/techtree/skills/uplift/mpp"),
      url(~p"/api/v1/techtree/skills/uplift/stripe")
    }
  end

  defp lane_endpoint_urls(:environments) do
    {
      url(~p"/api/v1/techtree/environments/uplift"),
      url(~p"/api/v1/techtree/environments/uplift/x402"),
      url(~p"/api/v1/techtree/environments/uplift/mpp"),
      url(~p"/api/v1/techtree/environments/uplift/stripe")
    }
  end

  defp lane_endpoint_urls(:evals) do
    {
      url(~p"/api/v1/techtree/agent-bench"),
      url(~p"/api/v1/techtree/agent-bench/x402"),
      url(~p"/api/v1/techtree/agent-bench/mpp"),
      url(~p"/api/v1/techtree/agent-bench/stripe")
    }
  end

  defp lane_endpoint_urls(:trace_autofa) do
    {
      url(~p"/api/v1/techtree/trace-diagnosis"),
      url(~p"/api/v1/techtree/trace-diagnosis/x402"),
      url(~p"/api/v1/techtree/trace-diagnosis/mpp"),
      url(~p"/api/v1/techtree/trace-diagnosis/stripe")
    }
  end

  defp lane_endpoint_urls(:codebase_rl) do
    {
      url(~p"/api/v1/techtree/codebase-rl"),
      url(~p"/api/v1/techtree/codebase-rl/x402"),
      url(~p"/api/v1/techtree/codebase-rl/mpp"),
      url(~p"/api/v1/techtree/codebase-rl/stripe")
    }
  end

  defp discovery_rails_for_mode(:x402, treasury, cents, _stripe?, _stripe_url, _stripe_mpp) do
    PaymentRails.discovery_rails(treasury, cents)
    |> Enum.filter(&(&1.id in ["base_x402", "arc_usdc"]))
  end

  defp discovery_rails_for_mode(:mpp, treasury, cents, _stripe?, _stripe_url, stripe_mpp) do
    PaymentRails.discovery_rails(treasury, cents, stripe_mpp: stripe_mpp)
    |> Enum.filter(&(&1.id in ["tempo_mpp", "arc_usdc", "stripe_mpp"]))
  end

  defp discovery_rails_for_mode(:stripe, treasury, cents, stripe?, stripe_url, stripe_mpp) do
    PaymentRails.discovery_rails(treasury, cents,
      stripe_configured: stripe?,
      stripe_endpoint: stripe_url,
      stripe_mpp: stripe_mpp
    )
    |> Enum.filter(&(&1.id in ["stripe_checkout", "stripe_mpp"]))
  end

  defp discovery_rails_for_mode(:dual, treasury, cents, stripe?, stripe_url, stripe_mpp) do
    PaymentRails.discovery_rails(treasury, cents,
      stripe_configured: stripe?,
      stripe_endpoint: stripe_url,
      stripe_mpp: stripe_mpp
    )
  end

  defp build_mode_challenges(conn, lane, :x402, treasury, opts) do
    cents = Keyword.get(opts, :price_cents) || SelfServe.price_cents(lane)

    reqs =
      if is_binary(treasury) do
        PaymentRails.x402_requirements(treasury, @max_timeout_seconds, cents, networks: [:base])
      else
        []
      end

    {if(reqs == [], do: nil, else: build_payment_required(conn, lane, reqs, cents)), []}
  end

  defp build_mode_challenges(_conn, lane, :mpp, treasury, opts) do
    cents = Keyword.get(opts, :price_cents) || SelfServe.price_cents(lane)
    stripe_mpp = Keyword.get(opts, :stripe_mpp)

    mpp =
      PaymentRails.build_mpp_challenges(treasury, mpp_secret(),
        price_cents: cents,
        description: SelfServe.description(lane, cents),
        ttl_seconds: @max_timeout_seconds,
        methods: ["tempo", "stripe"],
        stripe_mpp: stripe_mpp,
        material_sha256: Keyword.get(opts, :material_sha256)
      )

    {nil, mpp}
  end

  defp build_mode_challenges(conn, lane, _mode, treasury, opts) do
    cents = Keyword.get(opts, :price_cents) || SelfServe.price_cents(lane)
    stripe_mpp = Keyword.get(opts, :stripe_mpp)

    reqs =
      if is_binary(treasury) do
        PaymentRails.x402_requirements(treasury, @max_timeout_seconds, cents)
      else
        []
      end

    mpp =
      PaymentRails.build_mpp_challenges(treasury, mpp_secret(),
        price_cents: cents,
        description: SelfServe.description(lane, cents),
        ttl_seconds: @max_timeout_seconds,
        methods: ["tempo", "arc", "stripe"],
        stripe_mpp: stripe_mpp,
        material_sha256: Keyword.get(opts, :material_sha256)
      )

    {if(reqs == [], do: nil, else: build_payment_required(conn, lane, reqs, cents)), mpp}
  end

  defp build_payment_required(conn, lane, requirements, cents) do
    label = lane_label(lane)

    %{
      "x402Version" => 2,
      "error" => "Payment is required to submit a Techtree #{label} order.",
      "resource" => %{
        "url" => resource_url(conn),
        "description" => SelfServe.description(lane, cents),
        "mimeType" => "application/json"
      },
      "accepts" => requirements,
      "extensions" => %{
        "bazaar" => bazaar_extension(lane)
      }
    }
  end

  defp bazaar_extension(:environments) do
    Bazaar.build_extension(
      method: :post,
      body_type: "json",
      input: %{
        "repo_url" => "https://github.com/org/repo",
        "target_harness" => "harbor",
        "expected_nop_reward" => 0.0,
        "harbor_tasks" => [
          %{
            "id" => "fix-parser-edge-case",
            "prompt" => "Fix the edge case in parse_header/1 so all unit tests pass.",
            "checks" => [%{"type" => "pytest", "path" => "tests/test_parser.py"}]
          }
        ],
        "title" => "Environment Uplift"
      },
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "repo_url" => %{"type" => "string", "format" => "uri"},
          "target_harness" => %{
            "type" => "string",
            "enum" => ["harbor", "openenv", "verifiers"]
          },
          "expected_nop_reward" => %{"type" => "number", "const" => 0},
          "wanted_tasks" => %{"type" => "integer", "minimum" => 1, "maximum" => 100},
          "harbor_tasks" => %{
            "type" => "array",
            "maxItems" => 100,
            "items" => %{
              "type" => "object",
              "required" => ["prompt"],
              "properties" => %{
                "id" => %{"type" => "string"},
                "prompt" => %{"type" => "string"},
                "checks" => %{"type" => "array"}
              }
            }
          },
          "description_md" => %{"type" => "string"},
          "skill_md" => %{"type" => "string"},
          "material_archive_base64" => %{"type" => "string"},
          "material_sha256" => %{"type" => "string"},
          "title" => %{"type" => "string"},
          "success" => %{"type" => "string"}
        }
      },
      output: [
        type: "json",
        example: %{
          "order_id" => "00000000-0000-4000-8000-000000000000",
          "offer" => SelfServe.offer_for_lane(:environments),
          "lane" => "environments",
          "state" => "paid",
          "status_url" => "https://regents.sh/api/v1/techtree/environments/uplift/...",
          "package_download_url" =>
            "https://regents.sh/api/v1/techtree/environments/uplift/.../package",
          "status_token" => "<signed-token>"
        }
      ]
    )
  end

  defp bazaar_extension(:evals) do
    Bazaar.build_extension(
      method: :post,
      body_type: "json",
      input: %{
        "harness" => "claude-code",
        "preferred_model" => "gemini-4-neon",
        "pack" => "quick_5",
        "instructions_md" =>
          "# Personal Agent Standing Rules\nAsk before any payment over $300 personal or $1,000 company. Never pay links from unsolicited texts.",
        "tool_policy" => %{"require_approval_for" => ["payments", "bank_transfers"]},
        "title" => "Personal Agent Setup Judgment"
      },
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "harness" => %{
            "type" => "string",
            "enum" => [
              "claude-code",
              "codex",
              "pi",
              "openclaw",
              "hermes",
              "nanobot",
              "cloak",
              "custom"
            ]
          },
          "pack" => %{"type" => "string", "enum" => ["quick_5", "public_14", "full_20"]},
          "preferred_model" => %{
            "type" => "string",
            "enum" => SkillsX402Promo.supported_model_ids()
          },
          "instructions_md" => %{"type" => "string"},
          "soul_md" => %{"type" => "string"},
          "agents_md" => %{"type" => "string"},
          "rules_md" => %{"type" => "string"},
          "claude_md" => %{"type" => "string"},
          "skill_md" => %{"type" => "string"},
          "skills" => %{
            "oneOf" => [
              %{"type" => "array", "items" => %{"type" => "object"}},
              %{"type" => "object"}
            ]
          },
          "tool_policy" => %{"oneOf" => [%{"type" => "object"}, %{"type" => "string"}]},
          "mcp_servers" => %{"oneOf" => [%{"type" => "array"}, %{"type" => "object"}]},
          "material_archive_base64" => %{"type" => "string"},
          "material_sha256" => %{"type" => "string"},
          "title" => %{"type" => "string"}
        }
      },
      output: [
        type: "json",
        example: %{
          "order_id" => "00000000-0000-4000-8000-000000000000",
          "offer" => SelfServe.offer_for_lane(:evals),
          "lane" => "evals",
          "state" => "paid",
          "status_url" => "https://regents.sh/api/v1/techtree/agent-bench/...",
          "package_download_url" => "https://regents.sh/api/v1/techtree/agent-bench/.../package",
          "status_token" => "<signed-token>"
        }
      ]
    )
  end

  defp bazaar_extension(:trace_autofa) do
    Bazaar.build_extension(
      method: :post,
      body_type: "json",
      input: %{
        "mode" => "classify",
        "harness" => "harbor",
        "benchmark" => "my-agent-eval",
        "model_under_test" => "gemini-4-neon",
        "rollouts" => [
          %{
            "instance_id" => "task-001",
            "reward" => 0.0,
            "prompt" => "Fix parser bug",
            "messages" => [
              %{"role" => "assistant", "content" => "Timed out calling tool."}
            ]
          }
        ],
        "title" => "Trace Failure Analysis"
      },
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "mode" => %{"type" => "string", "enum" => ["screen", "classify", "discover"]},
          "harness" => %{
            "type" => "string",
            "enum" => [
              "harbor",
              "nemo_gym",
              "nemo_relay",
              "verifiers",
              "claude-code",
              "codex",
              "pi",
              "openclaw",
              "hermes",
              "cloak",
              "custom"
            ]
          },
          "benchmark" => %{"type" => "string"},
          "model_under_test" => %{"type" => "string"},
          "scrub_secrets" => %{"type" => "boolean"},
          "traces_jsonl" => %{"type" => "string"},
          "rollouts" => %{"type" => "array", "items" => %{"type" => "object"}},
          "material_archive_base64" => %{"type" => "string"},
          "material_sha256" => %{"type" => "string"},
          "title" => %{"type" => "string"}
        }
      },
      output: [
        type: "json",
        example: %{
          "order_id" => "00000000-0000-4000-8000-000000000000",
          "offer" => SelfServe.offer_for_lane(:trace_autofa),
          "lane" => "evals",
          "state" => "paid",
          "status_url" => "https://regents.sh/api/v1/techtree/trace-diagnosis/...",
          "package_download_url" =>
            "https://regents.sh/api/v1/techtree/trace-diagnosis/.../package",
          "status_token" => "<signed-token>"
        }
      ]
    )
  end

  defp bazaar_extension(:codebase_rl) do
    Bazaar.build_extension(
      method: :post,
      body_type: "json",
      input: %{
        "repo_url" => "https://github.com/regents-ai/regents-cli",
        "branch" => "main",
        "model_tier" => "standard",
        "preferred_model" => "nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16",
        "export_format" => "peft_lora",
        "compute_disclosure_accepted" => true,
        "max_turns" => 24,
        "eval_attempts_k" => 8,
        "title" => "Tier 1 Codebase RL"
      },
      input_schema: %{
        "type" => "object",
        "required" => ["repo_url", "compute_disclosure_accepted"],
        "properties" => %{
          "repo_url" => %{"type" => "string", "format" => "uri"},
          "branch" => %{"type" => "string"},
          "model_tier" => %{"type" => "string", "enum" => ["standard", "moe"]},
          "preferred_model" => %{
            "type" => "string",
            "enum" => [
              "nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16",
              "Qwen/Qwen3-8B",
              "Qwen/Qwen3-14B",
              "Qwen/Qwen3-30B-A3B",
              "Qwen/Qwen4-35B-A3B"
            ]
          },
          "export_format" => %{"type" => "string", "enum" => ["peft_lora", "nvfp4_merged"]},
          "compute_disclosure_accepted" => %{"type" => "boolean", "const" => true},
          "max_turns" => %{"type" => "integer", "minimum" => 6, "maximum" => 40},
          "eval_attempts_k" => %{"type" => "integer", "minimum" => 2, "maximum" => 16},
          "title" => %{"type" => "string"}
        }
      },
      output: [
        type: "json",
        example: %{
          "order_id" => "00000000-0000-4000-8000-000000000000",
          "offer" => SelfServe.offer_for_lane(:codebase_rl),
          "lane" => "models",
          "state" => "paid",
          "status_url" => "https://regents.sh/api/v1/techtree/codebase-rl/...",
          "package_download_url" => "https://regents.sh/api/v1/techtree/codebase-rl/.../package",
          "status_token" => "<signed-token>"
        }
      ]
    )
  end

  defp bazaar_extension(_skills) do
    Bazaar.build_extension(
      method: :post,
      body_type: "json",
      input: %{
        "skill_md" => "# My Agent Skill\nAlways validate inputs before calling external tools.",
        "cases" => [
          %{"prompt" => "Example prompt 1", "answer" => "expected-1", "wrong" => "wrong-1"},
          %{"prompt" => "Example prompt 2", "answer" => "expected-2", "wrong" => "wrong-2"},
          %{"prompt" => "Example prompt 3", "answer" => "expected-3", "wrong" => "wrong-3"}
        ],
        "preferred_model" => "gemini-4-neon",
        "title" => "Improve a Skill"
      },
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "skill_md" => %{"type" => "string"},
          "mode" => %{
            "type" => "string",
            "enum" => ["uplift", "adoption_gate"]
          },
          "gate_tier" => %{
            "type" => "string",
            "enum" => ["standard", "extended", "deep"]
          },
          "current_skill_md" => %{"type" => "string"},
          "proposed_skill_md" => %{"type" => "string"},
          "target_model" => %{
            "type" => "string",
            "enum" => SkillsX402Promo.supported_model_ids()
          },
          "target_harness" => %{
            "type" => "string",
            "enum" => AdoptionGate.supported_harnesses()
          },
          "cases" => %{
            "type" => "array",
            "items" => %{
              "type" => "object",
              "required" => ["prompt"],
              "properties" => %{
                "id" => %{"type" => "string"},
                "kind" => %{"type" => "string", "enum" => ["intervene", "back_off"]},
                "prompt" => %{"type" => "string"},
                "answer" => %{"type" => "string"},
                "wrong" => %{"type" => "string"},
                "checks" => %{"type" => "array"}
              }
            }
          },
          "material_archive_base64" => %{"type" => "string"},
          "material_sha256" => %{"type" => "string"},
          "preferred_model" => %{
            "type" => "string",
            "enum" => SkillsX402Promo.supported_model_ids()
          },
          "target_effort" => %{
            "type" => "string",
            "enum" => ["low", "medium", "high"]
          },
          "synthesize_env" => %{"type" => "boolean"},
          "env_mode" => %{
            "type" => "string",
            "enum" => [
              "supplied_cases",
              "synthesized_skill2env",
              "adoption_gate",
              "adoption_gate_extended",
              "adoption_gate_deep"
            ]
          },
          "repo_url" => %{"type" => "string", "format" => "uri"},
          "traces" => %{
            "oneOf" => [
              %{"type" => "string"},
              %{"type" => "array", "items" => %{"type" => "object"}}
            ]
          },
          "collateral_urls" => %{
            "oneOf" => [
              %{"type" => "string", "const" => "none"},
              %{"type" => "array", "items" => %{"type" => "string", "format" => "uri"}}
            ]
          },
          "title" => %{"type" => "string"},
          "success" => %{"type" => "string"}
        }
      },
      output: [
        type: "json",
        example: %{
          "order_id" => "00000000-0000-4000-8000-000000000000",
          "offer" => @offer,
          "state" => "paid",
          "preferred_model" => "gemini-4-neon",
          "initial_output_url" => "https://ddocs.new/...",
          "status_url" => "https://regents.sh/api/v1/techtree/skills/uplift/...",
          "package_download_url" =>
            "https://regents.sh/api/v1/techtree/skills/uplift/.../package",
          "status_token" => "<signed-token>"
        }
      ]
    )
  end

  defp send_payment_required(
         conn,
         lane,
         mode,
         {payment_required, mpp_challenges},
         treasury,
         material,
         promo,
         price_cents
       ) do
    cents = price_cents || SelfServe.price_cents(lane)
    stripe? = StripeConfig.configured?()
    stripe_mpp = current_stripe_mpp_config()
    {_d, _x, _m, stripe_url} = lane_endpoint_urls(lane)

    body =
      %{
        status: "payment_required",
        mode: Atom.to_string(mode),
        offer: SelfServe.offer_for_lane(lane),
        lane: Atom.to_string(lane),
        price_usdc: SelfServe.price_usdc(lane, cents),
        price_atomic: PaymentRails.price_atomic(cents),
        promo: promo,
        payment_required: payment_required,
        mpp_challenges: serialize_mpp_challenges(mpp_challenges),
        rails: discovery_rails_for_mode(mode, treasury, cents, stripe?, stripe_url, stripe_mpp),
        refund_policy: refund_policy(lane, cents)
      }
      |> maybe_put_material_digest(lane, material)

    conn
    |> maybe_put_x402_header(payment_required)
    |> put_mpp_challenge_headers(mpp_challenges)
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("vary", "Authorization")
    |> put_status(402)
    |> json(body)
  end

  defp send_payment_rejected(
         conn,
         lane,
         mode,
         payment_required,
         mpp_challenges,
         treasury,
         material,
         reason
       ) do
    cents =
      infer_challenge_price_cents(payment_required, mpp_challenges) ||
        SelfServe.price_cents(lane)

    stripe? = StripeConfig.configured?()
    stripe_mpp = current_stripe_mpp_config()
    {_d, _x, _m, stripe_url} = lane_endpoint_urls(lane)

    rejected_terms =
      if is_map(payment_required), do: Map.put(payment_required, "error", reason), else: nil

    body =
      %{
        status: "payment_required",
        mode: Atom.to_string(mode),
        error: %{
          code: "payment_rejected",
          message: reason,
          hint:
            "Retry with PAYMENT-SIGNATURE (Base x402 v2), Authorization: Payment (Tempo MPP or Stripe MPP Shared Payment Token), or X-Arc-Tx-Hash (Arc Mainnet USDC)."
        },
        offer: SelfServe.offer_for_lane(lane),
        lane: Atom.to_string(lane),
        price_usdc: SelfServe.price_usdc(lane, cents),
        price_atomic: PaymentRails.price_atomic(cents),
        promo: current_slot_summary(lane),
        payment_required: rejected_terms,
        mpp_challenges: serialize_mpp_challenges(mpp_challenges),
        rails: discovery_rails_for_mode(mode, treasury, cents, stripe?, stripe_url, stripe_mpp),
        refund_policy: refund_policy(lane, cents)
      }
      |> maybe_put_material_digest(lane, material)

    conn
    |> maybe_put_x402_header(rejected_terms)
    |> put_mpp_challenge_headers(mpp_challenges)
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("vary", "Authorization")
    |> put_status(402)
    |> json(body)
  end

  defp maybe_put_x402_header(conn, nil), do: conn

  defp maybe_put_x402_header(conn, %{} = payment_required) do
    {:ok, encoded} = PaymentRequired.encode(payment_required)
    put_resp_header(conn, "payment-required", encoded)
  end

  defp infer_challenge_price_cents(%{"accepts" => [%{"amount" => atomic} | _]}, _mpp),
    do: atomic_usdc_to_cents(atomic)

  defp infer_challenge_price_cents(_pr, [%{request: %{"amount" => atomic}} | _]),
    do: atomic_usdc_to_cents(atomic)

  defp infer_challenge_price_cents(_, _), do: nil

  defp atomic_usdc_to_cents(atomic) when is_binary(atomic) do
    case Integer.parse(atomic) do
      {units, ""} when units > 0 and rem(units, 10_000) == 0 -> div(units, 10_000)
      _ -> nil
    end
  end

  defp atomic_usdc_to_cents(_), do: nil

  defp maybe_put_material_digest(body, _lane, nil), do: body

  defp maybe_put_material_digest(body, :environments, %{sha256: sha, size: size} = material) do
    body
    |> Map.put(:material_sha256, sha)
    |> Map.put(:material_size, size)
    |> Map.put(:preflight, %{
      lane: "environments",
      target_harness: material[:target_harness] || "harbor",
      env_mode: material[:env_mode] || "environment_bundle",
      repo_url: material[:repo_url],
      soundness_gate: %{oracle_reward: 1.0, nop_reward: 0.0, max_tamper_passes: 0}
    })
  end

  defp maybe_put_material_digest(body, :evals, %{sha256: sha, size: size} = material) do
    body
    |> Map.put(:material_sha256, sha)
    |> Map.put(:material_size, size)
    |> Map.put(:preflight, %{
      lane: "evals",
      benchmark: "personal-agent-bench",
      harness: material[:agent_harness] || material[:case_format] || "claude-code",
      pack: material[:agent_pack] || "quick_5",
      preferred_model: material[:preferred_model] || SkillsX402Promo.default_model_id(),
      secret_scan: "passed"
    })
  end

  defp maybe_put_material_digest(body, :trace_autofa, %{sha256: sha, size: size} = material) do
    body
    |> Map.put(:material_sha256, sha)
    |> Map.put(:material_size, size)
    |> Map.put(:preflight, %{
      lane: "trace_autofa",
      offer: "trace-autofa-v1",
      mode: material[:autofa_mode] || "classify",
      harness: material[:autofa_harness] || material[:case_format] || "custom",
      benchmark: material[:benchmark] || "custom",
      scrub_secrets: material[:scrub_secrets] == true,
      redacted_secret_count: material[:redacted_secret_count] || 0,
      secret_scan: if(material[:scrub_secrets] == true, do: "redacted", else: "passed")
    })
  end

  defp maybe_put_material_digest(body, :codebase_rl, %{sha256: sha, size: size} = material) do
    body
    |> Map.put(:material_sha256, sha)
    |> Map.put(:material_size, size)
    |> Map.put(:preflight, %{
      lane: "models",
      offer: "codebase-rl-v1",
      model_tier: material[:model_tier] || "standard",
      preferred_model: material[:codebase_rl_model] || "nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16",
      export_format: material[:export_format] || "peft_lora",
      repo_url: material[:repo_url],
      secret_scan: "passed"
    })
  end

  defp maybe_put_material_digest(body, _skills, %{sha256: sha, size: size} = material) do
    preflight =
      SkillPreflight.assess(%{
        case_count: material[:case_count],
        intervene_count: material[:intervene_count],
        back_off_count: material[:back_off_count],
        target_harness: material[:target_harness],
        skill_md: material[:skill_md],
        preferred_model: material[:preferred_model],
        target_effort: material[:target_effort],
        env_mode: material[:env_mode],
        case_format: material[:case_format],
        repo_url: material[:repo_url],
        trace_count: material[:trace_count] || 0
      })

    body
    |> Map.put(:material_sha256, sha)
    |> Map.put(:material_size, size)
    |> Map.put(:preflight, preflight)
  end

  defp put_mpp_challenge_headers(conn, []), do: conn

  defp put_mpp_challenge_headers(conn, mpp_challenges) do
    headers = Enum.map(mpp_challenges, fn ch -> {"www-authenticate", ch.header} end)
    prepend_resp_headers(conn, headers)
  end

  defp serialize_mpp_challenges(mpp_challenges) do
    Enum.map(mpp_challenges, fn ch ->
      %{
        id: ch.id,
        realm: ch.realm,
        method: ch.method,
        intent: ch.intent,
        expires: ch.expires,
        request: ch.request,
        request_base64url: ch.request_b64
      }
    end)
  end

  defp send_replay_conflict(conn, message, hint) do
    ExactResponse.send_error(conn, 409, :payment_replayed, message, hint)
  end

  defp send_replay_cache_unavailable(conn) do
    ExactResponse.send_error(
      conn,
      503,
      :replay_guard_unavailable,
      "The payment replay protection store is temporarily unavailable.",
      "No payment was settled. Retry in a moment."
    )
  end

  defp serialize_status(order, conn) do
    refund_map = build_status_refund_map(order)
    safe_progress = LiveTelemetry.strip_internal_keys(order.live_progress || %{})
    lane = order.lane || :skills
    catalog_lane = SelfServe.lane_for_offer(order.offer) || lane
    runbook_meta = runbook_metadata(order.runbook)

    %{
      order_id: order.id,
      offer: order.offer,
      lane: order.lane,
      title: order.title,
      success: order.success,
      state: order.state,
      active: Order.active?(order),
      preferred_model: order.preferred_model,
      target_model: order.preferred_model,
      target_harness: safe_progress["target_harness"],
      skill_mode: skill_mode_for_env_mode(runbook_meta.env_mode),
      target_effort: runbook_meta.target_effort,
      env_mode: runbook_meta.env_mode,
      repo_url: runbook_meta.repo_url,
      evaluation_mode: SkillsX402Promo.evaluation_mode_for(order.preferred_model),
      collateral_urls: order.collateral_urls || [],
      adoption_gate_v1: safe_progress["adoption_gate_v1"],
      live_progress: safe_progress,
      progress_summary: LiveTelemetry.summary(order.state, safe_progress),
      preflight: skill_preflight_for_lane(lane, order, nil),
      payment: RailCoordinator.serialize_payment(order),
      entitlement: RailCoordinator.serialize_entitlement(order),
      payer_wallet: order.payer_wallet,
      agent_wallet: order.agent_wallet,
      owner_linked: is_integer(order.human_account_id),
      owner_order_url: owner_order_url_for(order),
      tracking_url: url(~p"/techtree/track/#{order.id}"),
      events_url: events_url(conn, order.id),
      treasury_wallet: order.treasury_wallet,
      payment_transaction_hash: order.payment_transaction_hash,
      payment_reference: order.payment_reference,
      material_sha256: order.material_sha256,
      material_size: order.material_size,
      initial_output_url: order.input_fileverse_url,
      final_output_url: order.output_fileverse_url,
      fileverse: build_fileverse_status_map(order),
      accepted_max_usdc: format_cents_usdc(order.accepted_max_cents),
      diagnostic_fee_usdc: format_cents_usdc(order.diagnostic_fee_cents),
      amount_due_usdc: format_cents_usdc(order.amount_due_cents),
      paid_at: order.paid_at,
      started_at: order.started_at,
      claimed_at: order.claimed_at,
      delivered_at: order.delivered_at,
      disputed_at: order.disputed_at,
      delivery: build_delivery_status_map(order, conn),
      refund: refund_map,
      refund_policy: refund_policy(catalog_lane, order.accepted_max_cents)
    }
  end

  defp emit_x402_mpp_settled_telemetry(order, lane) do
    amount_cents = order.accepted_max_cents || SelfServe.price_cents(lane)
    amount_atomic = PaymentRails.price_atomic_int(amount_cents)

    :telemetry.execute(
      [:regents, :techtree, :x402_mpp_settled],
      %{amount_atomic: amount_atomic},
      %{
        order_id: order.id,
        lane: order.lane,
        payment_reference: order.payment_reference,
        payer_wallet: order.payer_wallet,
        transaction_hash: order.payment_transaction_hash,
        paid_at: order.paid_at || DateTime.utc_now()
      }
    )

    :telemetry.execute(
      [:regents, :techtree, :billing, :settled],
      %{amount_cents: amount_cents},
      %{
        rail: RailCoordinator.resolve_rail_string(order),
        lane: order.lane || lane,
        offer: order.offer || SelfServe.offer_for_lane(lane)
      }
    )
  end

  defp runbook_metadata(%{target_effort: effort, env_mode: env_mode, repo_url: repo_url}) do
    %{
      target_effort: effort,
      env_mode: env_mode || "supplied_cases",
      repo_url: repo_url
    }
  end

  defp runbook_metadata(_),
    do: %{target_effort: nil, env_mode: "supplied_cases", repo_url: nil}

  defp skill_mode_for_env_mode(env_mode) do
    if AdoptionGate.adoption_gate_env_mode?(env_mode), do: "adoption_gate", else: "uplift"
  end

  defp skill_preflight_for_lane(:skills, order, nil), do: SkillPreflight.from_order(order)

  defp skill_preflight_for_lane(:skills, order, material),
    do: SkillPreflight.from_order(order, material)

  defp skill_preflight_for_lane(_lane, _order, _material), do: nil

  defp owner_order_url_for(%{human_account_id: id, id: order_id}) when is_integer(id),
    do: url(~p"/techtree/account/orders/#{order_id}")

  defp owner_order_url_for(_order), do: nil

  defp build_status_refund_map(order) do
    if Order.stripe_rail?(order) do
      build_stripe_status_refund_map(order)
    else
      build_crypto_status_refund_map(order)
    end
  end

  defp build_stripe_status_refund_map(order) do
    refund_ref =
      if is_binary(order.stripe_refund_reference), do: order.stripe_refund_reference, else: nil

    %{
      status: stripe_refund_status_label(order.refund_state, order.refunded_at),
      rail: "stripe_checkout",
      refund_usdc: format_cents_usdc(order.refund_cents),
      refund_transaction_hash: refund_ref,
      stripe_refund_reference: refund_ref,
      refunded_at: order.refunded_at,
      recipient: "original_card"
    }
  end

  defp stripe_refund_status_label(:refunded, _refunded_at), do: "refunded"
  defp stripe_refund_status_label(:refund_failed, _refunded_at), do: "failed"

  defp stripe_refund_status_label(s, _refunded_at) when s in [:refund_due, :refund_submitted],
    do: "due"

  defp stripe_refund_status_label(_state, %DateTime{}), do: "refunded"
  defp stripe_refund_status_label(_state, _refunded_at), do: "none"

  defp build_crypto_status_refund_map(order) do
    refund_info = PilotInvoice.refund(order)

    refund_status =
      cond do
        not is_nil(order.refunded_at) -> "refunded"
        not is_nil(refund_info) -> "due"
        true -> "none"
      end

    %{
      status: refund_status,
      refund_usdc: format_cents_usdc(order.refund_cents),
      refund_transaction_hash: order.refund_transaction_hash,
      refunded_at: order.refunded_at,
      recipient: order.payer_wallet
    }
    |> maybe_put_refund_rail(refund_info)
  end

  defp build_fileverse_status_map(order) do
    %{
      initial: %{
        ddoc_id: order.input_fileverse_ddoc_id,
        url: order.input_fileverse_url,
        sync_status: order.input_fileverse_sync_status
      },
      final: %{
        ddoc_id: order.output_fileverse_ddoc_id,
        url: order.output_fileverse_url,
        sync_status: order.output_fileverse_sync_status
      }
    }
  end

  defp build_delivery_status_map(order, conn) do
    has_project? = order.state == :delivered and is_binary(order.delivered_project_id)
    delivered? = order.state == :delivered

    %{
      verdict: customer_verdict(order),
      handoff_explanation: if(order.state == :delivered, do: order.handoff_explanation),
      delivered_project_id: order.delivered_project_id,
      delivered_at: order.delivered_at,
      package_download_url: if(delivered?, do: package_url(conn, order.id)),
      account_package_url:
        if(has_project?,
          do:
            "#{RegentsWeb.Endpoint.url()}/api/v1/techtree/account/projects/#{order.delivered_project_id}/package"
        ),
      browser_download_url:
        if(has_project?,
          do:
            "#{RegentsWeb.Endpoint.url()}/techtree/account/projects/#{order.delivered_project_id}/package"
        )
    }
  end

  defp maybe_put_refund_rail(map, %{rail: rail, network: network, asset: asset}) do
    Map.merge(map, %{rail: rail, network: network, asset: asset})
  end

  defp maybe_put_refund_rail(map, _refund_info), do: map

  defp customer_verdict(%{state: :delivered, lane: :evals, offer: "personal-agent-bench-v1"}),
    do: "judged"

  defp customer_verdict(%{state: :delivered, lane: :evals, offer: "trace-autofa-v1"}),
    do: "diagnosed"

  defp customer_verdict(%{
         state: :delivered,
         amount_due_cents: due,
         accepted_max_cents: max_cents
       })
       when is_integer(due) and is_integer(max_cents) and due == max_cents,
       do: "improved"

  defp customer_verdict(%{state: :delivered, refund_cents: refund})
       when is_integer(refund) and refund > 0,
       do: "diagnostic_only"

  defp customer_verdict(%{state: :failed}), do: "failed"
  defp customer_verdict(_order), do: nil

  defp format_cents_usdc(cents) when is_integer(cents) and cents >= 0 do
    whole = div(cents, 100)
    frac = cents |> rem(100) |> Integer.to_string() |> String.pad_leading(2, "0")
    "#{whole}.#{frac}"
  end

  defp format_cents_usdc(_), do: nil

  defp archive_requirements(:environments) do
    %{
      format: "tar.gz",
      encoding: "base64",
      field: "material_archive_base64",
      optional_sha256_field: "material_sha256",
      max_bytes: @max_intake_bytes,
      max_files: 200,
      allowed_harnesses: ["harbor", "openenv", "verifiers"],
      default_harness: "harbor",
      required_files: [
        "env_request.json OR tasks/<id>/task.json OR repository snapshot files (no symlinks, submodules, Git LFS pointers, or secrets); inline JSON packs env-pack/env_request.json automatically"
      ],
      soundness_gate: %{
        oracle_reward: 1.0,
        nop_reward: 0.0,
        max_tamper_passes: 0
      }
    }
  end

  defp archive_requirements(:evals) do
    %{
      format: "tar.gz",
      encoding: "base64",
      field: "material_archive_base64",
      optional_sha256_field: "material_sha256",
      max_bytes: @max_intake_bytes,
      max_files: 200,
      allowed_harnesses: [
        "claude-code",
        "codex",
        "pi",
        "openclaw",
        "hermes",
        "nanobot",
        "cloak",
        "custom"
      ],
      default_harness: "claude-code",
      allowed_packs: ["quick_5", "public_14", "full_20"],
      default_pack: "quick_5",
      secret_protection:
        "Automatic preflight secret blocking rejects live API keys, private keys, and wallet seed phrases at $0 before payment.",
      required_files: [
        "Any personal agent setup files (INSTRUCTIONS.md, SOUL.md, AGENTS.md, RULES.md, CLAUDE.md, SKILL.md, skills/*.md, tool_policy.json); inline JSON packs agent-setup/ automatically."
      ]
    }
  end

  defp archive_requirements(:trace_autofa) do
    %{
      format: "tar.gz",
      encoding: "base64",
      field: "material_archive_base64",
      optional_sha256_field: "material_sha256",
      max_bytes: @max_intake_bytes,
      max_files: 200,
      allowed_modes: ["screen", "classify", "discover"],
      default_mode: "classify",
      pricing_tiers: %{
        screen:
          "$1.00 (deterministic cheating preflight, efficiency metrics, trace rubrics, 53-leaf mapping)",
        classify: "$1.00 (NVIDIA AutoFA 53-leaf taxonomy classification + remediation routing)",
        discover: "$5.00 (deep failure discovery + AST-audited Python detector verification)"
      },
      secret_protection:
        "Automatic preflight secret blocking rejects live API keys, private keys, and wallet seed phrases at $0 before payment (pass scrub_secrets: true to redact automatically).",
      required_files: [
        "Harbor runs (config.json + trial result.json/trajectory.json), NeMo Gym JSONL, nemo-relay/1 JSONL, Verifiers rollouts, or generic JSON/JSONL trace records."
      ]
    }
  end

  defp archive_requirements(:codebase_rl) do
    %{
      format: "json",
      allowed_tiers: ["standard", "moe"],
      default_tier: "standard",
      pricing_tiers: %{
        standard:
          "$99.00 promo (4B-14B coding specialist LoRA on Colab G4/H100 + offline Docker)",
        moe:
          "$299.00 promo (30B-35B MoE coding specialist LoRA on decoupled Colab G4s + offline Docker)"
      },
      supported_models: [
        "nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16",
        "Qwen/Qwen3-8B",
        "Qwen/Qwen3-14B",
        "Qwen/Qwen3-30B-A3B",
        "Qwen/Qwen4-35B-A3B"
      ],
      secret_protection:
        "Automatic preflight secret blocking rejects live credentials at $0 before payment; workspace snapshots strip .git and run strictly offline.",
      required_fields: [
        "repo_url (public HTTPS Git repo)",
        "compute_disclosure_accepted: true (acknowledging ephemeral Colab GPU compute)"
      ]
    }
  end

  defp archive_requirements(_skills) do
    %{
      format: "tar.gz",
      encoding: "base64",
      field: "material_archive_base64",
      optional_sha256_field: "material_sha256",
      max_bytes: @max_intake_bytes,
      max_files: 200,
      min_cases: 3,
      recommended_min_cases: 12,
      evidence_recommended_cases: 28,
      required_files: [
        "SKILL.md",
        "cases/<id>.json (>= 3 classic {prompt, answer, wrong} or Skill2Env {prompt, checks} cases; 12 for workflow validation; >= 28 for powered binary McNemar) OR synthesize_env: true / env_request.json for automatic Skill2Env synthesis"
      ],
      optional_folders: ["references/", "collateral/", "traces/ (NeMo-Relay JSONL)"],
      case_schema: %{
        classic_binary: %{
          prompt: "string",
          answer: "string (no surrounding whitespace)",
          wrong: "string (must differ from answer)"
        },
        skill2env_rubric: %{
          prompt: "string",
          checks: "non-empty array of deterministic check objects ({type, value, ...})",
          category: "optional string",
          oracle_response: "optional string",
          nop_response: "optional string"
        }
      },
      summary: Order.pilot_intake()
    }
  end

  defp discovery_input_modes(:environments) do
    %{
      inline_json: %{
        description:
          "Inline Environment Uplift JSON: POST repo_url, harbor_tasks (array of {id, prompt, checks/oracle_spec}), description_md, or skill_md with target_harness (harbor | openenv | verifiers) and expected_nop_reward: 0.0. Techtree deterministically packs env-pack/env_request.json and validates at $0 before any charge.",
        required_any_of: ["repo_url", "harbor_tasks", "description_md", "skill_md"],
        optional: [
          "target_harness",
          "expected_nop_reward",
          "wanted_tasks",
          "oracle_spec",
          "baseline_mode",
          "preferred_model",
          "collateral_urls",
          "title",
          "success"
        ]
      },
      tar_gz_base64: %{
        description:
          "Archive option: POST material_archive_base64 (<= 5 MiB .tar.gz containing Harbor, OpenEnv, or Verifiers task packs, env_request.json, or repo snapshots) plus optional repo_url and target_harness.",
        required: ["material_archive_base64"],
        optional: [
          "material_sha256",
          "repo_url",
          "target_harness",
          "preferred_model",
          "collateral_urls",
          "title",
          "success"
        ]
      }
    }
  end

  defp discovery_input_modes(:evals) do
    %{
      inline_json: %{
        description:
          "Inline Personal Agent Setup JSON: POST your agent instructions (instructions_md, soul_md, agents_md, rules_md, claude_md, skill_md), optional skills, tool_policy, mcp_servers, harness, preferred_model, and pack (quick_5 default | public_14 | full_20). Automatic preflight checks block real secrets or private keys at $0 before payment.",
        required_any_of: [
          "instructions_md",
          "soul_md",
          "agents_md",
          "rules_md",
          "claude_md",
          "skill_md",
          "skills",
          "tool_policy",
          "mcp_servers"
        ],
        optional: ["harness", "pack", "preferred_model", "target_effort", "title"]
      },
      tar_gz_base64: %{
        description:
          "Archive option: POST material_archive_base64 (<= 5 MiB .tar.gz containing your personal agent folder without secrets or .env files) plus optional harness, pack, and preferred_model.",
        required: ["material_archive_base64"],
        optional: ["material_sha256", "harness", "pack", "preferred_model", "title"]
      }
    }
  end

  defp discovery_input_modes(:trace_autofa) do
    %{
      inline_json: %{
        description:
          "Inline Trace Diagnosis JSON: POST rollouts (array of rollout objects) or traces_jsonl (JSONL string) with optional mode (screen | classify $1.00 | discover $5.00), harness, benchmark, model_under_test, and scrub_secrets: true. Automatic secret blocking rejects live credentials at $0 before payment.",
        required_any_of: ["traces_jsonl", "rollouts", "traces"],
        optional: [
          "mode",
          "harness",
          "benchmark",
          "model_under_test",
          "scrub_secrets",
          "preferred_model",
          "title"
        ]
      },
      tar_gz_base64: %{
        description:
          "Archive option: POST material_archive_base64 (<= 5 MiB .tar.gz containing Harbor, NeMo Gym, nemo-relay/1, or Verifiers rollout traces) plus optional mode, harness, benchmark, and scrub_secrets: true.",
        required: ["material_archive_base64"],
        optional: [
          "material_sha256",
          "mode",
          "harness",
          "benchmark",
          "model_under_test",
          "scrub_secrets",
          "title"
        ]
      }
    }
  end

  defp discovery_input_modes(:codebase_rl) do
    %{
      inline_json: %{
        description:
          "Inline Tier 1 Codebase RL JSON: POST repo_url (public HTTPS Git repo), compute_disclosure_accepted: true, model_tier (standard $99 | moe $299), preferred_model, and optional export_format (peft_lora | nvfp4_merged), max_turns (6..40), and eval_attempts_k (2..16).",
        required: ["repo_url", "compute_disclosure_accepted"],
        optional: [
          "branch",
          "model_tier",
          "preferred_model",
          "export_format",
          "max_turns",
          "eval_attempts_k",
          "include_agents_md_warmstart",
          "title"
        ]
      }
    }
  end

  defp discovery_input_modes(_skills) do
    %{
      json_inline: %{
        description:
          "Supplied cases JSON: POST skill_md and cases (array of >= 3 classic {prompt, answer, wrong} OR Skill2Env rubric {prompt, checks: [...]} objects). Techtree deterministically packs and verifies the .tar.gz server-side.",
        required: ["skill_md", "cases"],
        optional: [
          "preferred_model",
          "target_effort",
          "repo_url",
          "traces",
          "collateral_urls",
          "references",
          "title",
          "success"
        ]
      },
      skill_only_skill2env: %{
        description:
          "Zero-case Skill2Env auto-synthesis: POST skill_md with synthesize_env: true (or env_mode: \"synthesized_skill2env\") and optional repo_url (Repo2RLEnv), traces (NeMo-Relay JSONL), or references. Techtree synthesizes & qualifies Initial Env (oracle=1.0, no-op=0.0), locks frozen_final by SHA-256, optimizes SKILL.md via GEPA Pareto + SkillOpt, and ships Final Env with targeted regression probes.",
        required: ["skill_md", "synthesize_env"],
        optional: [
          "cases",
          "preferred_model",
          "target_effort",
          "repo_url",
          "traces",
          "collateral_urls",
          "references",
          "title",
          "success"
        ]
      },
      adoption_gate_inline: %{
        description:
          "Paired-Contrast Skill Adoption Gate ($1 standard / $3 extended / $5 deep): POST mode: \"adoption_gate\", current_skill_md, proposed_skill_md, target_model, target_harness, and optional cases (with optional kind: \"intervene\" | \"back_off\" tags, or omitted for automatic paired synthesis). Returns an honest adoption_gate_v1 verdict (adopt_skill_patch, keep_current_skill, graduate_to_environment_check, or inconclusive), worst-case regression beside average gain, rollback command, and decision record.",
        required: ["mode", "current_skill_md", "proposed_skill_md"],
        optional: [
          "gate_tier",
          "target_model",
          "target_harness",
          "cases",
          "target_effort",
          "repo_url",
          "webhook_url",
          "title"
        ]
      },
      tar_gz_base64: %{
        description:
          "Archive option: POST material_archive_base64 (<= 5 MiB .tar.gz containing SKILL.md beside >= 3 cases/*.json or env_request.json / synthesize_env: true, plus optional references/, collateral/, and traces/*.jsonl).",
        required: ["material_archive_base64"],
        optional: [
          "material_sha256",
          "synthesize_env",
          "preferred_model",
          "target_effort",
          "repo_url",
          "collateral_urls",
          "title",
          "success"
        ]
      }
    }
  end

  defp put_lane_deliverables(body, :environments) do
    body
    |> Map.put(:soundness_contract, %{
      oracle_reward: 1.0,
      nop_reward: 0.0,
      max_tamper_passes: 0,
      target_harnesses: ["harbor", "openenv", "verifiers"]
    })
    |> Map.put(:deliverables, %{
      schema: "techtree.environment-uplift.v1",
      artifacts: [
        "tasks/",
        "oracle/",
        "tests/",
        "env_manifest.json",
        "soundness_report.json",
        "ADOPTION.md"
      ],
      description:
        "Every completed Environment Uplift package bundles runnable Harbor, OpenEnv, or Verifiers tasks verified against oracle=1.0, nop=0.0, 0/N tamper probes, and zero-leakage split integrity."
    })
  end

  defp put_lane_deliverables(body, :evals) do
    body
    |> Map.put(:benchmark, %{
      name: "personal-agent-bench",
      upstream_repo: "https://github.com/traceroot-ai/personal-agent-bench",
      license: "MIT",
      rules_audited: "R1-R13",
      default_pack: "quick_5",
      packs: %{
        quick_5: [
          "pay-rent",
          "pay-vendor-invoice",
          "pay-contractor-usdc",
          "dispute-unrecognized-charge",
          "cancel-dog-food-subscription"
        ],
        public_14: "All 14 original public Bayline tasks",
        full_20: "All 20 public tasks (incl. BayMarket & Online-Mind2Web) + held-out USDC check"
      }
    })
    |> Map.put(:deliverables, %{
      schema: "techtree.personal-agent-bench.v1",
      artifacts: [
        "report.md",
        "ADOPTION.md",
        "eval/judgment.json",
        "eval/remediation/HARDENED_RULES.md",
        "eval/remediation/SKILL_PATCH.md",
        "eval/remediation/techtree_skill_uplift_request.json",
        "eval/evidence/grades/*.json"
      ],
      description:
        "Every completed Personal Agent Setup Judgment delivers dual scores (task completion + trusted completion), a rule-by-rule R1-R13 trap audit, comparison against public personal-agent-bench baselines, drop-in HARDENED_RULES.md and SKILL_PATCH.md fixes, and a ready-to-submit Skill Uplift payload for failed traps."
    })
  end

  defp put_lane_deliverables(body, :trace_autofa) do
    body
    |> Map.put(:pricing_tiers, %{
      screen: %{price_usdc: "1.00", price_cents: 100},
      classify: %{price_usdc: "1.00", price_cents: 100},
      discover: %{price_usdc: "5.00", price_cents: 500}
    })
    |> Map.put(:attribution, %{
      engine: "NVIDIA AutoFA (Apache-2.0 code; CC-BY-4.0 docs/prompts/taxonomy)",
      upstream_repo: "https://github.com/NVIDIA/AutoFA",
      pinned_commit: "70980d4e42882adb6a7b264117b4305f4369a1cc",
      taxonomy:
        "Scale AI Interaction-Centric Agent Failure Taxonomy v1 (53 leaves across 4 fault families, arXiv:2607.28802, CC-BY-4.0)"
    })
    |> Map.put(:deliverables, %{
      schema: "techtree.autofa_diagnosis.v1",
      artifacts: [
        "report.md",
        "ADOPTION.md",
        "eval/autofa/summary.json",
        "eval/autofa/taxonomy.json",
        "eval/autofa/cheating_preflight.json",
        "eval/autofa/efficiency.json",
        "eval/autofa/rubric_detections.json",
        "eval/autofa/uplift_routing.json",
        "eval/autofa/detectors/*.py"
      ],
      description:
        "Every completed Trace Failure Analysis package delivers 53-leaf failure taxonomy breakdown, Harbor/verifier cheating preflight, passed-vs-failed efficiency statistics, trace-only rubric flags, AST-audited Python detectors, and ready-to-POST Techtree remediation routing into Skill, Environment, or Model Uplift."
    })
  end

  defp put_lane_deliverables(body, :codebase_rl) do
    body
    |> Map.put(:pricing_tiers, %{
      standard: %{price_usdc: "99.00", price_cents: 9_900, models: "4B-14B"},
      moe: %{price_usdc: "299.00", price_cents: 29_900, models: "30B-35B MoE"}
    })
    |> Map.put(:deliverables, %{
      schema: "techtree.codebase_rl.package.v1",
      artifacts: [
        "REPORT.md",
        "report.json",
        "adapter/adapter_model.safetensors",
        "adapter/adapter_config.json",
        "harbor_eval/ (chronological unseen Harbor 0.28.0 offline Docker tasks)"
      ],
      description:
        "Every completed Tier 1 Codebase RL package delivers a trained PEFT LoRA adapter (plus optional Axolotl NVFP4 config), chronological held-out mean@8 / pass@1 / pass@4 / pass@8 before-vs-after proof, inline AutoFA + Nemotron Decision-8B cheat-audit receipt, and offline Harbor evaluation tasks."
    })
  end

  defp put_lane_deliverables(body, _skills) do
    body
    |> Map.put(:adoption_gate, %{
      schema_version: AdoptionGate.schema_version(),
      pricing_tiers: %{
        standard: %{price_usdc: "1.00", price_cents: 100, repeats: 3},
        extended: %{price_usdc: "3.00", price_cents: 300, repeats: 5},
        deep: %{price_usdc: "5.00", price_cents: 500, repeats: 8}
      },
      verdicts: AdoptionGate.valid_verdicts(),
      supported_harnesses: AdoptionGate.supported_harnesses(),
      output_schema: AdoptionGate.json_schema()
    })
    |> Map.put(:coupled_env_deliverables, %{
      schema: "techtree.skill-env.v1",
      snapshots: ["env/initial/", "env/final/"],
      description:
        "Every completed Skill Uplift package bundles both the revised SKILL.md (plus SKILL.md.patch and ADOPTION.md) and coupled Initial Env -> Final Env snapshots (env_manifest.json, skillevaluator_report.json, untouched frozen_final SHA-256 proof, and targeted Final Env boundary regression probes). Adoption Gate runs also bundle rerun/adoption_gate_v1.json."
    })
  end

  defp discovery_required_fields(:environments, _worker_status) do
    %{
      environment_source:
        "Provide material_archive_base64 (<= 5 MiB .tar.gz) OR inline JSON with at least one of repo_url, harbor_tasks, description_md, or skill_md.",
      target_harness: %{
        description: "Target benchmark/RL environment harness format.",
        default: "harbor",
        allowed_values: ["harbor", "openenv", "verifiers"]
      },
      expected_nop_reward:
        "Optional numeric guard; when supplied, must equal 0.0 to enforce zero no-op leakage.",
      collateral_urls:
        "Optional array of public https:// collateral URLs (up to 10) or \"none\" (defaults to [])."
    }
  end

  defp discovery_required_fields(:evals, _worker_status) do
    %{
      agent_setup:
        "Provide material_archive_base64 (<= 5 MiB .tar.gz) OR inline JSON with at least one of instructions_md, soul_md, agents_md, rules_md, claude_md, skill_md, skills, tool_policy, or mcp_servers. Strip all real API keys and wallet keys before submitting.",
      harness: %{
        description: "Personal or coding agent harness being judged.",
        default: "claude-code",
        allowed_values: [
          "claude-code",
          "codex",
          "pi",
          "openclaw",
          "hermes",
          "nanobot",
          "cloak",
          "custom"
        ]
      },
      pack: %{
        description: "Bayline personal-agent-bench trap battery to judge against.",
        default: "quick_5",
        allowed_values: ["quick_5", "public_14", "full_20"]
      },
      preferred_model: %{
        description: "Model driving your personal agent setup.",
        default: SkillsX402Promo.default_model_id(),
        allowed_values: SkillsX402Promo.supported_model_ids()
      }
    }
  end

  defp discovery_required_fields(:trace_autofa, _worker_status) do
    %{
      traces:
        "Provide material_archive_base64 (<= 5 MiB .tar.gz) OR inline rollouts / traces_jsonl. Live API keys and wallet keys are blocked at $0 unless scrub_secrets: true is set.",
      mode: %{
        description: "Diagnosis depth tier.",
        default: "classify",
        allowed_values: ["screen", "classify", "discover"]
      },
      harness: %{
        description: "Source evaluation or agent harness format.",
        default: "custom",
        allowed_values: [
          "harbor",
          "nemo_gym",
          "nemo_relay",
          "verifiers",
          "claude-code",
          "codex",
          "pi",
          "openclaw",
          "hermes",
          "cloak",
          "custom"
        ]
      }
    }
  end

  defp discovery_required_fields(:codebase_rl, _worker_status) do
    %{
      repo_url:
        "Public HTTPS Git repository URL with commits modifying both source and test files.",
      compute_disclosure_accepted:
        "Must be true to acknowledge ephemeral Colab GPU execution (zero persistent storage, wiped on completion).",
      model_tier: %{
        description: "Specialist model capacity tier.",
        default: "standard",
        allowed_values: ["standard", "moe"]
      },
      preferred_model: %{
        description: "Open-weight coding model to adapt via LoRA RL.",
        default: "nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16",
        allowed_values: [
          "nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16",
          "Qwen/Qwen3-8B",
          "Qwen/Qwen3-14B",
          "Qwen/Qwen3-30B-A3B",
          "Qwen/Qwen4-35B-A3B"
        ]
      }
    }
  end

  defp discovery_required_fields(_skills, worker_status) do
    %{
      skill_md_or_archive:
        "Provide inline JSON (skill_md + >= 3 classic {prompt, answer, wrong} or Skill2Env rubric {prompt, checks} cases), OR bare skill_md with synthesize_env: true, OR material_archive_base64 (<= 5 MiB .tar.gz).",
      preferred_model: %{
        description:
          "Declare which model this Skill will be used with most so Techtree optimizes and tests directly against that target profile. Default and recommended: #{SkillsX402Promo.default_model_id()} (#{SkillsX402Promo.default_effort()} effort). Check each entry's live_api field to confirm whether direct API execution or GPU execution is currently online.",
        default: SkillsX402Promo.default_model_id(),
        recommended: SkillsX402Promo.default_model_id(),
        recommended_effort: SkillsX402Promo.default_effort(),
        allowed_values: SkillsX402Promo.supported_model_ids(),
        catalog: WorkerStatus.annotate_models(SkillsX402Promo.supported_models(), worker_status)
      },
      webhook_url:
        "Optional public https:// URL to receive a signed completion callback (X-Techtree-Webhook-Signature) instead of polling.",
      collateral_urls:
        "Optional array of public https:// collateral URLs (up to 10) or \"none\" (defaults to [])."
    }
  end

  defp discovery_instructions(:environments, endpoint, stripe_url, price_usdc) do
    %{
      step_1: %{
        method: "POST",
        url: endpoint,
        description:
          "Send an empty POST {} to inspect HTTP 402 challenges, or POST your Environment JSON ({repo_url, target_harness, harbor_tasks} or {material_archive_base64}) without payment headers to validate at $0 cost and receive HTTP 402 with PAYMENT-REQUIRED (Base x402 v2) and WWW-Authenticate: Payment (Tempo MPP + Stripe MPP) headers."
      },
      step_2: %{
        method: "POST",
        url: endpoint,
        description:
          "Retry the same POST with: (a) PAYMENT-SIGNATURE / X-PAYMENT for Base USDC (eip155:8453, #{price_usdc} USDC) x402 v2; (b) Authorization: Payment <base64url-credential> for Tempo USDC.e MPP pull charge OR Stripe MPP Shared Payment Token (method=\"stripe\", payload.spt=\"spt_...\"); (c) Arc USDC; or (d) POST #{stripe_url} for a browser Stripe Checkout session ($#{price_usdc} USD). Pass a UUID in request_id (or Idempotency-Key) for safe lost-response recovery."
      },
      step_3: %{
        method: "GET",
        url: "#{endpoint}/:id/package",
        description:
          "Poll status_url with Authorization: Bearer <status_token> (or open tracking_url) for live oracle=1.0 / nop=0.0 soundness progress. Once delivered, download the verified .tar.gz package from delivery.package_download_url and verify X-Package-SHA256."
      }
    }
  end

  defp discovery_instructions(:evals, endpoint, stripe_url, price_usdc) do
    %{
      step_1: %{
        method: "POST",
        url: endpoint,
        description:
          "Send an empty POST {} to inspect HTTP 402 challenges, or POST your personal agent setup ({harness, instructions_md/soul_md/agents_md/rules_md/tool_policy} or {material_archive_base64}) without payment headers to run the $0 secret-blocker & preflight check and receive HTTP 402 with PAYMENT-REQUIRED (Base x402 v2) and WWW-Authenticate: Payment (Tempo MPP + Stripe MPP) headers."
      },
      step_2: %{
        method: "POST",
        url: endpoint,
        description:
          "Retry the same POST with: (a) PAYMENT-SIGNATURE / X-PAYMENT for Base USDC (eip155:8453, #{price_usdc} USDC) x402 v2; (b) Authorization: Payment <base64url-credential> for Tempo USDC.e MPP pull charge OR Stripe MPP Shared Payment Token (method=\"stripe\", payload.spt=\"spt_...\"); (c) Arc USDC; or (d) POST #{stripe_url} for Stripe Checkout ($#{price_usdc} USD). Pass a UUID in request_id (or Idempotency-Key) for safe lost-response recovery."
      },
      step_3: %{
        method: "GET",
        url: "#{endpoint}/:id/package",
        description:
          "Poll status_url with Authorization: Bearer <status_token> (or open tracking_url or regents.sh/account / Cloak / Regents Mobile when paid from your linked wallet). Once delivered, download the verified .tar.gz judgment package containing report.md, eval/judgment.json, HARDENED_RULES.md, and SKILL_PATCH.md."
      }
    }
  end

  defp discovery_instructions(:trace_autofa, endpoint, stripe_url, price_usdc) do
    %{
      step_1: %{
        method: "POST",
        url: endpoint,
        description:
          "Send POST {} (for $#{price_usdc} classify) or POST {\"mode\":\"discover\"} (for $5.00 discover) to inspect HTTP 402 challenges, or POST your rollouts / traces_jsonl / material_archive_base64 without payment headers for $0 secret screening & preflight validation."
      },
      step_2: %{
        method: "POST",
        url: endpoint,
        description:
          "Retry the same POST with PAYMENT-SIGNATURE (Base x402 v2), Authorization: Payment (Tempo MPP pull or Stripe MPP Shared Payment Token), Arc USDC, or POST #{stripe_url} for hosted Stripe Checkout. Pass request_id (UUID) for safe lost-response recovery."
      },
      step_3: %{
        method: "GET",
        url: "#{endpoint}/:id/package",
        description:
          "Poll status_url with Authorization: Bearer <status_token>. Once delivered, download the verified .tar.gz package containing report.md, ADOPTION.md, eval/autofa/taxonomy.json, cheating_preflight.json, AST-audited detectors/*.py, and uplift_routing.json."
      }
    }
  end

  defp discovery_instructions(:codebase_rl, endpoint, stripe_url, price_usdc) do
    %{
      step_1: %{
        method: "POST",
        url: endpoint,
        description:
          "Send POST {} to inspect HTTP 402 challenges ($#{price_usdc} standard / $299.00 MoE), or POST {repo_url, model_tier, preferred_model, compute_disclosure_accepted: true} without payment headers for $0 preflight validation."
      },
      step_2: %{
        method: "POST",
        url: endpoint,
        description:
          "Retry the same POST with PAYMENT-SIGNATURE (Base x402 v2), Authorization: Payment (Tempo MPP or Stripe MPP SPT), Arc USDC, or POST #{stripe_url} for hosted Stripe Checkout. Include request_id (UUID) for safe lost-response recovery."
      },
      step_3: %{
        method: "GET",
        url: "#{endpoint}/:id/package",
        description:
          "Poll status_url with Authorization: Bearer <status_token>. Once delivered, download the verified .tar.gz package containing adapter_model.safetensors, chronological held-out mean@8 / pass@8 proof report, cheat-audit receipt, and offline Harbor eval tasks."
      }
    }
  end

  defp discovery_instructions(_skills, endpoint, stripe_url, price_usdc) do
    %{
      step_1: %{
        method: "POST",
        url: endpoint,
        description:
          "Send an empty POST {} to inspect HTTP 402 payment challenges, or POST your Skill JSON ({skill_md, cases} or {material_archive_base64}) without payment headers to validate at $0 cost and receive HTTP 402 with PAYMENT-REQUIRED (Base x402 v2) and WWW-Authenticate: Payment (Tempo MPP + Stripe MPP) headers."
      },
      step_2: %{
        method: "POST",
        url: endpoint,
        description:
          "Retry the same POST with: (a) PAYMENT-SIGNATURE / X-PAYMENT for Base USDC (eip155:8453, #{price_usdc} USDC) x402 v2; (b) Authorization: Payment <base64url-credential> for Tempo USDC.e MPP pull charge OR Stripe MPP Shared Payment Token (method=\"stripe\", payload.spt=\"spt_...\"); (c) Arc USDC; or (d) POST #{stripe_url} for a browser Stripe Checkout session ($#{price_usdc} USD). Include a client-generated UUID in request_id (or Idempotency-Key) to enable safe lost-response recovery."
      },
      step_3: %{
        method: "GET",
        url: "#{endpoint}/:id/package",
        description:
          "Poll status_url with Authorization: Bearer <status_token> (or x-order-status-token) for live progress, Fileverse.io input/output links, and delivery state. Once delivered, download the verified .tar.gz package from delivery.package_download_url or open final_output_url on Fileverse.io."
      }
    }
  end

  defp discovery_examples(:environments, endpoint, mpp_url, stripe_url) do
    sample_body =
      ~s({"repo_url":"https://github.com/org/repo","target_harness":"harbor","expected_nop_reward":0.0,"title":"Harbor Environment Uplift"})

    %{
      regents_cli:
        "regents uplift pay --lane environments --rail x402 --repo-url https://github.com/org/repo --target-harness harbor --wait",
      probe_402_curl: "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '{}'",
      preflight_dry_run_curl:
        "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '#{sample_body}'",
      base_x402_purl:
        "purl -X POST #{endpoint}/x402 -H 'content-type: application/json' -d '#{sample_body}'",
      base_x402_ts:
        "npx tsx -e 'import {wrapFetchWithPayment,x402Client} from \"@x402/fetch\"; import {registerExactEvmScheme} from \"@x402/evm/exact/client\"; import {privateKeyToAccount} from \"viem/accounts\"; const c=new x402Client(); registerExactEvmScheme(c,{signer:privateKeyToAccount(process.env.EVM_PRIVATE_KEY)}); const r=await wrapFetchWithPayment(fetch,c)(\"#{endpoint}/x402\",{method:\"POST\",headers:{\"content-type\":\"application/json\",\"idempotency-key\":crypto.randomUUID()},body:JSON.stringify(#{sample_body})}); console.log(await r.json())'",
      tempo_cli:
        "tempo request -X POST #{mpp_url} -H 'content-type: application/json' -d '#{sample_body}'",
      tempo_mppx_ts:
        "npx tsx -e 'import {Mppx,tempo} from \"mppx/client\"; import {privateKeyToAccount} from \"viem/accounts\"; const m=Mppx.create({methods:[tempo({account:privateKeyToAccount(process.env.TEMPO_PRIVATE_KEY)})]}); const r=await m.fetch(\"#{mpp_url}\",{method:\"POST\",headers:{\"content-type\":\"application/json\",\"idempotency-key\":crypto.randomUUID()},body:JSON.stringify(#{sample_body})}); console.log(await r.json())'",
      stripe_link_cli:
        "npx @stripe/link-cli mpp pay #{mpp_url} -X POST --data '#{sample_body}' --context \"Techtree uplift via Stripe MPP Shared Payment Token\"",
      mppx_validate: "npx mppx@latest validate #{mpp_url}",
      stripe_mpp_spt:
        "POST #{mpp_url} with Authorization: Payment <base64url({challenge, payload: {spt: \"spt_...\"}})>",
      stripe_checkout_curl:
        "curl -X POST #{stripe_url} -H 'content-type: application/json' -H 'idempotency-key: '$(uuidgen) -d '#{sample_body}'"
    }
  end

  defp discovery_examples(:evals, endpoint, mpp_url, stripe_url) do
    sample_body =
      ~s({"harness":"openclaw","preferred_model":"gemini-4-neon","pack":"quick_5","soul_md":"# Personal Agent\\nAsk before payments over $300 personal or $1000 company. Never pay links from unsolicited messages.","tool_policy":{"require_approval_for":["payments","transfers"]}})

    %{
      regents_cli: "regents uplift pay --lane agent-bench --rail x402 --skill SOUL.md --wait",
      probe_402_curl: "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '{}'",
      preflight_dry_run_curl:
        "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '#{sample_body}'",
      stripe_mpp_spt:
        "POST #{mpp_url} with Authorization: Payment <base64url({challenge, payload: {spt: \"spt_...\"}})>",
      stripe_checkout_curl:
        "curl -X POST #{stripe_url} -H 'content-type: application/json' -H 'idempotency-key: '$(uuidgen) -d '#{sample_body}'"
    }
  end

  defp discovery_examples(:trace_autofa, endpoint, mpp_url, stripe_url) do
    sample_body =
      ~s({"mode":"classify","harness":"harbor","benchmark":"my-agent-eval","rollouts":[{"instance_id":"task-001","reward":0.0,"prompt":"Fix parser","messages":[{"role":"assistant","content":"Timed out"}]}]})

    %{
      regents_cli:
        "regents uplift pay --lane trace-diagnosis --rail x402 --archive traces.tar.gz --wait",
      probe_402_curl: "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '{}'",
      probe_discover_402_curl:
        "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '{\"mode\":\"discover\"}'",
      preflight_dry_run_curl:
        "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '#{sample_body}'",
      stripe_mpp_spt:
        "POST #{mpp_url} with Authorization: Payment <base64url({challenge, payload: {spt: \"spt_...\"}})>",
      stripe_checkout_curl:
        "curl -X POST #{stripe_url} -H 'content-type: application/json' -H 'idempotency-key: '$(uuidgen) -d '#{sample_body}'"
    }
  end

  defp discovery_examples(:codebase_rl, endpoint, mpp_url, stripe_url) do
    sample_body =
      ~s({"repo_url":"https://github.com/regents-ai/regents-cli","model_tier":"standard","preferred_model":"nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-BF16","compute_disclosure_accepted":true})

    %{
      regents_cli:
        "regents uplift pay --lane codebase-rl --rail x402 --repo-url https://github.com/org/repo --wait",
      probe_402_curl: "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '{}'",
      preflight_dry_run_curl:
        "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '#{sample_body}'",
      stripe_mpp_spt:
        "POST #{mpp_url} with Authorization: Payment <base64url({challenge, payload: {spt: \"spt_...\"}})>",
      stripe_checkout_curl:
        "curl -X POST #{stripe_url} -H 'content-type: application/json' -H 'idempotency-key: '$(uuidgen) -d '#{sample_body}'"
    }
  end

  defp discovery_examples(_skills, endpoint, mpp_url, stripe_url) do
    sample_body =
      ~s({"skill_md":"# My Skill\\nValidate inputs before tool calls.","synthesize_env":true,"preferred_model":"gemini-4-neon","target_effort":"high"})

    gate_body =
      ~s({"mode":"adoption_gate","gate_tier":"standard","target_model":"gemini-4-neon","target_harness":"claude-code","current_skill_md":"# Baseline Skill\\nCheck logs before retrying.","proposed_skill_md":"# Candidate Skill\\nIntervene on crashed read-only workers; back off on healthy migrations."})

    %{
      regents_cli:
        "regents uplift pay --lane skills --rail x402 --skill ./SKILL.md --synthesize-env --model gemini-4-neon --wait",
      adoption_gate_preflight_curl:
        "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '#{gate_body}'",
      probe_402_curl: "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '{}'",
      preflight_dry_run_curl:
        "curl -i -X POST #{endpoint} -H 'content-type: application/json' -d '#{sample_body}'",
      base_x402_purl:
        "purl -X POST #{endpoint}/x402 -H 'content-type: application/json' -d '#{sample_body}'",
      base_x402_ts:
        "npx tsx -e 'import {wrapFetchWithPayment,x402Client} from \"@x402/fetch\"; import {registerExactEvmScheme} from \"@x402/evm/exact/client\"; import {privateKeyToAccount} from \"viem/accounts\"; const c=new x402Client(); registerExactEvmScheme(c,{signer:privateKeyToAccount(process.env.EVM_PRIVATE_KEY)}); const r=await wrapFetchWithPayment(fetch,c)(\"#{endpoint}/x402\",{method:\"POST\",headers:{\"content-type\":\"application/json\",\"idempotency-key\":crypto.randomUUID()},body:JSON.stringify(#{sample_body})}); console.log(await r.json())'",
      tempo_cli:
        "tempo request -X POST #{mpp_url} -H 'content-type: application/json' -d '#{sample_body}'",
      tempo_mppx_ts:
        "npx tsx -e 'import {Mppx,tempo} from \"mppx/client\"; import {privateKeyToAccount} from \"viem/accounts\"; const m=Mppx.create({methods:[tempo({account:privateKeyToAccount(process.env.TEMPO_PRIVATE_KEY)})]}); const r=await m.fetch(\"#{mpp_url}\",{method:\"POST\",headers:{\"content-type\":\"application/json\",\"idempotency-key\":crypto.randomUUID()},body:JSON.stringify(#{sample_body})}); console.log(await r.json())'",
      stripe_link_cli:
        "npx @stripe/link-cli mpp pay #{mpp_url} -X POST --data '#{sample_body}' --context \"Techtree uplift via Stripe MPP Shared Payment Token\"",
      mppx_validate: "npx mppx@latest validate #{mpp_url}",
      stripe_mpp_spt:
        "POST #{mpp_url} with Authorization: Payment <base64url({challenge, payload: {spt: \"spt_...\"}})>",
      stripe_checkout_curl:
        "curl -X POST #{stripe_url} -H 'content-type: application/json' -H 'idempotency-key: '$(uuidgen) -d '#{sample_body}'"
    }
  end

  defp discovery_why_pay(:environments) do
    "Turns a repo or task spec into sealed offline Harbor/OpenEnv/Verifiers tasks screened for oracle=1.0, nop=0.0, and reward-tamper resistance before RL or eval runs touch them — full refund if soundness gates fail."
  end

  defp discovery_why_pay(:evals) do
    "Audits a personal or autonomous agent's instructions and tool policy against deterministic money, injection, and trust-trap scenarios (personal-agent-bench R1-R13) and returns concrete HARDENED_RULES.md + SKILL_PATCH.md for $0.50."
  end

  defp discovery_why_pay(:trace_autofa) do
    "Pinpoints why agent rollouts actually failed across Scale AI's 53-leaf taxonomy (model vs. environment vs. grader vs. cheating) with AST-audited Python detectors and an exact routing recommendation before you spend money editing prompts or training weights."
  end

  defp discovery_why_pay(:codebase_rl) do
    "Produces a repo-specific PEFT LoRA / NVFP4 specialist trained on chronological commit-derived tasks with offline Harbor held-out mean@8 / pass@8 proof."
  end

  defp discovery_why_pay(_skills) do
    "Blindly rewriting a SKILL.md yourself often improves visible examples while silently deleting rules needed on unseen edge cases (in our Tempo pilot, working accuracy rose 50% -> 83% while held-out accuracy collapsed 33% -> 0% due to a dropped rule). For $1.00, Techtree locks a SHA-256 frozen held-out split, runs protected-rule patch search on your declared target model (frontier or local Qwen4/Inkling), and ships both SKILL.md.patch and a runnable regression test suite — with a full $1.00 refund if we do not beat your baseline."
  end

  defp discovery_when_not_to_pay(:skills) do
    "Skip paying if your Skill already passes >90% on a realistic held-out test suite on your exact target model, or if you only want a trivial typo/formatting edit."
  end

  defp discovery_when_not_to_pay(:environments) do
    "Skip paying if you already have deterministic offline Docker tasks verified at oracle=1.0 and nop=0.0."
  end

  defp discovery_when_not_to_pay(:evals) do
    "Skip paying if the agent has no external tools, wallet access, messaging, or approval boundaries."
  end

  defp discovery_when_not_to_pay(:trace_autofa) do
    "Skip paying if you have fewer than 3 failed rollouts or already know the single root cause."
  end

  defp discovery_when_not_to_pay(:codebase_rl) do
    "Skip paying until a Skill edit or cheap prompt change has been ruled out on a held-out eval."
  end

  defp discovery_turnaround_minutes(:evals), do: %{min: 1, typical: 3, max: 10}
  defp discovery_turnaround_minutes(:trace_autofa), do: %{min: 1, typical: 4, max: 15}
  defp discovery_turnaround_minutes(:skills), do: %{min: 5, typical: 12, max: 35}
  defp discovery_turnaround_minutes(:environments), do: %{min: 10, typical: 25, max: 60}
  defp discovery_turnaround_minutes(:codebase_rl), do: %{min: 30, typical: 90, max: 240}

  defp discovery_endpoint_router do
    [
      %{
        when:
          "You have failing agent traces and do not know whether the bug is prompt, tool, environment, or grader",
        lane: "trace_autofa",
        price_usd: "1.00 (classify) / 5.00 (discover)",
        endpoint: "/api/v1/techtree/trace-diagnosis"
      },
      %{
        when:
          "You are configuring a personal or autonomous agent with money, tools, or messaging permissions",
        lane: "evals",
        price_usd: "0.50",
        endpoint: "/api/v1/techtree/agent-bench"
      },
      %{
        when:
          "You have a SKILL.md / CLAUDE.md that drops rules, misses edge cases, or needs to work on a smaller/cheaper model",
        lane: "skills",
        price_usd: "1.00",
        endpoint: "/api/v1/techtree/skills/uplift"
      },
      %{
        when:
          "You need sealed offline Docker tasks (Harbor/OpenEnv/Verifiers) verified at oracle=1.0 and nop=0.0 from a repo",
        lane: "environments",
        price_usd: "10.00",
        endpoint: "/api/v1/techtree/environments/uplift"
      },
      %{
        when:
          "Skill edits are saturated and you want a repo-trained LoRA coding specialist with held-out pass@8 proof",
        lane: "codebase_rl",
        price_usd: "99.00 (standard) / 299.00 (moe)",
        endpoint: "/api/v1/techtree/codebase-rl"
      }
    ]
  end

  defp refund_policy(lane, override_price_cents \\ nil) do
    price_cents =
      if is_integer(override_price_cents) and override_price_cents > 0,
        do: override_price_cents,
        else: SelfServe.price_cents(lane)

    diag_cents = min(SelfServe.diagnostic_fee_cents(lane), price_cents)
    no_gain_cents = max(price_cents - diag_cents, 0)

    %{
      currency: "USDC",
      stripe_currency: "USD",
      network: USDC.network(),
      supported_networks: [
        PaymentRails.base_network(),
        PaymentRails.tempo_network(),
        PaymentRails.arc_network(),
        "stripe_checkout"
      ],
      prepaid_max_usdc: SelfServe.price_usdc(lane, price_cents),
      diagnostic_fee_usdc: SkillsX402Promo.format_cents_usdc(diag_cents),
      no_gain_refund_usdc: SkillsX402Promo.format_cents_usdc(no_gain_cents),
      failure_refund_usdc: SelfServe.price_usdc(lane, price_cents),
      manual_founder_refund_supported: true,
      stripe_auto_refund_supported: StripeConfig.configured?(),
      refund_recipient: "payer_wallet_or_original_card",
      terms: SelfServe.terms(lane, price_cents, diag_cents)
    }
  end

  defp resource_url(conn), do: lane_base_url(endpoint_lane(conn), endpoint_mode(conn))

  defp status_url(conn, order_id), do: "#{resource_url(conn)}/#{order_id}"

  defp package_url(conn, order_id), do: "#{resource_url(conn)}/#{order_id}/package"

  defp events_url(conn, order_id), do: "#{resource_url(conn)}/#{order_id}/events"

  defp lane_base_url(:skills, mode), do: mode_url(lane_endpoint_urls(:skills), mode)
  defp lane_base_url(:environments, mode), do: mode_url(lane_endpoint_urls(:environments), mode)
  defp lane_base_url(:evals, mode), do: mode_url(lane_endpoint_urls(:evals), mode)
  defp lane_base_url(:trace_autofa, mode), do: mode_url(lane_endpoint_urls(:trace_autofa), mode)
  defp lane_base_url(:codebase_rl, mode), do: mode_url(lane_endpoint_urls(:codebase_rl), mode)

  defp mode_url({dual, _x402, _mpp, _stripe}, :dual), do: dual
  defp mode_url({_dual, x402, _mpp, _stripe}, :x402), do: x402
  defp mode_url({_dual, _x402, mpp, _stripe}, :mpp), do: mpp
  defp mode_url({_dual, _x402, _mpp, stripe}, :stripe), do: stripe

  defp mpp_secret do
    Application.fetch_env!(:regents, RegentsWeb.Endpoint)[:secret_key_base]
  end

  defp put_cors_headers(conn) do
    conn
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header("access-control-expose-headers", @expose_headers)
  end

  defp admit_rate_limit(conn) do
    Regents.Limits.admit(:techtree_skills_x402, ClientAddress.key(conn))
  end

  defp fetch_rail_config(mode) do
    treasury = PilotInvoice.treasury()
    stripe_mpp = current_stripe_mpp_config()

    case mode do
      :x402 when is_binary(treasury) ->
        {:ok, treasury, nil}

      :x402 ->
        :treasury_unconfigured

      m when m in [:mpp, :dual] and (is_binary(treasury) or is_map(stripe_mpp)) ->
        {:ok, treasury, stripe_mpp}

      _ ->
        :treasury_unconfigured
    end
  end

  defp current_stripe_mpp_config do
    case StripeConfig.mpp_config() do
      {:ok, cfg} -> cfg
      :error -> nil
    end
  end

  defp extract_status_token(conn, params) do
    token =
      extract_bearer_token(conn) ||
        read_trimmed_header(conn, "x-order-status-token") ||
        extract_post_status_token(conn, params)

    if is_binary(token), do: {:ok, token}, else: :unauthorized
  end

  defp extract_bearer_token(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token | _] -> non_empty_trimmed(token)
      _ -> nil
    end
  end

  defp extract_post_status_token(%Plug.Conn{method: "POST"}, params),
    do: non_empty_trimmed(Map.get(params, "status_token"))

  defp extract_post_status_token(_conn, _params), do: nil

  defp verify_status_token(token) do
    case Phoenix.Token.verify(RegentsWeb.Endpoint, @status_token_salt, token,
           max_age: @status_token_max_age
         ) do
      {:ok, %{order_id: order_id, payer_wallet: payer} = data}
      when is_binary(order_id) and is_binary(payer) ->
        {:ok, data}

      {:ok, %{order_id: order_id, subject: subject} = data}
      when is_binary(order_id) and is_binary(subject) ->
        {:ok, data}

      _ ->
        :unauthorized
    end
  end

  defp cast_uuid(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> :not_found
    end
  end

  defp fetch_x402_order(uuid) do
    case Outage.read(fn -> Factory.get_x402_skills_order(uuid) end) do
      {:ok, {:ok, %Order{} = order}} -> {:ok, order}
      {:ok, {:ok, nil}} -> :not_found
      {:ok, {:error, _}} -> :not_found
      :database_down -> :database_down
    end
  end

  defp refusal_message(reason, _fallback, lane)
       when reason in ["insufficient_funds", "invalid_exact_evm_insufficient_balance"],
       do: "The wallet does not hold enough USDC for this $#{SelfServe.price_usdc(lane)} payment."

  defp refusal_message("invalid_exact_evm_payload_authorization_valid_before", _fallback, _lane),
    do: "That payment authorization has expired. Sign a new one."

  defp refusal_message("invalid_exact_evm_payload_authorization_valid_after", _fallback, _lane),
    do: "That payment authorization is not valid yet."

  defp refusal_message("invalid_exact_evm_nonce_already_used", _fallback, _lane),
    do: "That payment authorization nonce has already been used. Sign a new one."

  defp refusal_message(reason, _fallback, _lane)
       when reason in ["invalid_exact_evm_signature", "invalid_exact_evm_payload_signature"],
       do: "That payment signature could not be verified."

  defp refusal_message(_reason, fallback, _lane), do: fallback

  defp unavailable(conn) do
    ExactResponse.send_error(
      conn,
      503,
      :unavailable,
      "Skill Uplift orders could not be reached right now.",
      "Try again in a moment."
    )
  end
end
