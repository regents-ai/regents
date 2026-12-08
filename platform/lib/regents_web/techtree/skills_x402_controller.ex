defmodule RegentsWeb.Techtree.SkillsX402Controller do
  @moduledoc """
  Call-less multi-rail Skill Uplift endpoints (`skills-pilot-x402-v1`):

  - `GET  /api/v1/techtree/skills/uplift` (and `/api/v1/techtree/skills/uplift/x402`) —
    Public discovery metadata advertising all three `$149.00` settlement rails
    (Base Mainnet `x402` v2 USDC, Tempo Mainnet `MPP` USDC.e, and Circle Arc
    Mainnet USDC via `x402` v2 or `MPP` / direct on-chain proof), Bazaar
    metadata, archive requirements, and refund policy.
  - `POST /api/v1/techtree/skills/uplift` (and `/api/v1/techtree/skills/uplift/x402`) —
    Validates the Skill archive FIRST (`422` at `$0` cost), issues an HTTP `402`
    carrying BOTH `PAYMENT-REQUIRED` (Base + Arc `accepts[]`) and HMAC-bound
    `WWW-Authenticate: Payment` challenges (Tempo + Arc) when unpaid, or
    verifies/settles on the chosen rail with atomic ETS replay protection and
    creates an immediately `:paid` `"skills-pilot-x402-v1"` order ready for
    `OrderBridge` pickup.
  - `GET  /api/v1/techtree/skills/uplift/:id` (and `/api/v1/techtree/skills/uplift/x402/:id`) —
    Private order status read authenticated by the signed `status_token`
    returned on `201 Created`.
  """

  use RegentsWeb, :controller

  alias RegentPayments.USDC
  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Chain.Address
  alias Regents.Techtree.Factory

  alias Regents.Techtree.Factory.{
    Fileverse,
    Offer,
    Order,
    PaymentRails,
    PilotInvoice,
    SkillsX402Promo
  }

  alias Regents.Techtree.Projects.Package
  alias RegentsWeb.ClientAddress
  alias RegentsWeb.Techtree.{ExactResponse, Outage, ProjectPackageController}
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

  @doc false
  def status_token_salt, do: @status_token_salt

  def preflight(conn, _params) do
    conn
    |> ExactResponse.put_api_headers()
    |> put_cors_headers()
    |> put_resp_header("access-control-allow-methods", "GET, POST, OPTIONS")
    |> put_resp_header(
      "access-control-allow-headers",
      "Payment-Signature, X-Payment, Authorization, X-Arc-Tx-Hash, X-Order-Status-Token, Signature, Signature-Input, X-SIWA-Receipt, X-SIWA-Signature, X-SIWA-Signature-Input, X-Key-Id, X-Timestamp, X-Agent-Wallet-Address, X-Agent-Chain-Id, Content-Digest, X-CSRF-Token, Content-Type"
    )
    |> put_resp_header("access-control-max-age", "600")
    |> put_resp_header("vary", "Origin, Access-Control-Request-Headers")
    |> send_resp(:no_content, "")
  end

  def discovery(conn, _params) do
    treasury = PilotInvoice.treasury()
    endpoint = resource_url(conn)
    promo = current_slot_summary()
    price_usdc = SkillsX402Promo.price_usdc()
    price_atomic = SkillsX402Promo.price_atomic()

    body = %{
      available: not is_nil(treasury) and promo.open,
      offer: @offer,
      lane: "skills",
      x402_version: 2,
      scheme: "exact",
      price_usdc: price_usdc,
      price_atomic: price_atomic,
      promo: promo,
      fileverse_enabled: Fileverse.configured?(),
      network: USDC.network(),
      asset: USDC.asset(),
      pay_to: treasury,
      signing_domain: USDC.signing_domain(),
      max_timeout_seconds: @max_timeout_seconds,
      endpoint: endpoint,
      recipient_account_required: true,
      authentication: %{
        required: true,
        reason:
          "Verified recipient account is required before HTTP 402 or payment settlement so delivered packages bind to an account and are guaranteed downloadable.",
        methods: ["paired_siwa_agent", "signed_in_session"]
      },
      required_fields: %{
        material_archive_base64:
          "Base64-encoded <= 5 MiB .tar.gz containing SKILL.md, >= 3 cases/*.json, and optional references/ or collateral/ files",
        preferred_model: %{
          description: "Target production model ID for this Skill",
          allowed_values: SkillsX402Promo.supported_model_ids(),
          catalog: SkillsX402Promo.supported_models()
        },
        collateral_urls:
          "Array of public https:// collateral URLs (up to 10), \"none\", or [] when references/ or collateral/ files are packed inside the archive"
      },
      rails: PaymentRails.discovery_rails(treasury),
      archive_requirements: archive_requirements(),
      refund_policy: refund_policy(),
      bazaar: bazaar_extension(),
      instructions: %{
        step_1: %{
          method: "POST",
          url: endpoint,
          description:
            "Authenticate as a paired SIWA agent (or signed-in Regents account) and send JSON with material_archive_base64, preferred_model, and collateral_urls (or references/ / collateral/ files inside the archive) without payment headers to validate at $0 cost and receive HTTP 402 with PAYMENT-REQUIRED (Base & Arc x402 v2) and WWW-Authenticate: Payment (Tempo & Arc MPP) challenges."
        },
        step_2: %{
          method: "POST",
          url: endpoint,
          description:
            "Retry the same authenticated POST with either: (a) PAYMENT-SIGNATURE / X-PAYMENT for Base USDC (eip155:8453) or Arc USDC (eip155:5042) x402 v2; (b) Authorization: Payment <base64url-credential> for Tempo USDC.e (eip155:4217) or Arc USDC (eip155:5042) MPP charge (type: hash or transaction); or (c) X-Arc-Tx-Hash / JSON arc_tx_hash for direct Arc Mainnet USDC transfers. Returns HTTP 201 with PAYMENT-RESPONSE or Payment-Receipt, order_id, status_url, status_token, and Fileverse.io input link."
        },
        step_3: %{
          method: "GET",
          url: "#{endpoint}/:id/package",
          description:
            "Poll status_url with Authorization: Bearer <status_token> (or x-order-status-token) for live state, Fileverse.io input/output links, and delivery status. Once state is delivered, download the verified .tar.gz package from delivery.package_download_url or open the hosted Fileverse.io final output link."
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

    with :ok <- admit_rate_limit(conn),
         {:ok, treasury} <- fetch_treasury(),
         {:ok, material} <- validate_archive(params),
         {:ok, buyer_attrs} <- validate_buyer_fields(params, material),
         {:ok, conn, human_account_id, agent_wallet} <- resolve_recipient_account(conn),
         {:ok, promo} <- check_promo_slots() do
      buyer_attrs =
        buyer_attrs
        |> Map.put(:human_account_id, human_account_id)
        |> maybe_put_agent_wallet(agent_wallet)

      x402_requirements = PaymentRails.x402_requirements(treasury, @max_timeout_seconds)
      payment_required = build_payment_required(conn, x402_requirements)

      mpp_challenges =
        PaymentRails.build_mpp_challenges(treasury, mpp_secret(),
          description: SkillsX402Promo.description(),
          ttl_seconds: @max_timeout_seconds
        )

      case extract_payment(conn, params) do
        :none ->
          send_payment_required(conn, payment_required, mpp_challenges, treasury, material, promo)

        {:x402, raw_payment} ->
          handle_x402_submission(
            conn,
            raw_payment,
            treasury,
            x402_requirements,
            payment_required,
            mpp_challenges,
            material,
            buyer_attrs
          )

        {:mpp, raw_token} ->
          handle_mpp_submission(
            conn,
            raw_token,
            treasury,
            payment_required,
            mpp_challenges,
            material,
            buyer_attrs
          )

        {:arc_tx_hash, raw_hash} ->
          handle_arc_tx_submission(
            conn,
            raw_hash,
            treasury,
            payment_required,
            mpp_challenges,
            material,
            buyer_attrs
          )
      end
    else
      {tag, retry_after} when tag in [:limited, :rate_limited] ->
        conn
        |> put_resp_header("retry-after", Integer.to_string(retry_after))
        |> ExactResponse.send_error(
          429,
          :rate_limited,
          "Too many Skill Uplift requests from this address.",
          "Wait #{retry_after} seconds and try again."
        )

      :treasury_unconfigured ->
        ExactResponse.send_error(
          conn,
          503,
          :x402_not_configured,
          "Call-less Skill Uplift payments are not configured on this host.",
          "Configure TECHTREE_SKILLS_PILOT_TREASURY or use GET /api/v1/techtree/skills/uplift to check availability."
        )

      {:unprocessable, code, message, hint} ->
        ExactResponse.send_error(conn, 422, code, message, hint)

      :recipient_account_required ->
        ExactResponse.send_error(
          conn,
          401,
          :recipient_account_required,
          "A verified Regents recipient account is required before payment can be challenged or settled.",
          "Sign in on regents.sh (include the x-csrf-token header when POSTing from a browser session) or sign this request with a paired SIWA agent so Techtree can bind and deliver your Skill Uplift package before any $#{SkillsX402Promo.price_usdc()} USDC payment is settled."
        )

      {:promo_sold_out, promo} ->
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

      :database_down ->
        unavailable(conn)
    end
  end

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

  def package(conn, %{"id" => id}) do
    conn =
      conn
      |> ExactResponse.put_api_headers()
      |> put_cors_headers()

    with {:ok, order} <- authorize_status_order(conn, id),
         {:ok, project_id, owner_id} <- deliverable_project_owner(order),
         {:ok, %{} = project} <-
           Outage.read(fn ->
             ProjectPackageController.read_package(project_id,
               actor: %Human{human_account_id: owner_id}
             )
           end) do
      conn
      |> put_resp_header("x-package-sha256", project.package_sha256)
      |> ProjectPackageController.send_package(project)
    else
      {:not_delivered, state} ->
        ExactResponse.send_error(
          conn,
          409,
          :package_not_delivered,
          "This Skill Uplift order is currently #{state}; the package is not ready to download yet.",
          "Poll status_url until state is delivered, then retry GET #{package_url(conn, id)}."
        )

      {:ok, nil} ->
        ExactResponse.send_error(
          conn,
          404,
          :package_not_found,
          "The delivered package for this order could not be found.",
          "Check your account Projects page or contact build@regents.sh with your order_id."
        )

      error ->
        send_status_auth_error(conn, error)
    end
  end

  defp authorize_status_order(conn, id) do
    with {:ok, token} <- extract_status_token(conn),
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

  defp deliverable_project_owner(%{
         state: :delivered,
         delivered_project_id: project_id,
         human_account_id: owner_id
       })
       when is_binary(project_id) and is_integer(owner_id),
       do: {:ok, project_id, owner_id}

  defp deliverable_project_owner(%{state: state}), do: {:not_delivered, state}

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
         replay_keys = build_x402_replay_keys(requirement["network"], payer, nonce, payment),
         :ok <- claim_replay_keys(replay_keys, material.sha256) do
      verify_and_settle_x402(conn, %{
        payment: payment,
        rail: rail,
        payer: payer,
        treasury: treasury,
        requirement: requirement,
        payment_required: payment_required,
        mpp_challenges: mpp_challenges,
        replay_keys: replay_keys,
        material: material,
        buyer_attrs: buyer_attrs
      })
    else
      {:payment_invalid, reason} ->
        send_payment_rejected(conn, payment_required, mpp_challenges, treasury, material, reason)

      :payment_replayed ->
        send_replay_conflict(
          conn,
          "This x402 payment authorization has already been submitted.",
          "Do not resubmit the same signed authorization. Sign a new EIP-3009 nonce for a new order."
        )

      :replay_cache_unavailable ->
        send_replay_cache_unavailable(conn)
    end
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

  # Once settlement is attempted, NEVER release the replay claim: on success,
  # refusal after dispatch, or ambiguous timeout, the claim stays held so
  # retries cannot double-settle the same authorization.
  defp settle_and_create_x402_order(conn, ctx) do
    %{
      payment: payment,
      rail: rail,
      payer: payer,
      treasury: treasury,
      requirement: requirement,
      payment_required: payment_required,
      mpp_challenges: mpp_challenges,
      material: material,
      buyer_attrs: buyer_attrs
    } = ctx

    case facilitator_settle(rail, payment, requirement) do
      {:ok, %{status: status, body: %{"success" => true, "transaction" => tx_hash} = settle_body}}
      when status in 200..299 and is_binary(tx_hash) and tx_hash != "" ->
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

        create_settled_order(
          conn,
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
          material,
          buyer_attrs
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

      {:ok, %{status: status, body: %{"success" => false} = body}} when status in 200..299 ->
        reason = refusal_message(body["errorReason"], "Payment settlement was rejected.")
        send_payment_rejected(conn, payment_required, mpp_challenges, treasury, material, reason)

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

  # --- MPP payment pipeline (Tempo & Arc) ---

  defp handle_mpp_submission(
         conn,
         raw_token,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs
       ) do
    case PaymentRails.decode_and_verify_mpp_credential(raw_token, treasury, mpp_secret()) do
      {:error, reason} ->
        send_payment_rejected(conn, payment_required, mpp_challenges, treasury, material, reason)

      {:ok, %{payload_type: :hash} = cred} ->
        verify_and_record_mpp_hash(
          conn,
          cred,
          treasury,
          payment_required,
          mpp_challenges,
          material,
          buyer_attrs
        )

      {:ok, %{payload_type: :transaction} = cred} ->
        broadcast_and_record_mpp_tx(
          conn,
          cred,
          treasury,
          payment_required,
          mpp_challenges,
          material,
          buyer_attrs
        )
    end
  end

  defp verify_and_record_mpp_hash(
         conn,
         cred,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs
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
          buyer_attrs
        )

      {:error, reason} ->
        handle_rpc_verification_error(
          conn,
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
         cred,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs
       ) do
    raw_tx_digest = Base.encode16(:crypto.hash(:sha256, cred.raw_tx), case: :lower)
    raw_tx_key = "mpp:rawtx:#{cred.network}:#{raw_tx_digest}"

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
        {rpc_url, chain_id} =
          case cred.method do
            "tempo" -> {PaymentRails.tempo_rpc_url(), PaymentRails.tempo_chain_id()}
            "arc" -> {PaymentRails.arc_rpc_url(), PaymentRails.arc_chain_id()}
          end

        case PaymentRails.broadcast_and_fetch_receipt(rpc_url, chain_id, cred.raw_tx) do
          {:ok, tx_hash, receipt} ->
            verify_res =
              case cred.method do
                "tempo" -> PaymentRails.verify_tempo_receipt(tx_hash, receipt, treasury)
                "arc" -> PaymentRails.verify_arc_receipt(tx_hash, receipt, treasury)
              end

            case verify_res do
              {:ok, verified} ->
                finalize_onchain_order(
                  conn,
                  verified,
                  treasury,
                  cred.challenge_id,
                  material,
                  buyer_attrs
                )

              {:error, reason} ->
                handle_rpc_verification_error(
                  conn,
                  cred.method,
                  reason,
                  payment_required,
                  mpp_challenges,
                  treasury,
                  material
                )
            end

          {:error, :wrong_chain_id} = err ->
            release_replay_keys([raw_tx_key])

            handle_rpc_verification_error(
              conn,
              cred.method,
              elem(err, 1),
              payment_required,
              mpp_challenges,
              treasury,
              material
            )

          {:error, {:rpc_error, _}} ->
            release_replay_keys([raw_tx_key])

            send_payment_rejected(
              conn,
              payment_required,
              mpp_challenges,
              treasury,
              material,
              "The #{rail_label(cred.method)} RPC node rejected the signed transaction."
            )

          {:error, :receipt_timeout} ->
            # Keep raw_tx_key held so retries cannot double-broadcast.
            ExactResponse.send_error(
              conn,
              502,
              :settlement_uncertain,
              "The #{rail_label(cred.method)} transaction was broadcast but did not return a confirmed receipt in time.",
              "Do not send another payment. Once confirmed, retry with payload type \"hash\" and the transaction hash."
            )

          {:error, reason} ->
            handle_rpc_verification_error(
              conn,
              cred.method,
              reason,
              payment_required,
              mpp_challenges,
              treasury,
              material
            )
        end
    end
  end

  # --- Direct Arc on-chain proof pipeline (X-Arc-Tx-Hash / JSON arc_tx_hash) ---

  defp handle_arc_tx_submission(
         conn,
         raw_hash,
         treasury,
         payment_required,
         mpp_challenges,
         material,
         buyer_attrs
       ) do
    case PaymentRails.verify_arc_hash(raw_hash, treasury) do
      {:ok, verified} ->
        finalize_onchain_order(conn, verified, treasury, nil, material, buyer_attrs)

      {:error, reason} ->
        handle_rpc_verification_error(
          conn,
          "arc",
          reason,
          payment_required,
          mpp_challenges,
          treasury,
          material
        )
    end
  end

  defp finalize_onchain_order(conn, verified, treasury, challenge_id, material, buyer_attrs) do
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
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "RPC chain ID mismatch: expected #{label} mainnet."
        )

      :invalid_tx_hash ->
        send_payment_rejected(
          conn,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Transaction hash must be a 0x-prefixed 32-byte hex string."
        )

      :tx_not_found ->
        send_payment_rejected(
          conn,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Transaction receipt was not found on #{label}."
        )

      :tx_reverted ->
        send_payment_rejected(
          conn,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Payment transaction reverted on #{label}."
        )

      :block_too_old ->
        send_payment_rejected(
          conn,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Payment transaction block is older than 24 hours."
        )

      :invalid_block_timestamp ->
        send_payment_rejected(
          conn,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "Could not verify block timestamp for this transaction on #{label}."
        )

      :transfer_not_found ->
        send_payment_rejected(
          conn,
          payment_required,
          mpp_challenges,
          treasury,
          material,
          "No qualifying >= $#{SkillsX402Promo.price_usdc()} transfer to the Techtree treasury was found in that #{label} transaction."
        )

      _other ->
        send_payment_rejected(
          conn,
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
        order = maybe_publish_initial_fileverse(order, material)

        status_token =
          Phoenix.Token.sign(RegentsWeb.Endpoint, @status_token_salt, %{
            order_id: order.id,
            payer_wallet: order.payer_wallet
          })

        {receipt_header_name, receipt_header_value} = settlement.receipt_header

        conn
        |> put_resp_header(receipt_header_name, receipt_header_value)
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_header("vary", "Authorization")
        |> put_status(201)
        |> json(%{
          order_id: order.id,
          offer: order.offer,
          state: order.state,
          preferred_model: order.preferred_model,
          collateral_urls: order.collateral_urls || [],
          payment_rail: settlement.rail,
          payment_network: settlement.network,
          payment_asset: settlement.asset,
          payment_reference: order.payment_reference,
          payer_wallet: order.payer_wallet,
          agent_wallet: order.agent_wallet,
          treasury_wallet: order.treasury_wallet,
          payment_transaction_hash: order.payment_transaction_hash,
          material_sha256: order.material_sha256,
          material_size: order.material_size,
          initial_output_url: order.input_fileverse_url,
          input_fileverse_ddoc_id: order.input_fileverse_ddoc_id,
          input_fileverse_url: order.input_fileverse_url,
          input_fileverse_sync_status: order.input_fileverse_sync_status,
          paid_at: order.paid_at,
          status_url: status_url(conn, order.id),
          status_token: status_token,
          promo: current_slot_summary(),
          refund_policy: refund_policy()
        })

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

  # --- Archive & buyer input validation (runs BEFORE 402, facilitator, or RPC) ---

  defp validate_archive(params) do
    encoded = params["material_archive_base64"]

    cond do
      not is_binary(encoded) or encoded == "" ->
        {:unprocessable, :missing_materials, "material_archive_base64 is required.",
         "Pack SKILL.md beside cases/ (at least 3 JSON cases) and optional references/ or collateral/ into a <= 5 MiB .tar.gz and base64-encode it."}

      byte_size(encoded) > @max_intake_base64 ->
        {:unprocessable, :materials_too_large, "The material archive is over 5 MB.",
         "Reduce the .tar.gz archive to 5 MiB or less before base64-encoding."}

      true ->
        with {:ok, bytes} <- decode_base64_archive(encoded),
             {:ok, inspection} <- check_skills_archive(bytes),
             :ok <- check_optional_sha256(params["material_sha256"], inspection.sha256) do
          {:ok, Map.put(inspection, :bytes, bytes)}
        end
    end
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

  defp check_skills_archive(bytes) do
    case Package.inspect_skills_intake(bytes) do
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

  defp validate_buyer_fields(params, material) do
    with {:ok, attrs} <- collect_optional_text_fields(params),
         {:ok, attrs} <- validate_optional_request_id(params["request_id"], attrs),
         {:ok, preferred_model} <- validate_preferred_model(params["preferred_model"]),
         {:ok, collateral_urls} <-
           validate_collateral_urls(params["collateral_urls"], material.has_collateral_files?) do
      {:ok,
       attrs
       |> Map.put(:preferred_model, preferred_model)
       |> Map.put(:collateral_urls, collateral_urls)}
    end
  end

  defp validate_preferred_model(raw) do
    case SkillsX402Promo.validate_preferred_model(raw) do
      {:ok, model} -> {:ok, model}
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

  defp resolve_recipient_account(conn) do
    case {recipient_human_account_id(conn.assigns), recipient_agent_wallet(conn.assigns)} do
      {id, wallet} when is_integer(id) -> {:ok, conn, id, wallet}
      {nil, _} -> :recipient_account_required
    end
  end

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
        "material_archive_base64" =>
          "<base64-encoded <=5 MiB .tar.gz with SKILL.md, cases/, and optional references/ or collateral/>",
        "preferred_model" => "qwen3-4b",
        "collateral_urls" => ["https://docs.example.com/skill-guide"],
        "title" => "Improve a Skill (Promo)"
      },
      input_schema: %{
        "type" => "object",
        "required" => ["material_archive_base64", "preferred_model"],
        "properties" => %{
          "material_archive_base64" => %{"type" => "string"},
          "material_sha256" => %{"type" => "string"},
          "preferred_model" => %{
            "type" => "string",
            "enum" => SkillsX402Promo.supported_model_ids()
          },
          "collateral_urls" => %{
            "oneOf" => [
              %{"type" => "string", "const" => "none"},
              %{"type" => "array", "items" => %{"type" => "string", "format" => "uri"}}
            ]
          },
          "title" => %{"type" => "string"},
          "success" => %{"type" => "string"},
          "customer_company" => %{"type" => "string"},
          "customer_contact_name" => %{"type" => "string"},
          "customer_contact_email" => %{"type" => "string"}
        }
      },
      output: [
        type: "json",
        example: %{
          "order_id" => "00000000-0000-4000-8000-000000000000",
          "offer" => @offer,
          "state" => "paid",
          "preferred_model" => "qwen3-4b",
          "initial_output_url" => "https://ddocs.new/...",
          "status_url" => "https://regents.sh/api/v1/techtree/skills/uplift/...",
          "status_token" => "<signed-token>"
        }
      ]
    )
  end

  defp send_payment_required(conn, payment_required, mpp_challenges, treasury, material, promo) do
    {:ok, encoded} = PaymentRequired.encode(payment_required)

    conn
    |> put_resp_header("payment-required", encoded)
    |> put_mpp_challenge_headers(mpp_challenges)
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("vary", "Authorization")
    |> put_status(402)
    |> json(%{
      status: "payment_required",
      offer: @offer,
      price_usdc: SkillsX402Promo.price_usdc(),
      price_atomic: SkillsX402Promo.price_atomic(),
      promo: promo,
      material_sha256: material.sha256,
      material_size: material.size,
      payment_required: payment_required,
      mpp_challenges: serialize_mpp_challenges(mpp_challenges),
      rails: PaymentRails.discovery_rails(treasury),
      refund_policy: refund_policy()
    })
  end

  defp send_payment_rejected(conn, payment_required, mpp_challenges, treasury, material, reason) do
    rejected_terms = Map.put(payment_required, "error", reason)
    {:ok, encoded} = PaymentRequired.encode(rejected_terms)

    conn
    |> put_resp_header("payment-required", encoded)
    |> put_mpp_challenge_headers(mpp_challenges)
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("vary", "Authorization")
    |> put_status(402)
    |> json(%{
      status: "payment_required",
      error: %{
        code: "payment_rejected",
        message: reason,
        hint:
          "Retry with PAYMENT-SIGNATURE (Base or Arc x402 v2), Authorization: Payment (Tempo or Arc MPP), or X-Arc-Tx-Hash (Arc Mainnet USDC)."
      },
      offer: @offer,
      price_usdc: SkillsX402Promo.price_usdc(),
      price_atomic: SkillsX402Promo.price_atomic(),
      promo: current_slot_summary(),
      material_sha256: material.sha256,
      material_size: material.size,
      payment_required: rejected_terms,
      mpp_challenges: serialize_mpp_challenges(mpp_challenges),
      rails: PaymentRails.discovery_rails(treasury),
      refund_policy: refund_policy()
    })
  end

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

    %{
      order_id: order.id,
      offer: order.offer,
      lane: order.lane,
      title: order.title,
      success: order.success,
      state: order.state,
      preferred_model: order.preferred_model,
      collateral_urls: order.collateral_urls || [],
      live_progress: order.live_progress || %{},
      payer_wallet: order.payer_wallet,
      agent_wallet: order.agent_wallet,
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
    delivered? = order.state == :delivered and is_binary(order.delivered_project_id)

    %{
      verdict: customer_verdict(order),
      handoff_explanation: if(order.state == :delivered, do: order.handoff_explanation),
      delivered_project_id: order.delivered_project_id,
      delivered_at: order.delivered_at,
      package_download_url: if(delivered?, do: package_url(conn, order.id)),
      account_package_url:
        if(delivered?,
          do:
            "#{RegentsWeb.Endpoint.url()}/api/v1/techtree/account/projects/#{order.delivered_project_id}/package"
        ),
      browser_download_url:
        if(delivered?,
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
      required_files: ["SKILL.md", "cases/<id>.json (at least 3 distinct prompts)"],
      optional_folders: ["references/", "collateral/"],
      case_schema: %{
        prompt: "string",
        answer: "string (no surrounding whitespace)",
        wrong: "string (must differ from answer)"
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
    if String.ends_with?(conn.request_path || "", "/uplift") do
      url(~p"/api/v1/techtree/skills/uplift")
    else
      url(~p"/api/v1/techtree/skills/uplift/x402")
    end
  end

  defp status_url(conn, order_id) do
    if String.ends_with?(conn.request_path || "", "/uplift") or
         String.contains?(conn.request_path || "", "/uplift/#{order_id}") do
      url(~p"/api/v1/techtree/skills/uplift/#{order_id}")
    else
      url(~p"/api/v1/techtree/skills/uplift/x402/#{order_id}")
    end
  end

  defp package_url(conn, order_id) do
    if String.contains?(conn.request_path || "", "/uplift/x402") do
      url(~p"/api/v1/techtree/skills/uplift/x402/#{order_id}/package")
    else
      url(~p"/api/v1/techtree/skills/uplift/#{order_id}/package")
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

  defp extract_status_token(conn) do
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
            :unauthorized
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

  defp refusal_message("invalid_exact_evm_signature", _fallback),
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
