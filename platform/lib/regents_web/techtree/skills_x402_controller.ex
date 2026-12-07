defmodule RegentsWeb.Techtree.SkillsX402Controller do
  @moduledoc """
  Call-less x402 v2 Skill Uplift endpoints (`skills-pilot-x402-v1`):

  - `GET  /api/v1/techtree/skills/uplift/x402` — Public x402 v2 discovery and
    Bazaar metadata (`$149.00 USDC` on Base, archive requirements, refund policy,
    and 2-step HTTP instructions).
  - `POST /api/v1/techtree/skills/uplift/x402` — Validates the Skill archive
    FIRST (`422` at `$0` cost), issues an x402 v2 `402 Payment Required`
    challenge when unpaid, or verifies/settles via the configured x402
    facilitator with atomic ETS replay protection and creates an immediately
    `:paid` `"skills-pilot-x402-v1"` order ready for `OrderBridge` pickup.
  - `GET  /api/v1/techtree/skills/uplift/x402/:id` — Private order status read
    authenticated by the signed `status_token` returned on `201 Created`.
  """

  use RegentsWeb, :controller

  alias RegentPayments.USDC
  alias Regents.Chain.Address
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Offer, Order, PilotInvoice}
  alias Regents.Techtree.Projects.Package
  alias RegentsWeb.ClientAddress
  alias RegentsWeb.Techtree.{ExactResponse, Outage}
  alias X402.Extensions.Bazaar
  alias X402.Extensions.PaymentIdentifier.ETSCache
  alias X402.PaymentRequired
  alias X402.PaymentResponse
  alias X402.PaymentSignature
  alias X402.Scheme.ExactEVM

  @offer "skills-pilot-x402-v1"
  @price_usdc "149.00"
  @price_atomic "149000000"
  @diagnostic_fee_usdc "20.00"
  @no_gain_refund_usdc "129.00"
  @failure_refund_usdc "149.00"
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
  @expose_headers "PAYMENT-REQUIRED, PAYMENT-RESPONSE, X-PAYMENT-RESPONSE"
  @description "Techtree Call-Less Skill Uplift ($149 USDC max; $20 diagnostic cap / $129 refund if no verified gain)"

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
      "Payment-Signature, X-Payment, Authorization, X-Order-Status-Token, Content-Type"
    )
    |> put_resp_header("access-control-max-age", "600")
    |> put_resp_header("vary", "Origin, Access-Control-Request-Headers")
    |> send_resp(:no_content, "")
  end

  def discovery(conn, _params) do
    treasury = PilotInvoice.treasury()
    endpoint = resource_url(conn)

    body = %{
      available: not is_nil(treasury),
      offer: @offer,
      lane: "skills",
      x402_version: 2,
      scheme: "exact",
      price_usdc: @price_usdc,
      price_atomic: @price_atomic,
      network: USDC.network(),
      asset: USDC.asset(),
      pay_to: treasury,
      signing_domain: USDC.signing_domain(),
      max_timeout_seconds: @max_timeout_seconds,
      endpoint: endpoint,
      archive_requirements: archive_requirements(),
      refund_policy: refund_policy(),
      bazaar: bazaar_extension(),
      instructions: %{
        step_1: %{
          method: "POST",
          url: endpoint,
          description:
            "Send JSON with material_archive_base64 (and optional material_sha256, title, success) without payment headers to validate the Skill archive at $0 cost and receive HTTP 402 with the PAYMENT-REQUIRED header."
        },
        step_2: %{
          method: "POST",
          url: endpoint,
          description:
            "Sign the exact EIP-3009 Base USDC authorization for 149000000 atomic units ($149.00 USDC) to pay_to and retry the same POST with PAYMENT-SIGNATURE (or X-PAYMENT header / JSON payment field) to settle and receive HTTP 201 with PAYMENT-RESPONSE, order_id, status_url, and status_token."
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
         {:ok, buyer_attrs} <- validate_buyer_fields(params) do
      requirement = build_requirement(treasury)
      payment_required = build_payment_required(conn, requirement)

      case extract_payment(conn, params) do
        nil ->
          send_payment_required(conn, payment_required, material)

        raw_payment ->
          handle_paid_submission(
            conn,
            raw_payment,
            treasury,
            requirement,
            payment_required,
            material,
            buyer_attrs
          )
      end
    else
      {:rate_limited, retry_after} ->
        conn
        |> put_resp_header("retry-after", Integer.to_string(retry_after))
        |> ExactResponse.send_error(
          429,
          :rate_limited,
          "Too many x402 Skill Uplift requests from this address.",
          "Wait #{retry_after} seconds and try again."
        )

      :treasury_unconfigured ->
        ExactResponse.send_error(
          conn,
          503,
          :x402_not_configured,
          "Call-less x402 Skill Uplift payments are not configured on this host.",
          "Configure TECHTREE_SKILLS_PILOT_TREASURY or use GET /api/v1/techtree/skills/uplift/x402 to check availability."
        )

      {:unprocessable, code, message, hint} ->
        ExactResponse.send_error(conn, 422, code, message, hint)
    end
  end

  def show(conn, %{"id" => id}) do
    conn =
      conn
      |> ExactResponse.put_api_headers()
      |> put_cors_headers()

    with {:ok, token} <- extract_status_token(conn),
         {:ok, %{order_id: token_order_id, payer_wallet: token_payer}} <-
           verify_status_token(token),
         {:ok, uuid} <- cast_uuid(id),
         true <- token_order_id == uuid,
         {:ok, order} <- fetch_x402_order(uuid),
         true <-
           is_binary(order.payer_wallet) and
             String.downcase(token_payer) == String.downcase(order.payer_wallet) do
      conn
      |> put_resp_header("cache-control", "no-store")
      |> json(serialize_status(order))
    else
      :unauthorized ->
        ExactResponse.send_error(
          conn,
          401,
          :unauthorized,
          "A valid order status token is required.",
          "Send Authorization: Bearer <status_token> or x-order-status-token from your 201 Created receipt."
        )

      false ->
        ExactResponse.send_error(
          conn,
          401,
          :unauthorized,
          "That status token does not authorize this order.",
          "Use the status_token returned when this order was created."
        )

      :not_found ->
        ExactResponse.send_error(
          conn,
          404,
          :order_not_found,
          "No x402 Skill Uplift order has that id.",
          "Check the order_id returned in your 201 Created receipt."
        )

      :database_down ->
        unavailable(conn)
    end
  end

  # Payment processing pipeline

  defp handle_paid_submission(
         conn,
         raw_payment,
         treasury,
         requirement,
         payment_required,
         material,
         buyer_attrs
       ) do
    with {:ok, payment, payer, nonce} <- validate_payment(raw_payment, requirement, treasury),
         replay_keys = build_replay_keys(payer, nonce, payment),
         :ok <- claim_replay_keys(replay_keys, material.sha256) do
      verify_and_settle(
        conn,
        payment,
        payer,
        treasury,
        requirement,
        payment_required,
        replay_keys,
        material,
        buyer_attrs
      )
    else
      {:payment_invalid, reason} ->
        send_payment_rejected(conn, payment_required, material, reason)

      :payment_replayed ->
        ExactResponse.send_error(
          conn,
          409,
          :payment_replayed,
          "This x402 payment authorization has already been submitted.",
          "Do not resubmit the same signed authorization. Sign a new EIP-3009 nonce for a new order."
        )

      :replay_cache_unavailable ->
        ExactResponse.send_error(
          conn,
          503,
          :replay_guard_unavailable,
          "The x402 replay protection store is temporarily unavailable.",
          "No payment was settled. Retry in a moment."
        )
    end
  end

  defp verify_and_settle(
         conn,
         payment,
         payer,
         treasury,
         requirement,
         payment_required,
         replay_keys,
         material,
         buyer_attrs
       ) do
    case facilitator_verify(payment, requirement) do
      {:ok, %{status: status, body: %{"isValid" => true}}} when status in 200..299 ->
        settle_and_create_order(
          conn,
          payment,
          payer,
          treasury,
          requirement,
          payment_required,
          material,
          buyer_attrs
        )

      {:ok, %{status: status, body: %{"isValid" => false} = body}} when status in 200..299 ->
        release_replay_keys(replay_keys)
        reason = refusal_message(body["invalidReason"], "Payment verification was rejected.")
        send_payment_rejected(conn, payment_required, material, reason)

      _error ->
        release_replay_keys(replay_keys)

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
  defp settle_and_create_order(
         conn,
         payment,
         payer,
         treasury,
         requirement,
         payment_required,
         material,
         buyer_attrs
       ) do
    case facilitator_settle(payment, requirement) do
      {:ok, %{status: status, body: %{"success" => true, "transaction" => tx_hash} = settle_body}}
      when status in 200..299 and is_binary(tx_hash) and tx_hash != "" ->
        create_settled_order(
          conn,
          payer,
          treasury,
          tx_hash,
          settle_body,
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
        send_payment_rejected(conn, payment_required, material, reason)

      _unclear ->
        ExactResponse.send_error(
          conn,
          502,
          :settlement_uncertain,
          "The x402 facilitator did not return a clear settlement receipt.",
          "Do not pay again before checking Base on-chain settlement for this authorization."
        )
    end
  end

  defp create_settled_order(
         conn,
         payer,
         treasury,
         tx_hash,
         settle_body,
         material,
         buyer_attrs
       ) do
    order_attrs =
      buyer_attrs
      |> Map.merge(%{
        payer_wallet: payer,
        treasury_wallet: treasury,
        payment_transaction_hash: String.downcase(tx_hash),
        material_archive: material.bytes,
        material_sha256: material.sha256,
        material_size: material.size
      })
      |> maybe_put_signed_in_human(conn)

    case Outage.read(fn -> Factory.open_x402_skills_order(order_attrs) end) do
      {:ok, {:ok, order}} ->
        status_token =
          Phoenix.Token.sign(RegentsWeb.Endpoint, @status_token_salt, %{
            order_id: order.id,
            payer_wallet: order.payer_wallet
          })

        payment_response =
          settle_body
          |> Map.put("success", true)
          |> Map.put("transaction", tx_hash)
          |> Map.put_new("network", USDC.network())
          |> Map.put_new("payer", payer)

        {:ok, encoded_response} = PaymentResponse.encode(payment_response)

        conn
        |> put_resp_header("payment-response", encoded_response)
        |> put_resp_header("cache-control", "no-store")
        |> put_status(201)
        |> json(%{
          order_id: order.id,
          offer: order.offer,
          state: order.state,
          payer_wallet: order.payer_wallet,
          treasury_wallet: order.treasury_wallet,
          payment_transaction_hash: order.payment_transaction_hash,
          material_sha256: order.material_sha256,
          material_size: order.material_size,
          paid_at: order.paid_at,
          status_url: url(~p"/api/v1/techtree/skills/uplift/x402/#{order.id}"),
          status_token: status_token,
          refund_policy: refund_policy()
        })

      {:ok, {:error, reason}} ->
        ExactResponse.send_error(
          conn,
          409,
          :order_creation_failed,
          Factory.format_error(reason, "Settled payment could not create an order."),
          "Contact build@regents.sh with payment_transaction_hash #{tx_hash}."
        )

      :database_down ->
        unavailable(conn)
    end
  end

  # Payment validation & replay guard helpers

  defp extract_payment(conn, params) do
    case first_non_empty_header(conn, ["payment-signature", "x-payment"]) do
      nil ->
        case params["payment"] do
          value when is_binary(value) ->
            trimmed = String.trim(value)
            if trimmed == "", do: nil, else: trimmed

          %{} = map when map_size(map) > 0 ->
            map

          _ ->
            nil
        end

      header_value ->
        header_value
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

  defp validate_payment(raw_payment, requirement, treasury) do
    with {:ok, payment} <- decode_and_match_signature(raw_payment, requirement),
         {:ok, payer, nonce} <- validate_evm_authorization(payment, treasury),
         :ok <- run_exact_evm_precheck(payment, requirement) do
      {:ok, payment, payer, nonce}
    end
  end

  defp decode_and_match_signature(raw, requirement) when is_binary(raw) do
    case PaymentSignature.decode_and_validate(raw, requirement) do
      {:ok, payment} -> {:ok, payment}
      {:error, :no_matching_requirements} -> {:payment_invalid, "Payment terms do not match."}
      {:error, _} -> {:payment_invalid, "Invalid x402 v2 payment signature payload."}
    end
  end

  defp decode_and_match_signature(raw, requirement) when is_map(raw) do
    case PaymentSignature.validate(raw, requirement) do
      {:ok, payment} -> {:ok, payment}
      {:error, :no_matching_requirements} -> {:payment_invalid, "Payment terms do not match."}
      {:error, _} -> {:payment_invalid, "Invalid x402 v2 payment signature payload."}
    end
  end

  defp decode_and_match_signature(_, _),
    do: {:payment_invalid, "Invalid x402 v2 payment signature payload."}

  defp validate_evm_authorization(payment, treasury) do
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
         true <- value == @price_atomic,
         true <- is_binary(nonce) and Regex.match?(@nonce_pattern, nonce) do
      {:ok, payer, String.downcase(nonce)}
    else
      _ ->
        {:payment_invalid,
         "Payment authorization must be an exact Base USDC EIP-3009 transfer of #{@price_atomic} atomic units to the Techtree treasury from a distinct payer wallet."}
    end
  end

  defp run_exact_evm_precheck(payment, requirement) do
    case ExactEVM.precheck(payment, requirement, []) do
      :ok ->
        :ok

      {:error, {:precheck_failed, :pay_to_mismatch}} ->
        {:payment_invalid, "Payment authorization pays a different wallet than the treasury."}

      {:error, {:precheck_failed, :amount_mismatch}} ->
        {:payment_invalid, "Payment authorization amount does not equal #{@price_atomic}."}

      {:error, {:precheck_failed, :authorization_expired}} ->
        {:payment_invalid, "Payment authorization has expired."}

      {:error, {:precheck_failed, :authorization_not_yet_valid}} ->
        {:payment_invalid, "Payment authorization is not valid yet."}

      {:error, _} ->
        {:payment_invalid, "Payment authorization failed precheck."}
    end
  end

  defp build_replay_keys(payer, nonce, payment) do
    base = ["skills_x402:eip3009:#{payer}:#{nonce}"]

    case get_in(payment, ["extensions", "payment-identifier", "info", "id"]) do
      pid when is_binary(pid) and byte_size(pid) in 1..256 ->
        base ++ ["skills_x402:pid:#{pid}"]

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

  defp facilitator_verify(payment, requirement) do
    facilitator = configured_facilitator()

    if is_atom(facilitator) and Code.ensure_loaded?(facilitator) and
         function_exported?(facilitator, :verify, 2) do
      facilitator.verify(payment, requirement)
    else
      X402.Facilitator.verify(facilitator, payment, requirement)
    end
  catch
    :exit, reason -> {:error, {:facilitator_exit, reason}}
  end

  defp facilitator_settle(payment, requirement) do
    facilitator = configured_facilitator()

    if is_atom(facilitator) and Code.ensure_loaded?(facilitator) and
         function_exported?(facilitator, :settle, 2) do
      facilitator.settle(payment, requirement)
    else
      X402.Facilitator.settle(facilitator, payment, requirement)
    end
  catch
    :exit, reason -> {:error, {:facilitator_exit, reason}}
  end

  defp configured_facilitator do
    Application.get_env(:regents, :techtree_x402_facilitator, RegentPayments.Facilitator)
  end

  # Archive & buyer input validation (runs BEFORE 402 or facilitator)

  defp validate_archive(params) do
    encoded = params["material_archive_base64"]

    cond do
      not is_binary(encoded) or encoded == "" ->
        {:unprocessable, :missing_materials, "material_archive_base64 is required.",
         "Pack SKILL.md beside cases/ (at least 3 JSON cases) into a <= 5 MiB .tar.gz and base64-encode it."}

      byte_size(encoded) > @max_intake_base64 ->
        {:unprocessable, :materials_too_large, "The material archive is over 5 MB.",
         "Reduce the .tar.gz archive to 5 MiB or less before base64-encoding."}

      true ->
        with {:ok, bytes} <- decode_base64_archive(encoded),
             {:ok, %{sha256: sha, size: size}} <- check_skills_archive(bytes),
             :ok <- check_optional_sha256(params["material_sha256"], sha) do
          {:ok, %{bytes: bytes, sha256: sha, size: size}}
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
    case Package.check_intake_archive(bytes, :skills_pilot) do
      {:ok, %{sha256: sha, size: size}} ->
        {:ok, %{sha256: sha, size: size}}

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

  defp validate_buyer_fields(params) do
    with {:ok, attrs} <- collect_optional_text_fields(params),
         {:ok, attrs} <- validate_optional_request_id(params["request_id"], attrs) do
      {:ok, attrs}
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

  defp maybe_put_signed_in_human(attrs, conn) do
    case conn.assigns do
      %{actor: %{human_account_id: id}} when is_integer(id) ->
        Map.put(attrs, :human_account_id, id)

      %{current_human: %{id: id}} when is_integer(id) ->
        Map.put(attrs, :human_account_id, id)

      _ ->
        attrs
    end
  end

  # x402 terms, challenge & serialization helpers

  defp build_requirement(treasury) do
    %{
      "scheme" => "exact",
      "network" => USDC.network(),
      "amount" => @price_atomic,
      "asset" => USDC.asset(),
      "payTo" => treasury,
      "maxTimeoutSeconds" => @max_timeout_seconds,
      "extra" => USDC.signing_domain()
    }
  end

  defp build_payment_required(conn, requirement) do
    %{
      "x402Version" => 2,
      "error" => "Payment is required to submit a Techtree Skill Uplift order.",
      "resource" => %{
        "url" => resource_url(conn),
        "description" => @description,
        "mimeType" => "application/json"
      },
      "accepts" => [requirement],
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
        "material_archive_base64" => "<base64-encoded <=5 MiB .tar.gz with SKILL.md and cases/>",
        "title" => "Improve a Skill (x402)"
      },
      input_schema: %{
        "type" => "object",
        "required" => ["material_archive_base64"],
        "properties" => %{
          "material_archive_base64" => %{"type" => "string"},
          "material_sha256" => %{"type" => "string"},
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
          "status_url" => "https://regents.sh/api/v1/techtree/skills/uplift/x402/...",
          "status_token" => "<signed-token>"
        }
      ]
    )
  end

  defp send_payment_required(conn, payment_required, material) do
    {:ok, encoded} = PaymentRequired.encode(payment_required)

    conn
    |> put_resp_header("payment-required", encoded)
    |> put_resp_header("cache-control", "no-store")
    |> put_status(402)
    |> json(%{
      status: "payment_required",
      offer: @offer,
      price_usdc: @price_usdc,
      price_atomic: @price_atomic,
      material_sha256: material.sha256,
      material_size: material.size,
      payment_required: payment_required,
      refund_policy: refund_policy()
    })
  end

  defp send_payment_rejected(conn, payment_required, material, reason) do
    rejected_terms = Map.put(payment_required, "error", reason)
    {:ok, encoded} = PaymentRequired.encode(rejected_terms)

    conn
    |> put_resp_header("payment-required", encoded)
    |> put_resp_header("cache-control", "no-store")
    |> put_status(402)
    |> json(%{
      status: "payment_required",
      error: %{
        code: "payment_rejected",
        message: reason,
        hint:
          "Sign payment_required.accepts[0] with your Base USDC wallet and retry with PAYMENT-SIGNATURE."
      },
      offer: @offer,
      price_usdc: @price_usdc,
      price_atomic: @price_atomic,
      material_sha256: material.sha256,
      material_size: material.size,
      payment_required: rejected_terms,
      refund_policy: refund_policy()
    })
  end

  defp serialize_status(order) do
    refund_info = PilotInvoice.refund(order)

    refund_status =
      cond do
        not is_nil(order.refunded_at) -> "refunded"
        not is_nil(refund_info) -> "due"
        true -> "none"
      end

    %{
      order_id: order.id,
      offer: order.offer,
      lane: order.lane,
      title: order.title,
      success: order.success,
      state: order.state,
      payer_wallet: order.payer_wallet,
      treasury_wallet: order.treasury_wallet,
      payment_transaction_hash: order.payment_transaction_hash,
      material_sha256: order.material_sha256,
      material_size: order.material_size,
      accepted_max_usdc: format_cents_usdc(order.accepted_max_cents),
      diagnostic_fee_usdc: format_cents_usdc(order.diagnostic_fee_cents),
      amount_due_usdc: format_cents_usdc(order.amount_due_cents),
      paid_at: order.paid_at,
      started_at: order.started_at,
      claimed_at: order.claimed_at,
      delivered_at: order.delivered_at,
      delivery: %{
        verdict: customer_verdict(order),
        handoff_explanation: if(order.state == :delivered, do: order.handoff_explanation),
        delivered_project_id: order.delivered_project_id,
        delivered_at: order.delivered_at
      },
      refund: %{
        status: refund_status,
        refund_usdc: format_cents_usdc(order.refund_cents),
        refund_transaction_hash: order.refund_transaction_hash,
        refunded_at: order.refunded_at,
        recipient: order.payer_wallet
      },
      refund_policy: refund_policy()
    }
  end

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
      required_files: ["SKILL.md", "cases/<id>.json (at least 3 distinct prompts)"],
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
      prepaid_max_usdc: @price_usdc,
      diagnostic_fee_usdc: @diagnostic_fee_usdc,
      no_gain_refund_usdc: @no_gain_refund_usdc,
      failure_refund_usdc: @failure_refund_usdc,
      refund_recipient: "payer_wallet",
      terms: Offer.skills_x402_terms()
    }
  end

  defp resource_url(_conn) do
    url(~p"/api/v1/techtree/skills/uplift/x402")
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
       do: "The wallet does not hold enough USDC on Base for this $149.00 payment."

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
      "x402 Skill Uplift orders could not be reached right now.",
      "Try again in a moment."
    )
  end
end
