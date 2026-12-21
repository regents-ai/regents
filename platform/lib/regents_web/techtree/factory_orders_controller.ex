defmodule RegentsWeb.Techtree.FactoryOrdersController do
  @moduledoc """
  Operator-authenticated HTTP bridge endpoints for `uplift-factory`'s
  `UpliftFactory.Factory.OrderBridge`:

  - `GET  /api/v1/techtree/factory/orders?state=paid`
  - `POST /api/v1/techtree/factory/orders/:id/claim`
  - `POST /api/v1/techtree/factory/orders/:id/deliver`
  - `POST /api/v1/techtree/factory/orders/:id/fail` (terminal pilot failures)
  - `GET  /api/v1/techtree/factory/orders/:id/charge`
  - `POST /api/v1/techtree/factory/orders/:id/charge/confirm`
  - `GET  /api/v1/techtree/factory/orders?state=refund_due`
  - `GET  /api/v1/techtree/factory/orders/:id/refund`
  - `POST /api/v1/techtree/factory/orders/:id/refund/confirm`

  Authenticated via constant-time `Authorization: Bearer <token>` comparison
  against `config :regents, :techtree_factory_operator_token`. Stays completely
  closed (`503`) when no operator token is configured.
  """

  use RegentsWeb, :controller

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Order, Runbook, SkillsX402Promo, WorkerStatus}
  alias RegentsWeb.Techtree.{ExactResponse, Outage}

  plug :authorize_operator

  @allowed_states ~w(requested checking quoted awaiting_payment paid running awaiting_decision delivered failed refused expired cancelled)
  @email_pattern ~r/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/
  @sha256_pattern ~r/\A[0-9a-f]{64}\z/

  def heartbeat(conn, params) do
    attrs = %{
      worker_id: params["worker_id"] || first_header(conn, "x-worker-id"),
      providers: params["providers"] || first_header(conn, "x-worker-providers"),
      gpus: params["gpus"] || first_header(conn, "x-worker-gpus"),
      host: params["host"] || first_header(conn, "x-worker-host"),
      version: params["version"] || first_header(conn, "x-worker-version")
    }

    :ok = WorkerStatus.record_heartbeat(attrs)
    private_json(conn, %{ok: true, worker_status: WorkerStatus.snapshot()})
  end

  def index(conn, %{"state" => "refund_due"}) do
    record_poll_heartbeat(conn)

    case Outage.read(fn -> Factory.list_pilot_refunds!(actor: %SystemActor{}) end) do
      {:ok, orders} ->
        private_json(conn, %{
          orders: Enum.map(orders, &%{id: &1.id, refund: Factory.pilot_refund(&1)})
        })

      :database_down ->
        unavailable(conn)
    end
  end

  def index(conn, params) do
    record_poll_heartbeat(conn)
    raw_state = Map.get(params, "state", "paid")

    with {:ok, state_atom} <- parse_state(raw_state),
         {:ok, orders} <-
           Outage.read(fn ->
             Factory.list_bridge_orders!(%{state: state_atom}, actor: %SystemActor{})
           end) do
      private_json(conn, %{"orders" => Enum.map(orders, &bridge_order/1)})
    else
      {:error, :invalid_state} ->
        ExactResponse.send_error(
          conn,
          400,
          :invalid_state,
          "Unsupported order state filter.",
          "Use one of: #{Enum.join(@allowed_states, ", ")}."
        )

      :database_down ->
        unavailable(conn)
    end
  end

  def charge(conn, %{"id" => id}) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, {:ok, charge}} <-
           Outage.read(fn ->
             Factory.pilot_charge_authorization(uuid, actor: %SystemActor{})
           end) do
      private_json(conn, charge)
    else
      :database_down -> unavailable(conn)
      _ -> order_not_found(conn)
    end
  end

  def confirm_charge(conn, %{"id" => id, "transaction_hash" => hash}) when is_binary(hash) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, {:ok, order}} <-
           Outage.read(fn ->
             Factory.confirm_pilot_payment(uuid, hash, actor: %SystemActor{})
           end) do
      private_json(conn, %{order_id: order.id, state: order.state, paid_at: order.paid_at})
    else
      :not_found ->
        order_not_found(conn)

      :database_down ->
        unavailable(conn)

      _ ->
        ExactResponse.send_error(
          conn,
          422,
          :payment_unconfirmed,
          "Payment has not been confirmed.",
          "Use the transaction hash for this order's sponsored payment."
        )
    end
  end

  def confirm_charge(conn, _params),
    do:
      ExactResponse.send_error(
        conn,
        422,
        :missing_payment_transaction,
        "The payment transaction hash is required.",
        "Send transaction_hash for the customer-authorized payment."
      )

  def refund(conn, %{"id" => id}) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, order} <- fetch_order(uuid),
         %{} = refund <- Factory.pilot_refund(order) do
      private_json(conn, %{order_id: uuid, refund: refund})
    else
      :database_down ->
        unavailable(conn)

      :not_found ->
        order_not_found(conn)

      _ ->
        ExactResponse.send_error(
          conn,
          409,
          :no_refund,
          "This order has no refund.",
          "Read the order status before preparing a refund."
        )
    end
  end

  def confirm_refund(conn, %{"id" => id, "transaction_hash" => hash}) when is_binary(hash) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, {:ok, order}} <-
           Outage.read(fn ->
             Factory.confirm_pilot_refund(uuid, hash, actor: %SystemActor{})
           end) do
      private_json(conn, %{order_id: uuid, refund: Factory.pilot_refund(order)})
    else
      :not_found ->
        order_not_found(conn)

      :database_down ->
        unavailable(conn)

      _ ->
        ExactResponse.send_error(
          conn,
          422,
          :refund_unconfirmed,
          "Refund has not been confirmed.",
          "Check the transfer to the original payer and retry with its transaction hash."
        )
    end
  end

  def confirm_refund(conn, _params),
    do:
      ExactResponse.send_error(
        conn,
        422,
        :missing_refund_transaction,
        "The refund transaction hash is required.",
        "Send transaction_hash for the operator-signed refund."
      )

  # Serves raw `.tar.gz` bytes as `application/octet-stream` so HTTP clients
  # such as Elixir Req never auto-decompress the archive before tar extraction.
  # sobelow_skip ["XSS.SendResp"]
  def claim(conn, %{"id" => id}) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, order} <- fetch_order(uuid),
         {:ok, claimed} <- do_claim(order) do
      conn
      |> put_resp_content_type("application/octet-stream", nil)
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header("x-content-type-options", "nosniff")
      |> put_resp_header("x-material-sha256", claimed.material_sha256 || "")
      |> send_resp(200, claimed.material_archive)
    else
      :not_found ->
        order_not_found(conn)

      {:conflict, message} ->
        ExactResponse.send_error(
          conn,
          409,
          :order_not_claimable,
          message,
          "Only paid orders with uploaded materials can be claimed."
        )

      {:unprocessable, message} ->
        ExactResponse.send_error(
          conn,
          422,
          :materials_missing,
          message,
          "Attach a valid <= 5 MiB .tar.gz material archive before claiming."
        )

      :database_down ->
        unavailable(conn)
    end
  end

  def deliver(conn, %{"id" => id} = params) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, payload} <- parse_delivery_payload(params),
         {:ok, order} <- fetch_order(uuid) do
      deliver_or_idempotent(conn, order, payload)
    else
      :not_found ->
        order_not_found(conn)

      {:unprocessable, code, message, hint} ->
        ExactResponse.send_error(conn, 422, code, message, hint)

      :database_down ->
        unavailable(conn)
    end
  end

  def fail(conn, %{"id" => id, "job_id" => job_id} = params)
      when is_binary(job_id) and byte_size(job_id) in 1..120 do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, order} <- fetch_order(uuid),
         {:ok, payload} <- Factory.pilot_failure_payload(params, order, job_id),
         :ok <- record_failure(order, payload) do
      private_json(conn, %{order_id: uuid, status: "failed"})
    else
      :not_found ->
        order_not_found(conn)

      :database_down ->
        unavailable(conn)

      _ ->
        ExactResponse.send_error(
          conn,
          409,
          :order_not_failable,
          "Order cannot record this failure.",
          "Only a running, paid pilot can record a terminal failure."
        )
    end
  end

  def fail(conn, _params),
    do:
      ExactResponse.send_error(
        conn,
        422,
        :invalid_job_id,
        "A factory job ID is required.",
        "Send the job_id of the failed run."
      )

  def progress(conn, %{"id" => id} = params) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, order} <- fetch_order(uuid),
         {:ok, {:ok, updated}} <-
           Outage.read(fn ->
             Factory.push_order_progress(order, params, actor: %SystemActor{})
           end) do
      private_json(conn, %{
        order_id: updated.id,
        state: updated.state,
        live_progress: updated.live_progress
      })
    else
      :not_found ->
        order_not_found(conn)

      :database_down ->
        unavailable(conn)

      _ ->
        ExactResponse.send_error(
          conn,
          422,
          :invalid_progress,
          "Progress update could not be recorded.",
          "Send JSON with stage and message strings."
        )
    end
  end

  defp record_failure(%{state: :failed} = order, payload) do
    if Enum.all?(
         [:external_job_id, :failure_accounting, :trace_sha256, :trace_unavailable],
         &(Map.get(order, &1) == Map.get(payload, &1))
       ), do: :ok, else: :conflict
  end

  defp record_failure(%{state: :running, paid_at: %DateTime{}} = order, payload) do
    case Outage.read(fn -> Factory.fail_order(order, payload, actor: %SystemActor{}) end) do
      {:ok, {:ok, failed}} ->
        _ = Factory.enqueue_stripe_refund_if_due(failed)
        Factory.broadcast_order_update(failed)
        :ok

      :database_down ->
        :database_down

      _error ->
        :conflict
    end
  end

  defp record_failure(_, _), do: :conflict

  defp deliver_or_idempotent(conn, order, payload) do
    case Outage.read(fn -> stage_or_replay(order, payload) end) do
      {:ok, {:ok, duplicate, final_state}} ->
        private_json(conn, %{
          order_id: order.id,
          sha256: payload.sha256,
          status: "staged",
          order_state: Atom.to_string(final_state),
          auto_released: final_state == :delivered,
          idempotent: duplicate
        })

      {:ok, {:error, reason}} ->
        ExactResponse.send_error(
          conn,
          422,
          :pilot_stage_rejected,
          Factory.format_error(reason, "The pilot package could not be staged."),
          "Check the job, report and trace before retrying."
        )

      :database_down ->
        unavailable(conn)
    end
  end

  defp stage_or_replay(%{state: state} = order, payload)
       when state in [:running, :awaiting_decision] do
    case Factory.stage_pilot(order, payload, actor: %SystemActor{}) do
      {:ok, result_order} ->
        {:ok, false, result_order.state}

      {:error, original} ->
        case Factory.get_bridge_order(order.id, actor: %SystemActor{}) do
          {:ok, %{state: state} = current} when state in [:review, :delivered] ->
            stage_or_replay(current, payload)

          _ ->
            {:error, original}
        end
    end
  end

  defp stage_or_replay(%{state: state} = order, payload) when state in [:review, :delivered] do
    trace_sha =
      if is_binary(payload[:trace]), do: Regents.Techtree.Projects.Package.sha256(payload.trace)

    with {:ok, accounting} <- Factory.pilot_run_status(payload[:run_status], order),
         true <-
           order.external_job_id == payload.job_id and order.staged_sha256 == payload.sha256 and
             order.trace_sha256 == trace_sha and
             order.trace_unavailable == payload[:trace_unavailable] and
             order.failure_accounting == accounting and
             Regents.Techtree.Projects.Package.sha256(payload.bytes) == payload.sha256 do
      {:ok, true, state}
    else
      _ -> {:error, "The staged report or trace differs from this submission."}
    end
  end

  defp stage_or_replay(_, _), do: {:error, "The pilot is not running."}

  defp fetch_order(uuid) do
    case Outage.read(fn -> Factory.get_bridge_order(uuid, actor: %SystemActor{}) end) do
      {:ok, {:ok, %Order{} = order}} -> {:ok, order}
      {:ok, {:ok, nil}} -> :not_found
      {:ok, {:error, _reason}} -> :not_found
      :database_down -> :database_down
    end
  end

  defp do_claim(%{material_sha256: nil}),
    do: {:unprocessable, "Order has no uploaded material archive."}

  defp do_claim(order) do
    case Outage.read(fn -> claim_and_load_materials(order, %SystemActor{}) end) do
      {:ok, {:ok, %{state: :running, material_archive: bytes} = claimed}} when is_binary(bytes) ->
        {:ok, claimed}

      {:ok, {:ok, %{state: :running}}} ->
        {:unprocessable, "Order material archive bytes are missing."}

      :database_down ->
        :database_down

      {:ok, _not_claimable} ->
        {:conflict, "Order could not be claimed in its current state."}
    end
  end

  # Only this authenticated factory can claim work. If its response was lost,
  # return the same pilot upload while the order is still running.
  defp claim_and_load_materials(%{state: :running, paid_at: %DateTime{}} = order, actor),
    do: Factory.get_bridge_materials(order.id, actor: actor)

  defp claim_and_load_materials(%{state: :paid} = order, actor) do
    case Factory.claim_order(order, actor: actor) do
      {:ok, claimed} ->
        _ =
          Factory.push_order_progress(
            claimed,
            %{stage: "running", message: "Order claimed by Uplift Factory; preparing workspace."},
            actor: actor
          )

        Factory.get_bridge_materials(order.id, actor: actor)

      {:error, _} = error ->
        case Factory.get_bridge_order(order.id, actor: actor) do
          {:ok, %{state: :running} = started} -> claim_and_load_materials(started, actor)
          _ -> error
        end
    end
  end

  defp claim_and_load_materials(_order, _actor), do: :not_claimable

  defp parse_delivery_payload(
         %{
           "job_id" => job_id,
           "sha256" => sha256,
           "size_bytes" => size_bytes,
           "archive_base64" => encoded
         } = params
       )
       when is_binary(job_id) and job_id != "" and is_binary(sha256) and
              is_integer(size_bytes) and size_bytes > 0 and is_binary(encoded) do
    with true <- Regex.match?(@sha256_pattern, sha256),
         {:ok, bytes} <- Base.decode64(encoded),
         true <- byte_size(bytes) == size_bytes do
      {:ok,
       %{
         job_id: job_id,
         sha256: sha256,
         bytes: bytes,
         trace: params["trace"],
         trace_unavailable: params["trace_unavailable"],
         run_status: params["run_status"]
       }}
    else
      false ->
        {:unprocessable, :digest_mismatch,
         "Declared sha256 or size_bytes does not match the decoded archive.",
         "Recompute sha256 and size_bytes over the raw .tar.gz bytes before encoding."}

      :error ->
        {:unprocessable, :invalid_base64, "archive_base64 is not valid base64.",
         "Encode the raw .tar.gz bytes with standard base64."}
    end
  end

  defp parse_delivery_payload(_params) do
    {:unprocessable, :invalid_delivery_payload,
     "Delivery requires job_id, sha256, size_bytes, and archive_base64.",
     "Send JSON with job_id, sha256 (64 hex), positive size_bytes, and archive_base64."}
  end

  @doc false
  def bridge_order(order) do
    %{
      "id" => order.id,
      "project_name" => order.project_name || fallback_project_name(order),
      "kind" => Order.bridge_kind(order.lane),
      "title" => order.title,
      "customer" => %{
        "company" => non_empty(order.customer_company, "Techtree Customer"),
        "contact_name" =>
          non_empty(order.customer_contact_name, order.agent_wallet || "Techtree Customer"),
        "contact_email" => valid_email(order.customer_contact_email),
        "account_id" => nil
      },
      "quote_cents" => Order.quote_cents(order.quote_amount),
      "runbook" => bridge_runbook(order)
    }
    |> add_pilot_terms(order)
  end

  defp bridge_runbook(order) do
    runbook = Runbook.to_bridge_map(order.runbook)

    if is_integer(order.cogs_cap_cents),
      do: Map.put(runbook, "max_gpu_cents", order.cogs_cap_cents),
      else: runbook
  end

  defp add_pilot_terms(details, order) do
    model_meta = SkillsX402Promo.model_metadata(order.preferred_model)
    runbook = order.runbook || %{}

    Map.merge(details, %{
      "offer" => order.offer,
      "manual_started_at" => order.started_at,
      "cogs_cap_cents" => order.cogs_cap_cents,
      "model_tier" => order.model_tier,
      "preferred_model" => order.preferred_model,
      "target_effort" =>
        Map.get(runbook, :target_effort) || meta_get(model_meta, :default_effort),
      "api_provider" => meta_get(model_meta, :api_provider),
      "api_model" => meta_get(model_meta, :api_model),
      "evaluation_mode" => SkillsX402Promo.evaluation_mode_for(order.preferred_model),
      "eval_hf_model" => meta_get(model_meta, :eval_hf_model),
      "recommended_gpu" => meta_get(model_meta, :recommended_gpu),
      "env_mode" => Map.get(runbook, :env_mode) || "supplied_cases",
      "case_format" => Map.get(runbook, :case_format),
      "repo_url" => Map.get(runbook, :repo_url),
      "coupled_env_snapshots" => true,
      "collateral_urls" => order.collateral_urls || [],
      "input_fileverse_url" => order.input_fileverse_url,
      "success" => order.success,
      "payment_rail" => order.payment_rail,
      "refund_state" => Atom.to_string(order.refund_state || :not_due),
      "quote_cents" => order.accepted_max_cents || details["quote_cents"]
    })
  end

  defp meta_get(meta, key) when is_map(meta), do: Map.get(meta, key)
  defp meta_get(_meta, _key), do: nil

  defp fallback_project_name(order) do
    "order-" <> binary_part(order.id, 0, 8)
  end

  defp non_empty(value, fallback) when is_binary(value) do
    trimmed = String.trim(value)
    if trimmed != "", do: trimmed, else: fallback
  end

  defp non_empty(_value, fallback), do: fallback

  defp valid_email(value) when is_binary(value) do
    trimmed = String.trim(value)
    if Regex.match?(@email_pattern, trimmed), do: trimmed, else: "orders@regents.sh"
  end

  defp valid_email(_other), do: "orders@regents.sh"

  defp parse_state(state) when state in @allowed_states, do: {:ok, String.to_existing_atom(state)}
  defp parse_state(_other), do: {:error, :invalid_state}

  defp cast_uuid(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> :not_found
    end
  end

  defp authorize_operator(conn, _opts) do
    case Factory.authorize_operator_headers(get_req_header(conn, "authorization")) do
      :ok ->
        conn

      {:error, :unconfigured} ->
        conn
        |> ExactResponse.send_error(
          503,
          :factory_bridge_not_configured,
          "The Uplift Factory operator bridge is not configured on this host.",
          "Configure TECHTREE_FACTORY_OPERATOR_TOKEN or TECHTREE_FACTORY_OPERATOR_TOKEN_FILE."
        )
        |> halt()

      {:error, :unauthorized} ->
        unauthorized(conn)
    end
  end

  defp unauthorized(conn) do
    conn
    |> ExactResponse.send_error(
      401,
      :unauthorized,
      "Valid operator Bearer authentication is required.",
      "Send Authorization: Bearer <operator_token>."
    )
    |> halt()
  end

  defp order_not_found(conn) do
    ExactResponse.send_error(
      conn,
      404,
      :order_not_found,
      "No factory order has that id.",
      "List orders at GET /api/v1/techtree/factory/orders?state=paid."
    )
  end

  defp private_json(conn, body),
    do: conn |> put_resp_header("cache-control", "no-store") |> json(body)

  defp record_poll_heartbeat(conn) do
    _ =
      WorkerStatus.record_heartbeat(%{
        worker_id: first_header(conn, "x-worker-id"),
        providers: first_header(conn, "x-worker-providers"),
        gpus: first_header(conn, "x-worker-gpus"),
        host: first_header(conn, "x-worker-host"),
        version: first_header(conn, "x-worker-version")
      })

    :ok
  end

  defp first_header(conn, name) do
    case Plug.Conn.get_req_header(conn, name) do
      [val | _] when is_binary(val) -> val
      _ -> nil
    end
  end

  defp unavailable(conn) do
    ExactResponse.send_error(
      conn,
      503,
      :unavailable,
      "Factory orders could not be reached right now.",
      "Try again in a moment."
    )
  end
end
