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
  alias Regents.Techtree.Factory

  alias Regents.Techtree.Factory.{
    Fileverse,
    LiveTelemetry,
    Offer,
    Order,
    PaymentRails,
    PilotInvoice,
    SkillPreflight,
    SkillsX402Promo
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
  def sign_status_token(%Order{id: id, payer_wallet: payer}) do
    Phoenix.Token.sign(RegentsWeb.Endpoint, @status_token_salt, %{
      order_id: id,
      payer_wallet: payer
    })
  end

  @doc """
  Verifies a `status_token` string against an order UUID and returns `{:ok, order}`
  when the token is valid and matches the order's `payer_wallet`.
  """
  @spec verify_status_token_for_order(String.t(), String.t()) ::
          {:ok, Order.t()} | :unauthorized | :not_found | :database_down | false
  def verify_status_token_for_order(order_id, token)
      when is_binary(order_id) and is_binary(token) do
    trimmed = String.trim(token)

    with false <- trimmed == "",
         {:ok, %{order_id: token_order_id, payer_wallet: token_payer}} <-
           verify_status_token(trimmed),
         {:ok, uuid} <- cast_uuid(order_id),
         true <- token_order_id == uuid,
         {:ok, order} <- fetch_x402_order(uuid),
         true <-
           is_binary(order.payer_wallet) and
             String.downcase(token_payer) == String.downcase(order.payer_wallet) do
      {:ok, order}
    else
      true -> :unauthorized
      other -> other
    end
  end

  def verify_status_token_for_order(_, _), do: :unauthorized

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
    mode = endpoint_mode(conn)
    endpoint = resource_url(conn)
    promo = current_slot_summary()
    price_usdc = SkillsX402Promo.price_usdc()
    price_atomic = SkillsX402Promo.price_atomic()
    dual_url = url(~p"/api/v1/techtree/skills/uplift")
    x402_url = url(~p"/api/v1/techtree/skills/uplift/x402")
    mpp_url = url(~p"/api/v1/techtree/skills/uplift/mpp")

    body = %{
      available: not is_nil(treasury) and promo.open,
      offer: @offer,
      lane: "skills",
      mode: Atom.to_string(mode),
      x402_version: 2,
      scheme: "exact",
      price_usdc: price_usdc,
      price_atomic: price_atomic,
      promo: promo,
      fileverse_enabled: Fileverse.configured?(),
      network: if(mode == :mpp, do: PaymentRails.tempo_network(), else: USDC.network()),
      asset: if(mode == :mpp, do: PaymentRails.tempo_asset(), else: USDC.asset()),
      pay_to: treasury,
      signing_domain: USDC.signing_domain(),
      max_timeout_seconds: @max_timeout_seconds,
      endpoint: endpoint,
      endpoints: %{
        dual: dual_url,
        base_x402: x402_url,
        tempo_mpp: mpp_url
      },
      recipient_account_required: false,
      authentication: %{
        required: false,
        optional: true,
        reason:
          "Permissionless pay-per-call via Base x402 or Tempo MPP. No Regents account is required—the 201 Created response returns a signed status_token for status polling, Fileverse links, and verified .tar.gz package downloads. Signed-in accounts or paired SIWA agents are optionally linked automatically.",
        methods: ["none_wallet_only", "paired_siwa_agent", "signed_in_session"]
      },
      input_modes: %{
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
      },
      coupled_env_deliverables: %{
        schema: "techtree.skill-env.v1",
        snapshots: ["env/initial/", "env/final/"],
        description:
          "Every completed Skill Uplift package bundles both the revised SKILL.md (plus SKILL.md.patch and ADOPTION.md) and coupled Initial Env -> Final Env snapshots (env_manifest.json, skillevaluator_report.json, untouched frozen_final SHA-256 proof, and targeted Final Env boundary regression probes)."
      },
      required_fields: %{
        skill_md_or_archive:
          "Provide inline JSON (skill_md + >= 3 classic {prompt, answer, wrong} or Skill2Env rubric {prompt, checks} cases), OR bare skill_md with synthesize_env: true, OR material_archive_base64 (<= 5 MiB .tar.gz).",
        preferred_model: %{
          description:
            "Declare which model this Skill will be used with most so Techtree optimizes and tests directly against that target profile. Default and recommended: #{SkillsX402Promo.default_model_id()} (#{SkillsX402Promo.default_effort()} effort). Supports top frontier agents (gemini-4-neon, claude-opus-5-5, claude-fable-5-2, gpt-6.2-astra, gpt-6.2-sol) and latest open-weight checkpoints (inkling-2-mini, qwen4-35b-a3b / qwen4).",
          default: SkillsX402Promo.default_model_id(),
          recommended: SkillsX402Promo.default_model_id(),
          recommended_effort: SkillsX402Promo.default_effort(),
          allowed_values: SkillsX402Promo.supported_model_ids(),
          catalog: SkillsX402Promo.supported_models()
        },
        collateral_urls:
          "Optional array of public https:// collateral URLs (up to 10) or \"none\" (defaults to [])."
      },
      rails: discovery_rails_for_mode(mode, treasury),
      archive_requirements: archive_requirements(),
      refund_policy: refund_policy(),
      bazaar: bazaar_extension(),
      instructions: %{
        step_1: %{
          method: "POST",
          url: endpoint,
          description:
            "Send an empty POST {} to inspect HTTP 402 payment challenges, or POST your Skill JSON ({skill_md, cases} or {material_archive_base64}) without payment headers to validate at $0 cost and receive HTTP 402 with PAYMENT-REQUIRED (Base x402 v2) and/or WWW-Authenticate: Payment (Tempo MPP) headers."
        },
        step_2: %{
          method: "POST",
          url: endpoint,
          description:
            "Retry the same POST with either: (a) PAYMENT-SIGNATURE / X-PAYMENT for Base USDC (eip155:8453, #{price_usdc} USDC) x402 v2; (b) Authorization: Payment <base64url-credential> for Tempo USDC.e (eip155:4217, #{price_usdc} USDC.e) MPP pull charge (type: transaction for memo-bound challenges per draft-tempo-charge-00, compatible with wevm/mppx); or (c) Arc USDC x402 / MPP / X-Arc-Tx-Hash. Include a client-generated UUID in request_id (or Idempotency-Key) to enable safe lost-response recovery. Returns HTTP 201 with PAYMENT-RESPONSE or Payment-Receipt, order_id, status_url, status_token, package_download_url, and Fileverse.io input link."
        },
        step_3: %{
          method: "GET",
          url: "#{endpoint}/:id/package",
          description:
            "Poll status_url with Authorization: Bearer <status_token> (or x-order-status-token) for live progress, Fileverse.io input/output links, and delivery state. Once delivered, download the verified .tar.gz package from delivery.package_download_url or open final_output_url on Fileverse.io."
        }
      }
    }

    conn
    |> ExactResponse.put_api_headers()
    |> put_cors_headers()
    |> put_resp_header("cache-control", "no-store")
    |> json(body)
  end

  def create(conn, params) do
    conn =
      conn
      |> ExactResponse.put_api_headers()
      |> put_cors_headers()

    mode = endpoint_mode(conn)
    payment_submission = extract_payment(conn, params)

    if payment_submission == :none and not has_submission_input?(params) do
      handle_unpaid_probe(conn, mode)
    else
      handle_submission(conn, params, mode, payment_submission)
    end
  end

  defp handle_unpaid_probe(conn, mode) do
    with :ok <- admit_rate_limit(conn),
         {:ok, treasury} <- fetch_treasury(),
         {:ok, promo} <- check_promo_slots() do
      {payment_required, mpp_challenges} = build_mode_challenges(conn, mode, treasury)
      send_payment_required(conn, mode, payment_required, mpp_challenges, treasury, nil, promo)
    else
      error -> send_create_error(conn, error)
    end
  end

  defp handle_submission(conn, params, mode, payment_submission) do
    with :ok <- admit_rate_limit(conn),
         {:ok, treasury} <- fetch_treasury(),
         {:ok, material} <- validate_archive(params),
         {:ok, buyer_attrs} <- validate_buyer_fields(params, material, conn) do
      buyer_attrs = attach_optional_recipient(buyer_attrs, conn)

      {payment_required, mpp_challenges} =
        build_mode_challenges(conn, mode, treasury, material_sha256: material.sha256)

      all_x402_requirements = PaymentRails.x402_requirements(treasury, @max_timeout_seconds)

      case payment_submission do
        :none ->
          case check_promo_slots() do
            {:ok, promo} ->
              send_payment_required(
                conn,
                mode,
                payment_required,
                mpp_challenges,
                treasury,
                material
                |> Map.put(:preferred_model, buyer_attrs[:preferred_model])
                |> Map.put(:target_effort, buyer_attrs[:target_effort])
                |> Map.put(:env_mode, buyer_attrs[:env_mode])
                |> Map.put(:repo_url, buyer_attrs[:repo_url]),
                promo
              )

            error ->
              send_create_error(conn, error)
          end

        {:x402, raw_payment} ->
          handle_x402_submission(
            conn,
            mode,
            raw_payment,
            treasury,
            all_x402_requirements,
            payment_required,
            mpp_challenges,
            material,
            buyer_attrs
          )

        {:mpp, raw_token} ->
          handle_mpp_submission(
            conn,
            mode,
            raw_token,
            treasury,
            payment_required,
            mpp_challenges,
            material,
            buyer_attrs,
            params
          )

        {:arc_tx_hash, raw_hash} ->
          case check_promo_slots() do
            {:ok, _promo} ->
              handle_arc_tx_submission(
                conn,
                mode,
                raw_hash,
                treasury,
                payment_required,
                mpp_challenges,
                material,
                buyer_attrs,
                params
              )

            error ->
              send_create_error(conn, error)
          end
      end
    else
      error -> send_create_error(conn, error)
    end
  end

  defp send_create_error(conn, {tag, retry_after}) when tag in [:limited, :rate_limited] do
    conn
    |> put_resp_header("retry-after", Integer.to_string(retry_after))
    |> ExactResponse.send_error(
      429,
      :rate_limited,
      "Too many Skill Uplift requests from this address.",
      "Wait #{retry_after} seconds and try again."
    )
  end

  defp send_create_error(conn, :treasury_unconfigured) do
    ExactResponse.send_error(
      conn,
      503,
      :x402_not_configured,
      "Call-less Skill Uplift payments are not configured on this host.",
      "Configure TECHTREE_SKILLS_PILOT_TREASURY or use GET /api/v1/techtree/skills/uplift to check availability."
    )
  end

  defp send_create_error(conn, {:unprocessable, code, message, hint}) do
    ExactResponse.send_error(conn, 422, code, message, hint)
  end

  defp send_create_error(conn, {:promo_sold_out, promo}) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_status(410)
    |> json(%{
      error: %{
        code: "promo_sold_out",
        message:
          "All #{promo.max_slots} promotional $#{promo.price_usdc} Skill Uplift slots are currently filled.",
        hint:
          "No payment was charged. Check GET /api/v1/techtree/skills/uplift later or contact build@regents.sh."
      },
      promo: promo
    })
  end

  defp send_create_error(conn, :database_down), do: unavailable(conn)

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
          "This Skill Uplift order is currently #{state}; the package is not ready to download yet.",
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
    with {:ok, token} <- extract_status_token(conn, params),
         {:ok, %{order_id: token_order_id, payer_wallet: token_payer}} <-
           verify_status_token(token),
         {:ok, uuid} <- cast_uuid(id),
         true <- token_order_id == uuid,
         {:ok, order} <- fetch_x402_order(uuid),
         true <-
           is_binary(order.payer_wallet) and
             String.downcase(token_payer) == String.downcase(order.payer_wallet) do
      {:ok, order}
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

  defp handle_x402_submission(
         conn,
         mode,
         raw_payment,
         treasury,
         requirements,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs
       ) do
    with {:ok, payment, requirement, rail, payer, nonce} <-
           validate_x402_payment(raw_payment, requirements, treasury),
         cred_digest = x402_request_digest(requirement["network"], payer, nonce, payment),
         :proceed <- check_existing_x402_attempt(cred_digest, payer, material, buyer_attrs),
         {:ok, _promo} <- check_promo_slots(),
         replay_keys = build_x402_replay_keys(requirement["network"], payer, nonce, payment),
         :ok <- claim_replay_keys(replay_keys, material.sha256) do
      verify_and_settle_x402(conn, %{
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
          validate_x402_payment(raw_payment, requirements, treasury)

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
          material,
          buyer_attrs
        )

      :replay_cache_unavailable ->
        send_replay_cache_unavailable(conn)
    end
  end

  defp handle_x402_replay_or_recovery(
         conn,
         raw_payment,
         requirements,
         treasury,
         material,
         buyer_attrs
       ) do
    with {:ok, payment, requirement, rail, payer, nonce} <-
           validate_x402_payment(raw_payment, requirements, treasury),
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
        reason = refusal_message(body["invalidReason"], "Payment verification was rejected.")

        send_payment_rejected(
          conn,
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
        reason = refusal_message(body["invalidReason"], "Payment verification was rejected.")

        send_payment_rejected(
          conn,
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
        reason = refusal_message(invalid_reason, "Payment verification was rejected.")

        send_payment_rejected(
          conn,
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
      |> Map.merge(%{
        payer_wallet: payer,
        treasury_wallet: treasury,
        payment_reference: pending_ref,
        request_digest: ctx.request_digest,
        material_archive: material.bytes,
        material_sha256: material.sha256,
        material_size: material.size,
        price_cents: SkillsX402Promo.price_cents(),
        diagnostic_fee_cents: SkillsX402Promo.diagnostic_fee_cents()
      })
      |> maybe_put_signed_in_human(conn)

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
    %{
      mode: mode,
      payment: payment,
      rail: rail,
      treasury: treasury,
      requirement: requirement,
      payment_required: payment_required,
      mpp_challenges: mpp_challenges,
      material: material
    } = ctx

    case facilitator_settle(rail, payment, requirement) do
      {:ok,
       %{status: status, body: %{"success" => true, "transaction" => raw_tx_hash} = settle_body}}
      when status in 200..299 and is_binary(raw_tx_hash) and raw_tx_hash != "" ->
        verify_and_complete_x402_settlement(
          conn,
          prepared_order,
          raw_tx_hash,
          settle_body,
          ctx
        )

      {:ok, %{status: status, body: %{"success" => false, "errorReason" => "settlement_pending"}}}
      when status in 200..299 ->
        ExactResponse.send_error(
          conn,
          409,
          :settlement_pending,
          "Payment settlement is still pending with the facilitator.",
          "Do not submit another payment until on-chain status settles."
        )

      {:error,
       %X402.Facilitator.Error{
         type: :http_error,
         status: status,
         body: %{"success" => false, "errorReason" => "settlement_pending"}
       }}
      when status in 400..499 ->
        ExactResponse.send_error(
          conn,
          409,
          :settlement_pending,
          "Payment settlement is still pending with the facilitator.",
          "Do not submit another payment until on-chain status settles."
        )

      {:ok, %{status: status, body: %{"success" => false} = body}} when status in 200..299 ->
        cancel_prepared_x402_order(prepared_order)
        reason = refusal_message(body["errorReason"], "Payment settlement was rejected.")

        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          reason
        )

      {:error,
       %X402.Facilitator.Error{
         type: :http_error,
         status: status,
         body: %{"success" => false} = body
       }}
      when status in 400..499 ->
        cancel_prepared_x402_order(prepared_order)
        reason = refusal_message(body["errorReason"], "Payment settlement was rejected.")

        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          reason
        )

      {:error,
       %X402.Facilitator.Error{
         type: :http_error,
         status: status,
         body: %{"errorReason" => error_reason}
       }}
      when status in 400..499 and is_binary(error_reason) ->
        cancel_prepared_x402_order(prepared_order)
        reason = refusal_message(error_reason, "Payment settlement was rejected.")

        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          reason
        )

      _unclear ->
        ExactResponse.send_error(
          conn,
          502,
          :settlement_uncertain,
          "The x402 facilitator did not return a clear settlement receipt.",
          "Do not pay again before checking on-chain settlement for this authorization."
        )
    end
  end

  defp verify_and_complete_x402_settlement(conn, prepared_order, raw_tx_hash, settle_body, ctx) do
    %{
      mode: mode,
      rail: rail,
      payer: payer,
      treasury: treasury,
      requirement: requirement,
      payment_required: payment_required,
      mpp_challenges: mpp_challenges,
      material: material
    } = ctx

    with {:ok, tx_hash} <- ReceiptVerifier.normalize_tx_hash(raw_tx_hash),
         :ok <- verify_x402_onchain(rail, tx_hash, payer, treasury, requirement) do
      payment_response =
        settle_body
        |> Map.put("success", true)
        |> Map.put("transaction", tx_hash)
        |> Map.put_new("network", requirement["network"])
        |> Map.put_new("payer", payer)

      {:ok, encoded_response} = PaymentResponse.encode(payment_response)

      # Claim the canonical network+tx replay key so the settled tx hash cannot
      # be replayed across rails (e.g. Arc x402 tx replayed via X-Arc-Tx-Hash or Arc MPP).
      _ = claim_replay_keys([tx_replay_key(requirement["network"], tx_hash)], material.sha256)

      complete_settled_x402_order(
        conn,
        prepared_order,
        %{
          payer: payer,
          treasury: treasury,
          tx_hash: tx_hash,
          log_index: 0,
          payment_reference: PaymentRails.payment_reference(rail, tx_hash),
          rail: Atom.to_string(rail),
          network: requirement["network"],
          asset: requirement["asset"],
          receipt_header: {"payment-response", encoded_response}
        },
        material
      )
    else
      {:error, reason}
      when reason in [:receipt_not_found, :rpc_unavailable, :rpc_not_configured] ->
        Logger.warning(
          "Techtree x402 settlement for #{requirement["network"]} could not be confirmed on-chain (#{inspect(reason)}); holding prepared order #{prepared_order.id}"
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
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          x402_onchain_rejection_message(reason)
        )
    end
  end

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
    complete_attrs = %{
      payment_transaction_hash: String.downcase(settlement.tx_hash),
      payment_log_index: settlement.log_index,
      payment_reference: settlement.payment_reference,
      payer_wallet: settlement.payer
    }

    case Outage.read(fn -> Factory.complete_x402_skills_order(prepared_order, complete_attrs) end) do
      {:ok, {:ok, order}} ->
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

  # --- MPP payment pipeline (Tempo & Arc) ---

  defp handle_mpp_submission(
         conn,
         mode,
         raw_token,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs,
         params
       ) do
    case PaymentRails.decode_and_verify_mpp_credential(raw_token, treasury, mpp_secret()) do
      {:error, reason} ->
        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          reason
        )

      {:ok, %{challenge_memo: memo}}
      when is_binary(memo) and memo != "0x" <> material.sha256 ->
        ExactResponse.send_error(
          conn,
          403,
          :payer_mismatch,
          "MPP challenge memo does not match the submitted Skill archive digest.",
          "Request a fresh 402 challenge for this Skill archive before submitting payment."
        )

      {:ok, %{payload_type: :hash} = cred} ->
        if tempo_hash_disallowed?(cred) do
          send_payment_rejected(
            conn,
            mode,
            payment_required,
            mpp_challenges,
            treasury,
            material,
            "Tempo MPP challenges with a server-supplied memo require pull mode (payload type \"transaction\"); push/hash credentials are rejected per draft-tempo-charge-00."
          )
        else
          case check_promo_slots() do
            {:ok, _promo} ->
              verify_and_record_mpp_hash(
                conn,
                mode,
                cred,
                treasury,
                payment_required,
                mpp_challenges,
                material,
                buyer_attrs,
                params
              )

            error ->
              send_create_error(conn, error)
          end
        end

      {:ok, %{payload_type: :transaction} = cred} ->
        broadcast_and_record_mpp_tx(
          conn,
          mode,
          cred,
          treasury,
          payment_required,
          mpp_challenges,
          material,
          buyer_attrs,
          params
        )
    end
  end

  defp tempo_hash_disallowed?(%{method: "tempo"} = cred) do
    cred[:supported_modes] == ["pull"] or
      (is_binary(cred[:challenge_memo]) and SkillsX402Promo.tempo_pull_only?())
  end

  defp tempo_hash_disallowed?(_), do: false

  defp verify_and_record_mpp_hash(
         conn,
         mode,
         cred,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs,
         params
       ) do
    verify_result =
      case cred.method do
        "tempo" -> PaymentRails.verify_tempo_hash(cred.tx_hash, treasury)
        "arc" -> PaymentRails.verify_arc_hash(cred.tx_hash, treasury)
      end

    case verify_result do
      {:ok, verified} ->
        finalize_onchain_order(
          conn,
          verified,
          treasury,
          cred.challenge_id,
          material,
          buyer_attrs,
          params
        )

      {:error, reason} ->
        handle_rpc_verification_error(
          conn,
          mode,
          cred.method,
          reason,
          payment_required,
          mpp_challenges,
          treasury,
          material
        )
    end
  end

  defp broadcast_and_record_mpp_tx(
         conn,
         mode,
         cred,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs,
         params
       ) do
    raw_tx_digest = Base.encode16(:crypto.hash(:sha256, cred.raw_tx), case: :lower)
    cred_digest = "mpp:" <> cred.network <> ":" <> raw_tx_digest
    pending_ref = "pending:mpp:" <> raw_tx_digest
    raw_tx_key = "mpp:rawtx:#{cred.network}:#{raw_tx_digest}"

    case Outage.read(fn -> Factory.find_x402_order_by_request_digest(cred_digest) end) do
      {:ok, {:ok, %Order{paid_at: %DateTime{}} = existing}} ->
        if matching_recovery_request?(existing, buyer_attrs, material, existing.payer_wallet) do
          send_already_paid_mpp_order(conn, existing, cred, material)
        else
          send_replay_conflict(
            conn,
            "This signed payment transaction has already been submitted.",
            "Do not resubmit the same signed transaction. Sign a new transfer for a new order."
          )
        end

      {:ok, {:ok, %Order{state: :awaiting_payment} = pending}} ->
        reconcile_pending_mpp_order(
          conn,
          mode,
          pending,
          cred,
          treasury,
          payment_required,
          mpp_challenges,
          material,
          buyer_attrs,
          params,
          raw_tx_key
        )

      {:ok, {:ok, %Order{}}} ->
        send_replay_conflict(
          conn,
          "This signed payment transaction has already been submitted.",
          "Do not resubmit the same signed transaction. Sign a new transfer for a new order."
        )

      {:ok, {:ok, nil}} ->
        case check_promo_slots() do
          {:ok, _promo} ->
            reserve_and_broadcast_mpp_tx(
              conn,
              mode,
              cred,
              treasury,
              payment_required,
              mpp_challenges,
              material,
              buyer_attrs,
              params,
              %{
                cred_digest: cred_digest,
                pending_ref: pending_ref,
                raw_tx_key: raw_tx_key
              }
            )

          error ->
            send_create_error(conn, error)
        end

      _ ->
        unavailable(conn)
    end
  end

  defp reserve_and_broadcast_mpp_tx(
         conn,
         mode,
         cred,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs,
         params,
         %{cred_digest: cred_digest, pending_ref: pending_ref, raw_tx_key: raw_tx_key}
       ) do
    case claim_replay_keys([raw_tx_key], material.sha256) do
      :payment_replayed ->
        send_replay_conflict(
          conn,
          "This signed payment transaction has already been submitted.",
          "Do not resubmit the same signed transaction. Sign a new transfer for a new order."
        )

      :replay_cache_unavailable ->
        send_replay_cache_unavailable(conn)

      :ok ->
        prepare_attrs =
          buyer_attrs
          |> Map.merge(%{
            payer_wallet: @zero_address,
            treasury_wallet: treasury,
            payment_reference: pending_ref,
            request_digest: cred_digest,
            material_archive: material.bytes,
            material_sha256: material.sha256,
            material_size: material.size,
            price_cents: SkillsX402Promo.price_cents(),
            diagnostic_fee_cents: SkillsX402Promo.diagnostic_fee_cents()
          })
          |> maybe_put_signed_in_human(conn)

        case Outage.read(fn -> Factory.prepare_x402_skills_order(prepare_attrs) end) do
          {:ok, {:ok, prepared_order}} ->
            execute_mpp_broadcast(
              conn,
              mode,
              prepared_order,
              cred,
              treasury,
              payment_required,
              mpp_challenges,
              material,
              params,
              raw_tx_key
            )

          {:ok, {:already_paid, existing}} ->
            if matching_recovery_request?(existing, buyer_attrs, material, existing.payer_wallet),
              do: send_already_paid_mpp_order(conn, existing, cred, material),
              else:
                send_replay_conflict(
                  conn,
                  "This signed payment transaction has already been submitted.",
                  "Do not resubmit the same signed transaction. Sign a new transfer for a new order."
                )

          {:ok, {:error, :settlement_pending}} ->
            send_settlement_pending(conn)

          {:ok, {:error, :duplicate_request_id}} ->
            release_replay_keys([raw_tx_key])

            ExactResponse.send_error(
              conn,
              409,
              :duplicate_request_id,
              "An order with this request_id already exists for this account.",
              "No transaction was broadcast. Use a fresh UUID for request_id or omit it."
            )

          {:ok, {:error, :payment_conflict}} ->
            send_replay_conflict(
              conn,
              "This signed payment transaction has already been recorded.",
              "Do not resubmit the same signed transaction. Sign a new transfer for a new order."
            )

          {:ok, {:error, reason}} ->
            release_replay_keys([raw_tx_key])

            ExactResponse.send_error(
              conn,
              422,
              :order_preparation_failed,
              Factory.format_error(reason, "Order could not be prepared before broadcast."),
              "No transaction was broadcast. Fix the order fields and retry."
            )

          :database_down ->
            release_replay_keys([raw_tx_key])
            unavailable(conn)
        end
    end
  end

  defp execute_mpp_broadcast(
         conn,
         mode,
         prepared_order,
         cred,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         params,
         raw_tx_key
       ) do
    {rpc_url, chain_id} =
      case cred.method do
        "tempo" -> {PaymentRails.tempo_rpc_url(), PaymentRails.tempo_chain_id()}
        "arc" -> {PaymentRails.arc_rpc_url(), PaymentRails.arc_chain_id()}
      end

    on_broadcast = fn tx_hash ->
      _ = Outage.read(fn -> Factory.record_pending_x402_tx_hash(prepared_order, tx_hash) end)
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
          case cred.method do
            "tempo" -> PaymentRails.verify_tempo_receipt(tx_hash, receipt, treasury)
            "arc" -> PaymentRails.verify_arc_receipt(tx_hash, receipt, treasury)
          end

        finalize_prepared_mpp_verification(
          conn,
          mode,
          prepared_order,
          cred,
          verify_res,
          treasury,
          payment_required,
          mpp_challenges,
          material,
          params
        )

      {:error, :wrong_chain_id} = err ->
        cancel_prepared_x402_order(prepared_order)
        release_replay_keys([raw_tx_key])

        handle_rpc_verification_error(
          conn,
          mode,
          cred.method,
          elem(err, 1),
          payment_required,
          mpp_challenges,
          treasury,
          material
        )

      {:error, {:rpc_error, _}} ->
        cancel_prepared_x402_order(prepared_order)
        release_replay_keys([raw_tx_key])

        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "The #{rail_label(cred.method)} RPC node rejected the signed transaction."
        )

      {:error, {:receipt_timeout, tx_hash}} ->
        _ = Outage.read(fn -> Factory.record_pending_x402_tx_hash(prepared_order, tx_hash) end)
        send_mpp_receipt_timeout(conn, cred.method)

      {:error, :receipt_timeout} ->
        send_mpp_receipt_timeout(conn, cred.method)

      {:error, reason} ->
        handle_rpc_verification_error(
          conn,
          mode,
          cred.method,
          reason,
          payment_required,
          mpp_challenges,
          treasury,
          material
        )
    end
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

  defp reconcile_pending_mpp_order(
         conn,
         mode,
         pending,
         cred,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs,
         params,
         raw_tx_key
       ) do
    req_matches? =
      pending.material_sha256 == material.sha256 and
        pending.preferred_model == buyer_attrs[:preferred_model] and
        (is_nil(pending.request_id) or pending.request_id == buyer_attrs[:request_id])

    if not req_matches? do
      send_replay_conflict(
        conn,
        "This signed payment transaction is already reserved for a different Skill request.",
        "Do not resubmit the same signed transaction for different materials."
      )
    else
      tx_hash = pending.payment_transaction_hash || PaymentRails.raw_tx_hash(cred.raw_tx)

      if is_binary(tx_hash) do
        verify_res =
          case cred.method do
            "tempo" -> PaymentRails.verify_tempo_hash(tx_hash, treasury)
            "arc" -> PaymentRails.verify_arc_hash(tx_hash, treasury)
          end

        case verify_res do
          {:ok, verified} ->
            finalize_prepared_mpp_verification(
              conn,
              mode,
              pending,
              cred,
              {:ok, verified},
              treasury,
              payment_required,
              mpp_challenges,
              material,
              params
            )

          {:error, :tx_not_found} ->
            send_settlement_pending(conn)

          {:error, :tx_reverted} ->
            cancel_prepared_x402_order(pending)
            release_replay_keys([raw_tx_key])

            handle_rpc_verification_error(
              conn,
              mode,
              cred.method,
              :tx_reverted,
              payment_required,
              mpp_challenges,
              treasury,
              material
            )

          {:error, reason} ->
            handle_rpc_verification_error(
              conn,
              mode,
              cred.method,
              reason,
              payment_required,
              mpp_challenges,
              treasury,
              material
            )
        end
      else
        send_settlement_pending(conn)
      end
    end
  end

  defp finalize_prepared_mpp_verification(
         conn,
         _mode,
         prepared_order,
         cred,
         {:ok, verified},
         treasury,
         _payment_required,
         _mpp_challenges,
         material,
         params
       ) do
    case verify_onchain_payer_binding(conn, verified, material, params) do
      :ok ->
        replay_keys = [
          onchain_replay_key(verified),
          tx_replay_key(verified.network, verified.tx_hash)
        ]

        case claim_replay_keys(replay_keys, material.sha256) do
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
                treasury: treasury,
                tx_hash: verified.tx_hash,
                log_index: verified.log_index,
                payment_reference: verified.payment_reference,
                rail: Atom.to_string(verified.rail),
                network: verified.network,
                asset: verified.asset,
                receipt_header: {"payment-receipt", receipt_header_value}
              },
              material
            )

          :payment_replayed ->
            cancel_prepared_x402_order(prepared_order)

            send_replay_conflict(
              conn,
              "This on-chain payment transaction has already been redeemed for an order.",
              "Do not reuse an already-redeemed transaction hash. Send a fresh $#{SkillsX402Promo.price_usdc()} transfer for a new order."
            )

          :replay_cache_unavailable ->
            send_replay_cache_unavailable(conn)
        end

      {:error, {:payer_proof_required, proof_challenge}} ->
        cancel_prepared_x402_order(prepared_order)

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
        cancel_prepared_x402_order(prepared_order)
        ExactResponse.send_error(conn, 403, :payer_mismatch, message, hint)
    end
  end

  defp finalize_prepared_mpp_verification(
         conn,
         mode,
         prepared_order,
         cred,
         {:error, reason},
         treasury,
         payment_required,
         mpp_challenges,
         material,
         _params
       ) do
    cancel_prepared_x402_order(prepared_order)

    handle_rpc_verification_error(
      conn,
      mode,
      cred.method,
      reason,
      payment_required,
      mpp_challenges,
      treasury,
      material
    )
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

  defp handle_arc_tx_submission(
         conn,
         mode,
         raw_hash,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs,
         params
       ) do
    case PaymentRails.verify_arc_hash(raw_hash, treasury) do
      {:ok, verified} ->
        finalize_onchain_order(conn, verified, treasury, nil, material, buyer_attrs, params)

      {:error, reason} ->
        handle_rpc_verification_error(
          conn,
          mode,
          "arc",
          reason,
          payment_required,
          mpp_challenges,
          treasury,
          material
        )
    end
  end

  defp finalize_onchain_order(
         conn,
         verified,
         treasury,
         challenge_id,
         material,
         buyer_attrs,
         params
       ) do
    case verify_onchain_payer_binding(conn, verified, material, params) do
      :ok ->
        claim_and_create_onchain_order(
          conn,
          verified,
          treasury,
          challenge_id,
          material,
          buyer_attrs
        )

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

  defp claim_and_create_onchain_order(
         conn,
         verified,
         treasury,
         challenge_id,
         material,
         buyer_attrs
       ) do
    replay_keys = [
      onchain_replay_key(verified),
      tx_replay_key(verified.network, verified.tx_hash)
    ]

    case claim_replay_keys(replay_keys, material.sha256) do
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
            treasury: treasury,
            tx_hash: verified.tx_hash,
            log_index: verified.log_index,
            payment_reference: verified.payment_reference,
            rail: Atom.to_string(verified.rail),
            network: verified.network,
            asset: verified.asset,
            receipt_header: {"payment-receipt", receipt_header_value}
          },
          material,
          buyer_attrs
        )

      :payment_replayed ->
        send_replay_conflict(
          conn,
          "This on-chain payment transaction has already been redeemed for an order.",
          "Do not reuse an already-redeemed transaction hash. Send a fresh $#{SkillsX402Promo.price_usdc()} transfer for a new order."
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

  defp handle_rpc_verification_error(
         conn,
         mode,
         method,
         reason,
         payment_required,
         mpp_challenges,
         treasury,
         material
       ) do
    label = rail_label(method)

    case reason do
      r when r in [:rpc_unavailable, :invalid_rpc_response] ->
        ExactResponse.send_error(
          conn,
          502,
          :rpc_unavailable,
          "The #{label} RPC node could not verify this transaction right now.",
          "Retry in a moment with the same transaction hash."
        )

      {:rpc_http_status, _} ->
        ExactResponse.send_error(
          conn,
          502,
          :rpc_unavailable,
          "The #{label} RPC node returned an unexpected HTTP error.",
          "Retry in a moment with the same transaction hash."
        )

      {:rpc_error, _} ->
        ExactResponse.send_error(
          conn,
          502,
          :rpc_unavailable,
          "The #{label} RPC node returned a JSON-RPC error while verifying the transaction.",
          "Retry in a moment with the same transaction hash."
        )

      :wrong_chain_id ->
        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "RPC chain ID mismatch: expected #{label} mainnet."
        )

      :invalid_tx_hash ->
        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Transaction hash must be a 0x-prefixed 32-byte hex string."
        )

      :tx_not_found ->
        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Transaction receipt was not found on #{label}."
        )

      :tx_reverted ->
        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Payment transaction reverted on #{label}."
        )

      :block_too_old ->
        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Payment transaction block is older than 24 hours."
        )

      :invalid_block_timestamp ->
        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Could not verify block timestamp for this transaction on #{label}."
        )

      :transfer_not_found ->
        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "No qualifying >= $#{SkillsX402Promo.price_usdc()} transfer to the Techtree treasury was found in that #{label} transaction."
        )

      _other ->
        send_payment_rejected(
          conn,
          mode,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Payment transaction could not be verified on #{label}."
        )
    end
  end

  defp rail_label("tempo"), do: "Tempo Mainnet (eip155:4217)"
  defp rail_label("arc"), do: "Arc Mainnet (eip155:5042)"
  defp rail_label(_), do: "EVM"

  # --- Shared settled order creation ---

  defp create_settled_order(conn, settlement, material, buyer_attrs) do
    order_attrs =
      buyer_attrs
      |> Map.merge(%{
        payer_wallet: settlement.payer,
        treasury_wallet: settlement.treasury,
        payment_transaction_hash: String.downcase(settlement.tx_hash),
        payment_log_index: settlement.log_index,
        payment_reference: settlement.payment_reference,
        material_archive: material.bytes,
        material_sha256: material.sha256,
        material_size: material.size,
        price_cents: SkillsX402Promo.price_cents(),
        diagnostic_fee_cents: SkillsX402Promo.diagnostic_fee_cents()
      })
      |> maybe_put_signed_in_human(conn)

    case Outage.read(fn -> Factory.open_x402_skills_order(order_attrs) end) do
      {:ok, {:ok, order}} ->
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

  defp send_order_created(conn, order, settlement, material) do
    :telemetry.execute(
      [:regents, :techtree, :x402_mpp_settled],
      %{amount_atomic: SkillsX402Promo.price_atomic_int()},
      %{
        order_id: order.id,
        lane: order.lane,
        payment_reference: order.payment_reference,
        payer_wallet: order.payer_wallet,
        transaction_hash: order.payment_transaction_hash,
        paid_at: order.paid_at || DateTime.utc_now()
      }
    )

    order = maybe_publish_initial_fileverse(order, material)

    status_token = sign_status_token(order)
    preflight = SkillPreflight.from_order(order, material)

    {receipt_header_name, receipt_header_value} = settlement.receipt_header

    conn
    |> put_resp_header(receipt_header_name, receipt_header_value)
    |> maybe_put_legacy_x402_response(receipt_header_name, receipt_header_value)
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("vary", "Authorization")
    |> put_status(201)
    |> json(%{
      order_id: order.id,
      offer: order.offer,
      state: order.state,
      active: Order.active?(order),
      preferred_model: order.preferred_model,
      target_effort: order.runbook && order.runbook.target_effort,
      env_mode: (order.runbook && order.runbook.env_mode) || "supplied_cases",
      repo_url: order.runbook && order.runbook.repo_url,
      evaluation_mode: SkillsX402Promo.evaluation_mode_for(order.preferred_model),
      collateral_urls: order.collateral_urls || [],
      payment_rail: settlement.rail,
      payment_network: settlement.network,
      payment_asset: settlement.asset,
      payment_reference: order.payment_reference,
      payer_wallet: order.payer_wallet,
      agent_wallet: order.agent_wallet,
      owner_linked: is_integer(order.human_account_id),
      owner_order_url:
        if(is_integer(order.human_account_id), do: url(~p"/techtree/account/orders/#{order.id}")),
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
      promo: current_slot_summary(),
      refund_policy: refund_policy()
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
      [value | _] when is_binary(value) ->
        trimmed = String.trim(value)

        case String.split(trimmed, ~r/\s+/, parts: 2) do
          [scheme, token] ->
            if String.downcase(scheme) == "payment", do: String.trim(token), else: nil

          [scheme] ->
            if String.downcase(scheme) == "payment", do: "", else: nil

          _ ->
            nil
        end

      _ ->
        nil
    end
  end

  defp extract_arc_tx_hash(conn, params) do
    case first_non_empty_header(conn, ["x-arc-tx-hash"]) do
      nil ->
        case params["arc_tx_hash"] do
          value when is_binary(value) ->
            trimmed = String.trim(value)
            if trimmed == "", do: nil, else: trimmed

          _ ->
            nil
        end

      header_value ->
        header_value
    end
  end

  defp extract_body_x402_payment(params) do
    case params["payment"] do
      value when is_binary(value) ->
        trimmed = String.trim(value)
        if trimmed == "", do: nil, else: trimmed

      %{} = map when map_size(map) > 0 ->
        map

      _ ->
        nil
    end
  end

  defp first_non_empty_header(conn, names) do
    Enum.find_value(names, fn name ->
      case get_req_header(conn, name) do
        [value | _] when is_binary(value) ->
          trimmed = String.trim(value)
          if trimmed != "", do: trimmed

        _ ->
          nil
      end
    end)
  end

  defp validate_x402_payment(raw_payment, requirements, treasury) do
    with {:ok, decoded} <- decode_x402_payload(raw_payment),
         {:ok, payment, requirement, rail} <- match_x402_requirement(decoded, requirements),
         {:ok, payer, nonce} <- validate_evm_authorization(payment, treasury),
         :ok <- run_exact_evm_precheck(payment, requirement) do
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
    matched =
      Enum.find_value(requirements, fn req ->
        case PaymentSignature.validate(decoded, req) do
          {:ok, payment} ->
            rail =
              if req["network"] == PaymentRails.arc_network(),
                do: :arc_x402,
                else: :base_x402

            {:ok, payment, req, rail}

          {:error, _} ->
            nil
        end
      end)

    case matched do
      {:ok, payment, req, rail} ->
        {:ok, payment, req, rail}

      nil ->
        case PaymentSignature.validate(decoded) do
          {:ok, _} -> {:payment_invalid, "Payment terms do not match."}
          {:error, _} -> {:payment_invalid, "Invalid x402 v2 payment signature payload."}
        end
    end
  end

  defp validate_evm_authorization(payment, treasury) do
    expected_atomic = SkillsX402Promo.price_atomic()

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

  defp run_exact_evm_precheck(payment, requirement) do
    expected_atomic = SkillsX402Promo.price_atomic()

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
        "cases",
        "synthesize_env",
        "env_mode",
        "repo_url",
        "traces",
        "preferred_model",
        "target_effort",
        "collateral_urls"
      ],
      &Map.has_key?(params, &1)
    )
  end

  defp has_submission_input?(_), do: false

  defp validate_archive(params) do
    encoded = params["material_archive_base64"]
    synth? = synthesize_env_requested?(params)

    cond do
      is_binary(encoded) and encoded != "" ->
        validate_base64_archive(encoded, params["material_sha256"], synth?)

      Map.has_key?(params, "skill_md") or Map.has_key?(params, "cases") ->
        build_inline_json_archive(params, synth?)

      true ->
        {:unprocessable, :missing_materials,
         "Provide either inline JSON (skill_md + cases, or skill_md + synthesize_env: true) or material_archive_base64.",
         "Send JSON with skill_md and >= 3 cases (classic {prompt, answer, wrong} or Skill2Env {prompt, checks}), OR skill_md with synthesize_env: true for Skill2Env auto-synthesis, OR base64-encode a <= 5 MiB .tar.gz."}
    end
  end

  defp synthesize_env_requested?(params) when is_map(params) do
    params["synthesize_env"] in [true, "true", "1"] or
      params["env_mode"] == "synthesized_skill2env"
  end

  defp synthesize_env_requested?(_), do: false

  defp validate_base64_archive(encoded, declared_sha256, synth?) do
    if byte_size(encoded) > @max_intake_base64 do
      {:unprocessable, :materials_too_large, "The material archive is over 5 MB.",
       "Reduce the .tar.gz archive to 5 MiB or less before base64-encoding."}
    else
      with {:ok, bytes} <- decode_base64_archive(encoded),
           {:ok, inspection} <- check_skills_archive(bytes, allow_synthesized_env: synth?),
           :ok <- check_optional_sha256(declared_sha256, inspection.sha256) do
        {:ok, Map.put(inspection, :bytes, bytes)}
      end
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
      not synth? and length(cases) < 3 ->
        {:unprocessable, :invalid_materials,
         "At least 3 distinct evaluation cases are required in cases (or set synthesize_env: true for Skill2Env auto-synthesis).",
         "Send cases as an array of >= 3 objects: [{\"prompt\":\"...\",\"answer\":\"...\",\"wrong\":\"...\"}] or Skill2Env rubric {\"prompt\":\"...\",\"checks\":[...]}, or pass synthesize_env: true."}

      length(cases) > @max_inline_cases ->
        {:unprocessable, :invalid_materials,
         "At most #{@max_inline_cases} inline cases may be submitted in JSON.",
         "Trim cases to #{@max_inline_cases} or fewer entries."}

      true ->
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
  end

  defp validate_inline_cases(_, _synth?) do
    {:unprocessable, :invalid_materials,
     "cases must be a JSON array of at least 3 {prompt, answer, wrong} or Skill2Env {prompt, checks} objects (or omit cases with synthesize_env: true).",
     "Send cases as [{\"prompt\":\"...\",\"answer\":\"...\",\"wrong\":\"...\"}, ...] or pass synthesize_env: true."}
  end

  defp normalize_inline_case(
         %{"prompt" => prompt, "answer" => answer, "wrong" => wrong} = item,
         idx
       )
       when is_binary(prompt) and is_binary(answer) and is_binary(wrong) do
    base_name = inline_case_base_name(item["id"], idx)
    payload = Jason.encode!(%{"prompt" => prompt, "answer" => answer, "wrong" => wrong})
    {:ok, {"cases/#{base_name}.json", payload}}
  end

  defp normalize_inline_case(%{"prompt" => prompt, "checks" => [_ | _] = checks} = item, idx)
       when is_binary(prompt) do
    base_name = inline_case_base_name(item["id"], idx)

    body =
      %{"prompt" => prompt, "checks" => checks}
      |> maybe_put_case_opt("category", item["category"])
      |> maybe_put_case_opt("oracle_response", item["oracle_response"])
      |> maybe_put_case_opt("nop_response", item["nop_response"])

    {:ok, {"cases/#{base_name}.json", Jason.encode!(body)}}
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

  defp validate_inline_traces(traces) when is_list(traces) and length(traces) <= 200 do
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

  defp validate_inline_traces(_) do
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

  defp validate_buyer_fields(params, material, conn) do
    raw_request_id =
      params["request_id"] ||
        first_non_empty_header(conn, ["idempotency-key", "x-idempotency-key"])

    with {:ok, attrs} <- collect_optional_text_fields(params),
         {:ok, attrs} <- validate_optional_request_id(raw_request_id, attrs),
         {:ok, preferred_model} <- validate_preferred_model(params["preferred_model"]),
         {:ok, target_effort} <-
           validate_target_effort(params["target_effort"] || params["effort"], preferred_model),
         {:ok, repo_url} <- validate_repo_url(params["repo_url"]),
         {:ok, collateral_urls} <-
           validate_collateral_urls(params["collateral_urls"], material.has_collateral_files?) do
      env_mode =
        if synthesize_env_requested?(params) or material[:env_mode] == "synthesized_skill2env",
          do: "synthesized_skill2env",
          else: "supplied_cases"

      {:ok,
       attrs
       |> Map.put(:preferred_model, preferred_model)
       |> Map.put(:target_effort, target_effort)
       |> Map.put(:env_mode, env_mode)
       |> Map.put(:case_format, material[:case_format])
       |> Map.put(:repo_url, repo_url)
       |> Map.put(:collateral_urls, collateral_urls)}
    end
  end

  defp validate_preferred_model(raw) do
    case SkillsX402Promo.validate_preferred_model(raw) do
      {:ok, model} -> {:ok, model}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp validate_target_effort(raw, model_id) do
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

  defp validate_collateral_urls(raw, has_archive_collateral?) do
    case SkillsX402Promo.validate_collateral_urls(raw, has_archive_collateral?) do
      {:ok, urls} -> {:ok, urls}
      {:error, code, msg, hint} -> {:unprocessable, code, msg, hint}
    end
  end

  defp collect_optional_text_fields(params) do
    Enum.reduce_while(@optional_text_limits, {:ok, %{}}, fn {key, attr, max_len}, {:ok, acc} ->
      case Map.get(params, key) do
        nil ->
          {:cont, {:ok, acc}}

        value when is_binary(value) ->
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

        _other ->
          {:halt,
           {:unprocessable, :invalid_field, "#{key} must be a string.",
            "Send #{key} as a JSON string or omit it."}}
      end
    end)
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

  defp check_promo_slots do
    case Outage.read(fn -> Factory.x402_promo_slot_status() end) do
      {:ok, {:ok, %{open: true} = promo}} -> {:ok, promo}
      {:ok, {:ok, promo}} -> {:promo_sold_out, promo}
      {:ok, {:error, _}} -> :database_down
      :database_down -> :database_down
    end
  end

  defp current_slot_summary do
    case Outage.read(fn -> Factory.x402_promo_slot_status() end) do
      {:ok, {:ok, promo}} -> promo
      _ -> SkillsX402Promo.slot_summary(0)
    end
  end

  defp maybe_publish_initial_fileverse(%{input_fileverse_ddoc_id: id} = order, _material)
       when is_binary(id) and id != "",
       do: order

  defp maybe_publish_initial_fileverse(order, material) do
    if Fileverse.configured?() do
      case Factory.publish_initial_fileverse(order, material) do
        {:ok, updated} -> updated
        _ -> order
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

  # --- Challenge, response & serialization helpers ---

  defp endpoint_mode(conn) do
    path = conn.request_path || ""

    cond do
      String.contains?(path, "/uplift/x402") -> :x402
      String.contains?(path, "/uplift/mpp") -> :mpp
      true -> :dual
    end
  end

  defp discovery_rails_for_mode(:x402, treasury) do
    PaymentRails.discovery_rails(treasury) |> Enum.filter(&(&1.id in ["base_x402", "arc_usdc"]))
  end

  defp discovery_rails_for_mode(:mpp, treasury) do
    PaymentRails.discovery_rails(treasury) |> Enum.filter(&(&1.id in ["tempo_mpp", "arc_usdc"]))
  end

  defp discovery_rails_for_mode(:dual, treasury), do: PaymentRails.discovery_rails(treasury)

  defp build_mode_challenges(conn, mode, treasury, opts \\ [])

  defp build_mode_challenges(conn, :x402, treasury, _opts) do
    reqs =
      PaymentRails.x402_requirements(
        treasury,
        @max_timeout_seconds,
        SkillsX402Promo.price_cents(),
        networks: [:base]
      )

    {build_payment_required(conn, reqs), []}
  end

  defp build_mode_challenges(_conn, :mpp, treasury, opts) do
    mpp =
      PaymentRails.build_mpp_challenges(treasury, mpp_secret(),
        description: SkillsX402Promo.description(),
        ttl_seconds: @max_timeout_seconds,
        methods: ["tempo"],
        material_sha256: Keyword.get(opts, :material_sha256)
      )

    {nil, mpp}
  end

  defp build_mode_challenges(conn, :dual, treasury, opts) do
    reqs = PaymentRails.x402_requirements(treasury, @max_timeout_seconds)

    mpp =
      PaymentRails.build_mpp_challenges(treasury, mpp_secret(),
        description: SkillsX402Promo.description(),
        ttl_seconds: @max_timeout_seconds,
        methods: ["tempo", "arc"],
        material_sha256: Keyword.get(opts, :material_sha256)
      )

    {build_payment_required(conn, reqs), mpp}
  end

  defp build_payment_required(conn, requirements) do
    %{
      "x402Version" => 2,
      "error" => "Payment is required to submit a Techtree Skill Uplift order.",
      "resource" => %{
        "url" => resource_url(conn),
        "description" => SkillsX402Promo.description(),
        "mimeType" => "application/json"
      },
      "accepts" => requirements,
      "extensions" => %{
        "bazaar" => bazaar_extension()
      }
    }
  end

  defp bazaar_extension do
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
          "cases" => %{
            "type" => "array",
            "minItems" => 3,
            "items" => %{
              "type" => "object",
              "required" => ["prompt", "answer", "wrong"],
              "properties" => %{
                "id" => %{"type" => "string"},
                "prompt" => %{"type" => "string"},
                "answer" => %{"type" => "string"},
                "wrong" => %{"type" => "string"}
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
            "enum" => ["supplied_cases", "synthesized_skill2env"]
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
         mode,
         payment_required,
         mpp_challenges,
         treasury,
         material,
         promo
       ) do
    body =
      %{
        status: "payment_required",
        mode: Atom.to_string(mode),
        offer: @offer,
        price_usdc: SkillsX402Promo.price_usdc(),
        price_atomic: SkillsX402Promo.price_atomic(),
        promo: promo,
        payment_required: payment_required,
        mpp_challenges: serialize_mpp_challenges(mpp_challenges),
        rails: discovery_rails_for_mode(mode, treasury),
        refund_policy: refund_policy()
      }
      |> maybe_put_material_digest(material)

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
         mode,
         payment_required,
         mpp_challenges,
         treasury,
         material,
         reason
       ) do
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
            "Retry with PAYMENT-SIGNATURE (Base x402 v2), Authorization: Payment (Tempo MPP), or X-Arc-Tx-Hash (Arc Mainnet USDC)."
        },
        offer: @offer,
        price_usdc: SkillsX402Promo.price_usdc(),
        price_atomic: SkillsX402Promo.price_atomic(),
        promo: current_slot_summary(),
        payment_required: rejected_terms,
        mpp_challenges: serialize_mpp_challenges(mpp_challenges),
        rails: discovery_rails_for_mode(mode, treasury),
        refund_policy: refund_policy()
      }
      |> maybe_put_material_digest(material)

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

  defp maybe_put_material_digest(body, nil), do: body

  defp maybe_put_material_digest(body, %{sha256: sha, size: size} = material) do
    preflight =
      SkillPreflight.assess(%{
        case_count: material[:case_count],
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

    %{
      order_id: order.id,
      offer: order.offer,
      lane: order.lane,
      title: order.title,
      success: order.success,
      state: order.state,
      active: Order.active?(order),
      preferred_model: order.preferred_model,
      target_effort: order.runbook && order.runbook.target_effort,
      env_mode: (order.runbook && order.runbook.env_mode) || "supplied_cases",
      repo_url: order.runbook && order.runbook.repo_url,
      evaluation_mode: SkillsX402Promo.evaluation_mode_for(order.preferred_model),
      collateral_urls: order.collateral_urls || [],
      live_progress: safe_progress,
      progress_summary: LiveTelemetry.summary(order.state, safe_progress),
      preflight: SkillPreflight.from_order(order),
      payer_wallet: order.payer_wallet,
      agent_wallet: order.agent_wallet,
      owner_linked: is_integer(order.human_account_id),
      owner_order_url:
        if(is_integer(order.human_account_id), do: url(~p"/techtree/account/orders/#{order.id}")),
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
      delivery: build_delivery_status_map(order, conn),
      refund: refund_map,
      refund_policy: refund_policy()
    }
  end

  defp build_status_refund_map(order) do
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

  defp archive_requirements do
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

  defp refund_policy do
    %{
      currency: "USDC",
      network: USDC.network(),
      supported_networks: [
        PaymentRails.base_network(),
        PaymentRails.tempo_network(),
        PaymentRails.arc_network()
      ],
      prepaid_max_usdc: SkillsX402Promo.price_usdc(),
      diagnostic_fee_usdc:
        SkillsX402Promo.format_cents_usdc(SkillsX402Promo.diagnostic_fee_cents()),
      no_gain_refund_usdc:
        SkillsX402Promo.format_cents_usdc(SkillsX402Promo.no_gain_refund_cents()),
      failure_refund_usdc:
        SkillsX402Promo.format_cents_usdc(SkillsX402Promo.failure_refund_cents()),
      manual_founder_refund_supported: true,
      refund_recipient: "payer_wallet",
      terms: Offer.skills_x402_terms()
    }
  end

  defp resource_url(conn) do
    case endpoint_mode(conn) do
      :x402 -> url(~p"/api/v1/techtree/skills/uplift/x402")
      :mpp -> url(~p"/api/v1/techtree/skills/uplift/mpp")
      :dual -> url(~p"/api/v1/techtree/skills/uplift")
    end
  end

  defp status_url(conn, order_id) do
    case endpoint_mode(conn) do
      :x402 -> url(~p"/api/v1/techtree/skills/uplift/x402/#{order_id}")
      :mpp -> url(~p"/api/v1/techtree/skills/uplift/mpp/#{order_id}")
      :dual -> url(~p"/api/v1/techtree/skills/uplift/#{order_id}")
    end
  end

  defp package_url(conn, order_id) do
    case endpoint_mode(conn) do
      :x402 -> url(~p"/api/v1/techtree/skills/uplift/x402/#{order_id}/package")
      :mpp -> url(~p"/api/v1/techtree/skills/uplift/mpp/#{order_id}/package")
      :dual -> url(~p"/api/v1/techtree/skills/uplift/#{order_id}/package")
    end
  end

  defp events_url(conn, order_id) do
    case endpoint_mode(conn) do
      :x402 -> url(~p"/api/v1/techtree/skills/uplift/x402/#{order_id}/events")
      :mpp -> url(~p"/api/v1/techtree/skills/uplift/mpp/#{order_id}/events")
      :dual -> url(~p"/api/v1/techtree/skills/uplift/#{order_id}/events")
    end
  end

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

  defp fetch_treasury do
    case PilotInvoice.treasury() do
      nil -> :treasury_unconfigured
      address -> {:ok, address}
    end
  end

  defp extract_status_token(conn, params) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token | _] ->
        trimmed = String.trim(token)
        if trimmed == "", do: :unauthorized, else: {:ok, trimmed}

      _ ->
        case get_req_header(conn, "x-order-status-token") do
          [token | _] when is_binary(token) ->
            trimmed = String.trim(token)
            if trimmed == "", do: :unauthorized, else: {:ok, trimmed}

          _ ->
            case conn.method == "POST" and Map.get(params, "status_token") do
              token when is_binary(token) ->
                trimmed = String.trim(token)
                if trimmed == "", do: :unauthorized, else: {:ok, trimmed}

              _ ->
                :unauthorized
            end
        end
    end
  end

  defp verify_status_token(token) do
    case Phoenix.Token.verify(RegentsWeb.Endpoint, @status_token_salt, token,
           max_age: @status_token_max_age
         ) do
      {:ok, %{order_id: order_id, payer_wallet: payer} = data}
      when is_binary(order_id) and is_binary(payer) ->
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

  defp refusal_message(reason, _fallback)
       when reason in ["insufficient_funds", "invalid_exact_evm_insufficient_balance"],
       do:
         "The wallet does not hold enough USDC for this $#{SkillsX402Promo.price_usdc()} payment."

  defp refusal_message("invalid_exact_evm_payload_authorization_valid_before", _fallback),
    do: "That payment authorization has expired. Sign a new one."

  defp refusal_message("invalid_exact_evm_payload_authorization_valid_after", _fallback),
    do: "That payment authorization is not valid yet."

  defp refusal_message("invalid_exact_evm_nonce_already_used", _fallback),
    do: "That payment authorization nonce has already been used. Sign a new one."

  defp refusal_message(reason, _fallback)
       when reason in ["invalid_exact_evm_signature", "invalid_exact_evm_payload_signature"],
       do: "That payment signature could not be verified."

  defp refusal_message(_reason, fallback), do: fallback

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
