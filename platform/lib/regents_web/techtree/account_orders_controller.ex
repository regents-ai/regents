defmodule RegentsWeb.Techtree.AccountOrdersController do
  @moduledoc """
  Paired-agent SIWA endpoints for creating, listing, reading, and cancelling
  Techtree Uplift Factory orders belonging to the paired person:

  - `GET  /api/v1/techtree/account/orders`
  - `POST /api/v1/techtree/account/orders`
  - `POST /api/v1/techtree/account/orders/skills-promo`
  - `GET  /api/v1/techtree/account/orders/:id`
  - `POST /api/v1/techtree/account/orders/:id/adoption-plan`
  - `POST /api/v1/techtree/account/orders/:id/adoption-report`
  - `POST /api/v1/techtree/account/orders/:id/cancel`
  """

  use RegentsWeb, :controller

  alias Regents.Techtree.Billing.RailCoordinator
  alias Regents.Techtree.Factory

  alias Regents.Techtree.Factory.{
    LiveTelemetry,
    Order,
    PilotInvoice,
    Runbook,
    SkillPreflight,
    SkillsX402Promo
  }

  alias RegentsWeb.AgentContract
  alias RegentsWeb.Techtree.{ExactResponse, OrderEventsStream, Outage}

  @lanes %{
    "skills" => :skills,
    "skill" => :skills,
    "evals" => :evals,
    "eval" => :evals,
    "environments" => :environments,
    "environment" => :environments,
    "forecasting" => :forecasting,
    "models" => :models,
    "model" => :models,
    "model_climb" => :model_climb,
    "model-climb" => :model_climb
  }

  def index(conn, params) do
    case Outage.read(fn -> Factory.list_my_orders!(actor: conn.assigns.actor) end) do
      {:ok, orders} ->
        payload = filter_and_serialize_orders(orders, params, conn.assigns.actor)
        private_json(conn, payload)

      :database_down ->
        unavailable(conn)
    end
  end

  def active(conn, params) do
    index(conn, Map.put(params, "scope", "active"))
  end

  def past(conn, params) do
    index(conn, Map.put(params, "scope", "past"))
  end

  def show(conn, %{"id" => id}) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, %Order{} = order} <-
           Outage.read(fn -> Factory.get_my_order!(uuid, actor: conn.assigns.actor) end) do
      private_json(conn, serialize_order(order))
    else
      :database_down -> unavailable(conn)
      _missing -> order_not_found(conn)
    end
  end

  def status(conn, %{"id" => id}) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, %Order{} = order} <-
           Outage.read(fn -> Factory.get_my_order!(uuid, actor: conn.assigns.actor) end) do
      private_json(conn, serialize_order_status(order))
    else
      :database_down -> unavailable(conn)
      _missing -> order_not_found(conn)
    end
  end

  def events(conn, %{"id" => id} = params) do
    actor = conn.assigns.actor

    with {:ok, uuid} <- cast_uuid(id),
         {:ok, %Order{} = order} <-
           Outage.read(fn -> Factory.get_my_order!(uuid, actor: actor) end) do
      once? = params["once"] in ["1", "true", true]

      OrderEventsStream.stream(
        conn,
        order,
        &fetch_order_for_stream(&1, actor),
        &serialize_order_status/1,
        once: once?
      )
    else
      :database_down -> unavailable(conn)
      _missing -> order_not_found(conn)
    end
  end

  defp fetch_order_for_stream(order_id, actor) do
    case Outage.read(fn -> Factory.get_my_order!(order_id, actor: actor) end) do
      {:ok, %Order{} = updated} -> {:ok, updated}
      _ -> :error
    end
  end

  def upload_preflight(conn, params) do
    case AgentContract.preflight_techtree_upload(params) do
      {:ok, result} ->
        conn
        |> put_resp_header("access-control-allow-origin", "*")
        |> put_resp_header("cache-control", "no-store")
        |> json(result)

      {:error, message, hint} ->
        ExactResponse.send_error(conn, 422, :invalid_input, message, hint)
    end
  end

  def create(conn, params) do
    with :ok <- verify_optional_base64_digest(params),
         {:ok, input} <- build_request_input(params),
         {:ok, result} <-
           Outage.read(fn -> Factory.request_order(input, actor: conn.assigns.actor) end) do
      case result do
        {:ok, order} ->
          Factory.broadcast_order_update(order)

          conn
          |> put_resp_header("cache-control", "no-store")
          |> put_status(201)
          |> json(serialize_order(order))

        {:error, error} ->
          ExactResponse.send_error(
            conn,
            422,
            :order_invalid,
            validation_message(error, "Order fields or materials failed validation."),
            "Check lane (skills|evals|environments|models|forecasting|model_climb), title, success, runbook, and material_archive_base64 (<= 5 MiB .tar.gz)."
          )
      end
    else
      {:error, code, message, hint} ->
        ExactResponse.send_error(conn, 422, code, message, hint)

      :database_down ->
        unavailable(conn)
    end
  end

  def create_skills_promo(conn, params) do
    case submit_skills_promo(params, conn.assigns.actor) do
      {:ok, order} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_status(201)
        |> json(serialize_order(order))

      {:error, code, message, hint} ->
        ExactResponse.send_error(conn, 422, code, message, hint)

      :database_down ->
        unavailable(conn)
    end
  end

  def plan_adoption(conn, %{"id" => id} = params) do
    case save_adoption_plan(id, params, conn.assigns.actor) do
      {:ok, order} ->
        private_json(conn, serialize_order(order))

      :not_found ->
        order_not_found(conn)

      {:error, code, message, hint} ->
        ExactResponse.send_error(conn, 422, code, message, hint)

      :database_down ->
        unavailable(conn)
    end
  end

  def report_adoption(conn, %{"id" => id} = params) do
    case save_adoption_report(id, params, conn.assigns.actor) do
      {:ok, order} ->
        private_json(conn, serialize_order(order))

      :not_found ->
        order_not_found(conn)

      {:error, code, message, hint} ->
        ExactResponse.send_error(conn, 422, code, message, hint)

      :database_down ->
        unavailable(conn)
    end
  end

  def materials(conn, %{"id" => id} = params) do
    with :ok <- verify_optional_base64_digest(params),
         {:ok, {:ok, order}} <-
           Outage.read(fn ->
             Factory.submit_pilot_materials(id, params["material_archive_base64"],
               actor: conn.assigns.actor
             )
           end) do
      private_json(conn, serialize_order(order))
    else
      {:error, code, message, hint} ->
        ExactResponse.send_error(conn, 422, code, message, hint)

      {:ok, {:error, reason}} ->
        ExactResponse.send_error(
          conn,
          422,
          :materials_invalid,
          Factory.format_error(reason, "The archive could not be accepted."),
          "Use the materials request from your open invoice."
        )

      :database_down ->
        unavailable(conn)
    end
  end

  def authorize_payment(conn, %{"id" => id} = params) do
    case Outage.read(fn ->
           Factory.authorize_pilot_payment(id, params["signature"], params["valid_before"],
             actor: conn.assigns.actor
           )
         end) do
      {:ok, {:ok, order}} ->
        private_json(conn, serialize_order(order))

      {:ok, {:error, message}} ->
        ExactResponse.send_error(
          conn,
          422,
          :invalid_authorization,
          message,
          "Sign the payment terms from your outstanding order."
        )

      :database_down ->
        unavailable(conn)
    end
  end

  def confirm_payment(conn, %{"id" => id} = params) do
    case Outage.read(fn ->
           Factory.confirm_pilot_payment(id, params["transaction_hash"],
             actor: conn.assigns.actor
           )
         end) do
      {:ok, {:ok, order}} ->
        private_json(conn, serialize_order(order))

      {:ok, {:error, message}} ->
        ExactResponse.send_error(
          conn,
          422,
          :unverified_payment,
          validation_message(message, "Payment could not be recorded."),
          "Check the sponsored transaction for this invoice."
        )

      :database_down ->
        unavailable(conn)
    end
  end

  def cancel(conn, %{"id" => id}) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, %Order{} = order} <-
           Outage.read(fn -> Factory.get_my_order!(uuid, actor: conn.assigns.actor) end),
         {:ok, result} <-
           Outage.read(fn -> Factory.cancel_order(order, actor: conn.assigns.actor) end) do
      case result do
        {:ok, cancelled} ->
          Factory.broadcast_order_update(cancelled)
          private_json(conn, serialize_order(cancelled))

        {:error, _error} ->
          ExactResponse.send_error(
            conn,
            409,
            :order_not_cancellable,
            "Order is in state #{order.state} and can no longer be cancelled.",
            "You can cancel a pilot while payment is pending, or managed work before payment."
          )
      end
    else
      :database_down -> unavailable(conn)
      _missing -> order_not_found(conn)
    end
  end

  @doc "Filters a paired person's orders by active/past scope, lane, calling agent wallet, and limit, returning summary counts."
  @spec filter_and_serialize_orders([Order.t()], map(), map() | nil) :: map()
  def filter_and_serialize_orders(orders, params, actor)
      when is_list(orders) and is_map(params) do
    norm = normalize_filter_params(params)
    scope = normalize_scope(norm["status"] || norm["scope"])
    lane_filter = parse_lane_filter(norm["lane"])
    mine_only? = norm["mine_only"] in [true, "true", "1"]
    caller_wallet = caller_agent_wallet(actor)
    limit = parse_limit(norm["limit"])

    counts = %{
      total: length(orders),
      active: Enum.count(orders, &Order.active?/1),
      past: Enum.count(orders, &Order.closed?/1),
      running: Enum.count(orders, &(&1.state in [:paid, :running, :awaiting_decision, :review])),
      delivered: Enum.count(orders, &(&1.state == :delivered))
    }

    filtered =
      orders
      |> filter_by_scope(scope)
      |> filter_by_lane(lane_filter)
      |> filter_by_mine_only(mine_only?, caller_wallet)
      |> maybe_take(limit)

    %{
      scope: Atom.to_string(scope),
      counts: counts,
      orders: Enum.map(filtered, &serialize_order/1)
    }
  end

  @doc "Focused real-time tracking payload for `GET /api/v1/techtree/account/orders/:id/status`, SSE, and `techtree_orders_track`."
  @spec serialize_order_status(Order.t()) :: map()
  def serialize_order_status(%Order{} = order) do
    safe_progress = LiveTelemetry.strip_internal_keys(order.live_progress || %{})
    progress_summary = LiveTelemetry.summary(order.state, safe_progress)

    %{
      order_id: order.id,
      id: order.id,
      lane: order.lane,
      kind: Order.bridge_kind(order.lane),
      title: order.title,
      state: order.state,
      active: Order.active?(order),
      offer: order.offer,
      payment_rail: RailCoordinator.resolve_rail_string(order),
      refund_state: order.refund_state,
      disputed_at: order.disputed_at,
      payment: RailCoordinator.serialize_payment(order),
      entitlement: RailCoordinator.serialize_entitlement(order),
      preferred_model: order.preferred_model,
      target_effort: order.runbook && order.runbook.target_effort,
      env_mode: (order.runbook && order.runbook.env_mode) || "supplied_cases",
      repo_url: order.runbook && order.runbook.repo_url,
      evaluation_mode:
        if(order.lane == :skills, do: SkillsX402Promo.evaluation_mode_for(order.preferred_model)),
      submitted_by_agent_wallet: order.agent_wallet,
      payer_wallet: order.payer_wallet,
      progress_percent: progress_summary.progress_percent,
      progress_summary: progress_summary,
      live_progress: safe_progress,
      preflight: if(order.lane == :skills, do: SkillPreflight.from_order(order)),
      fileverse: serialize_fileverse(order),
      owner_order_url: url(~p"/techtree/account/orders/#{order.id}"),
      tracking_url: url(~p"/techtree/track/#{order.id}"),
      events_url: url(~p"/api/v1/techtree/account/orders/#{order.id}/events"),
      trace_url: trace_url(order),
      requested_at: order.requested_at,
      paid_at: order.paid_at,
      started_at: order.started_at,
      claimed_at: order.claimed_at,
      delivered_at: order.delivered_at,
      delivered_project_id: order.delivered_project_id,
      delivered_project_url: delivered_project_url(order.delivered_project_id),
      delivered_project_package_url: delivered_project_package_url(order.delivered_project_id),
      delivered_project_api_url: delivered_project_api_url(order.delivered_project_id),
      handoff_explanation: if(order.state == :delivered, do: order.handoff_explanation),
      next_step: order_next_step(order)
    }
  end

  defp normalize_filter_params(params) do
    Enum.reduce(params, %{}, fn {k, v}, acc ->
      key = to_string(k)

      if is_binary(k) and not is_nil(v) do
        Map.put(acc, key, v)
      else
        Map.put_new(acc, key, v)
      end
    end)
  end

  defp runbook_attr(%{runbook: %{} = runbook}, key), do: Map.get(runbook, key)
  defp runbook_attr(_order, _key), do: nil

  defp skills_evaluation_mode(%{lane: :skills, preferred_model: model}),
    do: SkillsX402Promo.evaluation_mode_for(model)

  defp skills_evaluation_mode(_order), do: nil

  defp skills_preflight(%{lane: :skills} = order), do: SkillPreflight.from_order(order)
  defp skills_preflight(_order), do: nil

  @doc "Canonical JSON serialization of a customer/agent order."
  @spec serialize_order(Order.t()) :: map()
  def serialize_order(order) do
    safe_progress = LiveTelemetry.strip_internal_keys(order.live_progress || %{})

    %{
      id: order.id,
      lane: order.lane,
      kind: Order.bridge_kind(order.lane),
      title: order.title,
      success: order.success,
      project_name: order.project_name,
      state: order.state,
      active: Order.active?(order),
      submitted_by_agent_wallet: order.agent_wallet,
      invoice: PilotInvoice.details(order),
      refund: PilotInvoice.refund(order),
      refund_cents: order.refund_cents,
      refunded_at: order.refunded_at,
      refund_transaction_hash: order.refund_transaction_hash,
      refund_log_index: order.refund_log_index,
      payment_log_index: order.payment_log_index,
      payment_authorized_at: order.payment_authorized_at,
      request_id: order.request_id,
      offer: order.offer,
      payment_rail: RailCoordinator.resolve_rail_string(order),
      refund_state: order.refund_state,
      disputed_at: order.disputed_at,
      payment: RailCoordinator.serialize_payment(order),
      entitlement: RailCoordinator.serialize_entitlement(order),
      accepted_max_cents: order.accepted_max_cents,
      amount_due_cents: order.amount_due_cents,
      payment_transaction_hash: order.payment_transaction_hash,
      preferred_model: order.preferred_model,
      target_effort: runbook_attr(order, :target_effort),
      env_mode: runbook_attr(order, :env_mode) || "supplied_cases",
      repo_url: runbook_attr(order, :repo_url),
      evaluation_mode: skills_evaluation_mode(order),
      collateral_urls: order.collateral_urls || [],
      live_progress: safe_progress,
      progress_summary: LiveTelemetry.summary(order.state, safe_progress),
      preflight: skills_preflight(order),
      fileverse: serialize_fileverse(order),
      quote: serialize_quote(order),
      materials: serialize_materials(order),
      requested_at: order.requested_at,
      quoted_at: order.quoted_at,
      paid_at: order.paid_at,
      claimed_at: order.claimed_at,
      delivered_at: order.delivered_at,
      payment_approved_at: order.payment_approved_at,
      materials_approved_at: order.materials_approved_at,
      started_at: order.started_at,
      handoff_explanation: if(order.state == :delivered, do: order.handoff_explanation),
      trace_url: trace_url(order),
      cancelled_at: order.cancelled_at,
      order_url: url(~p"/techtree/account/orders/#{order.id}"),
      tracking_url: url(~p"/techtree/track/#{order.id}"),
      events_url: url(~p"/api/v1/techtree/account/orders/#{order.id}/events"),
      card_checkout_ready: card_checkout_ready?(order),
      adoption: serialize_adoption(order),
      delivered_project_id: order.delivered_project_id,
      delivered_project_url: delivered_project_url(order.delivered_project_id),
      delivered_project_package_url: delivered_project_package_url(order.delivered_project_id),
      delivered_project_api_url: delivered_project_api_url(order.delivered_project_id),
      next_step: order_next_step(order)
    }
    |> Map.merge(customer_terms(order))
  end

  defp normalize_scope(v) when v in [:active, "active", "open", "in_progress"], do: :active
  defp normalize_scope(v) when v in [:past, "past", "completed", "closed", "history"], do: :past
  defp normalize_scope(_), do: :all

  defp parse_lane_filter(val) when is_atom(val) and not is_nil(val), do: val

  defp parse_lane_filter(val) when is_binary(val) do
    Map.get(@lanes, String.downcase(String.trim(val)))
  end

  defp parse_lane_filter(_), do: nil

  defp caller_agent_wallet(%{wallet_address: w}) when is_binary(w) and w != "",
    do: String.downcase(w)

  defp caller_agent_wallet(_), do: nil

  defp parse_limit(n) when is_integer(n) and n in 1..100, do: n

  defp parse_limit(str) when is_binary(str) do
    case Integer.parse(String.trim(str)) do
      {n, ""} when n in 1..100 -> n
      _ -> nil
    end
  end

  defp parse_limit(_), do: nil

  defp filter_by_scope(orders, :active), do: Enum.filter(orders, &Order.active?/1)
  defp filter_by_scope(orders, :past), do: Enum.filter(orders, &Order.closed?/1)
  defp filter_by_scope(orders, :all), do: orders

  defp filter_by_lane(orders, nil), do: orders
  defp filter_by_lane(orders, lane), do: Enum.filter(orders, &(&1.lane == lane))

  defp filter_by_mine_only(orders, true, wallet) when is_binary(wallet) do
    Enum.filter(orders, fn o ->
      is_binary(o.agent_wallet) and String.downcase(o.agent_wallet) == wallet
    end)
  end

  defp filter_by_mine_only(orders, _, _), do: orders

  defp maybe_take(orders, nil), do: orders
  defp maybe_take(orders, n), do: Enum.take(orders, n)

  defp serialize_quote(%{quote_amount: amount} = order) when not is_nil(amount) do
    %{
      amount_usdc_micro: amount,
      cents: Order.quote_cents(amount),
      scope: order.quote_scope,
      expires_at: order.quote_expires_at,
      payment_reference: order.payment_reference
    }
  end

  defp serialize_quote(_order), do: nil

  defp serialize_materials(%{material_sha256: sha, material_size: size}) when is_binary(sha),
    do: %{sha256: sha, size_bytes: size}

  defp serialize_materials(_order), do: nil

  defp serialize_fileverse(order) do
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

  defp trace_url(%{id: id, state: :delivered, include_trace: true}),
    do: url(~p"/api/v1/techtree/account/orders/#{id}/trace")

  defp trace_url(_order), do: nil

  defp card_checkout_ready?(%Order{state: :awaiting_payment, paid_at: nil} = order) do
    stripe_checkout_ready?(order) or manual_card_promo_ready?(order)
  end

  defp card_checkout_ready?(_order), do: false

  defp stripe_checkout_ready?(order) do
    Order.stripe_rail?(order) and is_binary(Order.stripe_checkout_url(order)) and
      not stripe_checkout_expired?(order)
  end

  defp manual_card_promo_ready?(order) do
    Order.skills_promo?(order) and not is_nil(order.invoice_sent_at)
  end

  defp expired_unpaid_stripe_checkout?(%Order{state: :awaiting_payment, paid_at: nil} = order) do
    Order.stripe_rail?(order) and stripe_checkout_expired?(order)
  end

  defp expired_unpaid_stripe_checkout?(_order), do: false

  defp stripe_checkout_expired?(%Order{stripe_expires_at: %DateTime{} = expires_at}),
    do: DateTime.compare(expires_at, DateTime.utc_now()) != :gt

  defp stripe_checkout_expired?(_order), do: false

  defp delivered_project_url(id) when is_binary(id), do: url(~p"/techtree/account/projects/#{id}")
  defp delivered_project_url(_), do: nil

  defp delivered_project_package_url(id) when is_binary(id),
    do: url(~p"/techtree/account/projects/#{id}/package")

  defp delivered_project_package_url(_), do: nil

  defp delivered_project_api_url(id) when is_binary(id),
    do: url(~p"/api/v1/techtree/account/projects/#{id}")

  defp delivered_project_api_url(_), do: nil

  defp order_next_step(%Order{
         state: :delivered,
         delivered_project_id: id,
         include_trace: true
       })
       when is_binary(id) do
    "Call techtree_account_project and techtree_account_project_package with id #{id} to inspect the measured verdict, report, ADOPTION.md, and download the verified .tar.gz archive, or call techtree_orders_trace to inspect the released run trace."
  end

  defp order_next_step(%Order{state: :delivered, delivered_project_id: id}) when is_binary(id) do
    "Call techtree_account_project and techtree_account_project_package with id #{id} to inspect the measured verdict, report, ADOPTION.md, and download the verified .tar.gz archive."
  end

  defp order_next_step(%Order{disputed_at: %DateTime{}}) do
    "A Stripe payment dispute is recorded on this order. Auto-release is paused until resolved."
  end

  defp order_next_step(%Order{state: state})
       when state in [:paid, :running, :awaiting_decision, :review] do
    "Order is in progress (#{state}). Poll techtree_orders_show until state reaches delivered."
  end

  defp order_next_step(%Order{} = order) do
    cond do
      card_checkout_ready?(order) ->
        "Share #{url(~p"/techtree/account/orders/#{order.id}")} with your person so they can pay by card."

      expired_unpaid_stripe_checkout?(order) ->
        "The Stripe Checkout session expired. Open a fresh order with a new request_id to pay by card."

      order.state == :intake and Order.skills_promo?(order) ->
        "Share #{url(~p"/techtree/account/orders/#{order.id}")} with your person; Techtree is preparing the card checkout link."

      order.state == :awaiting_payment and is_nil(order.paid_at) ->
        "Share #{url(~p"/techtree/account/orders/#{order.id}")} with your person to review the invoice and authorize payment."

      order.state in [:requested, :checking, :intake] ->
        "Order received. Optionally save an adoption plan with techtree_orders_plan_adoption while Sean prepares the pilot invoice."

      true ->
        nil
    end
  end

  @doc false
  def customer_terms(order) do
    if Order.pilot?(order) do
      %{
        terms: Order.pilot_terms(order),
        materials_request: Order.pilot_intake(order),
        diagnostic_fee_cents: order.diagnostic_fee_cents,
        runbook: nil
      }
    else
      %{
        terms: nil,
        materials_request: nil,
        diagnostic_fee_cents: nil,
        runbook: Runbook.to_bridge_map(order.runbook)
      }
    end
  end

  defp serialize_adoption(%Order{} = order) do
    if Order.adoption_supported?(order) do
      %{
        workflow: order.adoption_workflow,
        setup: order.adoption_setup,
        owner: order.adoption_owner,
        target: order.adoption_target,
        failure_cost: order.adoption_failure_cost,
        blocker: order.adoption_blocker,
        status: order.adoption_status,
        return_trigger: order.return_trigger,
        reported_at: order.adoption_reported_at
      }
    end
  end

  @max_intake_bytes 5_242_880
  @max_intake_base64 4 * div(@max_intake_bytes + 2, 3) + 64
  @adoption_statuses %{"revised" => :revised, "test" => :test, "none" => :none}

  @doc false
  def submit_skills_promo(params, actor) when is_map(params) do
    with {:ok, request_id} <- parse_request_uuid(params["request_id"]),
         {:ok, bytes} <- decode_promo_archive(params["material_archive_base64"]),
         :ok <- verify_bytes_digest(bytes, params["material_archive_sha256"]),
         {:ok, result} <-
           Outage.read(fn ->
             Factory.open_skills_promo(
               %{request_id: request_id, material_archive: bytes},
               actor: actor
             )
           end) do
      case result do
        {:ok, order} ->
          {:ok, order}

        {:error, reason} ->
          {:error, :skills_promo_invalid,
           validation_message(reason, "The Skill archive could not be accepted."),
           "Send material_archive_base64 for a .tar.gz up to 5 MiB containing SKILL.md and a cases/ folder with at least three JSON cases."}
      end
    end
  end

  @doc false
  def save_adoption_plan(id, params, actor) when is_map(params) do
    attrs =
      %{
        adoption_workflow: params["adoption_workflow"],
        adoption_setup: params["adoption_setup"],
        adoption_owner: params["adoption_owner"],
        adoption_target: params["adoption_target"]
      }
      |> maybe_put(:adoption_failure_cost, params["adoption_failure_cost"])
      |> maybe_put(:adoption_blocker, params["adoption_blocker"])

    with {:ok, uuid} <- cast_uuid(id),
         {:ok, %Order{} = order} <-
           Outage.read(fn -> Factory.get_my_order(uuid, actor: actor) end)
           |> unwrap_order(),
         {:ok, result} <-
           Outage.read(fn -> Factory.plan_adoption(order, attrs, actor: actor) end) do
      case result do
        {:ok, updated} ->
          {:ok, updated}

        {:error, reason} ->
          {:error, :adoption_plan_invalid,
           validation_message(reason, "The adoption plan could not be saved."),
           "Pass non-empty adoption_workflow, adoption_setup, adoption_owner, and adoption_target on an open pilot order."}
      end
    end
  end

  @doc false
  def save_adoption_report(id, params, actor) when is_map(params) do
    with {:ok, uuid} <- cast_uuid(id),
         {:ok, status} <- parse_adoption_status(params["adoption_status"]),
         {:ok, %Order{} = order} <-
           Outage.read(fn -> Factory.get_my_order(uuid, actor: actor) end)
           |> unwrap_order(),
         attrs = maybe_put(%{adoption_status: status}, :return_trigger, params["return_trigger"]),
         {:ok, result} <-
           Outage.read(fn -> Factory.report_adoption(order, attrs, actor: actor) end) do
      case result do
        {:ok, updated} ->
          {:ok, updated}

        {:error, reason} ->
          {:error, :adoption_report_invalid,
           validation_message(reason, "The adoption report could not be saved."),
           "Report adoption_status (revised|test|none) and optional return_trigger on a delivered pilot order."}
      end
    end
  end

  defp unwrap_order({:ok, {:ok, %Order{} = order}}), do: {:ok, order}
  defp unwrap_order(:database_down), do: :database_down
  defp unwrap_order(_other), do: :not_found

  defp parse_request_uuid(nil), do: {:ok, Ecto.UUID.generate()}
  defp parse_request_uuid(""), do: {:ok, Ecto.UUID.generate()}

  defp parse_request_uuid(raw) when is_binary(raw) do
    case Ecto.UUID.cast(raw) do
      {:ok, uuid} ->
        {:ok, uuid}

      :error ->
        {:error, :invalid_request_id, "request_id must be a valid UUID.",
         "Omit request_id or pass a standard 36-character UUID."}
    end
  end

  defp parse_request_uuid(_other) do
    {:error, :invalid_request_id, "request_id must be a valid UUID.",
     "Omit request_id or pass a standard 36-character UUID."}
  end

  defp decode_promo_archive(encoded)
       when is_binary(encoded) and byte_size(encoded) > 0 and
              byte_size(encoded) <= @max_intake_base64 do
    case Base.decode64(encoded) do
      {:ok, bytes} when byte_size(bytes) <= @max_intake_bytes ->
        {:ok, bytes}

      {:ok, _oversized} ->
        {:error, :materials_too_large, "The Skill archive exceeds 5 MiB.",
         "Keep the .tar.gz archive at or below 5 MiB."}

      :error ->
        {:error, :invalid_base64, "material_archive_base64 must be valid base64.",
         "Pack the local Skill folder into a real .tar.gz archive first and pass its standard base64 bytes (never pass placeholder text)."}
    end
  end

  defp decode_promo_archive(encoded)
       when is_binary(encoded) and byte_size(encoded) > @max_intake_base64 do
    {:error, :materials_too_large, "The Skill archive exceeds 5 MiB.",
     "Keep the .tar.gz archive at or below 5 MiB."}
  end

  defp decode_promo_archive(_missing) do
    {:error, :materials_missing, "material_archive_base64 is required.",
     "Send base64 of a .tar.gz archive up to 5 MiB holding SKILL.md and cases/."}
  end

  @doc false
  def verify_optional_base64_digest(%{"material_archive_sha256" => expected} = params)
      when is_binary(expected) and expected != "" do
    case params["material_archive_base64"] do
      encoded when is_binary(encoded) and encoded != "" ->
        with {:ok, bytes} <- decode_promo_archive(encoded) do
          verify_bytes_digest(bytes, expected)
        end

      _missing ->
        {:error, :materials_missing,
         "material_archive_sha256 requires material_archive_base64 to verify.",
         "Provide both material_archive_base64 and its raw .tar.gz SHA-256 digest."}
    end
  end

  def verify_optional_base64_digest(_params), do: :ok

  defp verify_bytes_digest(_bytes, nil), do: :ok
  defp verify_bytes_digest(_bytes, ""), do: :ok

  defp verify_bytes_digest(bytes, expected) when is_binary(expected) do
    clean = expected |> String.trim() |> String.trim_leading("sha256:") |> String.downcase()
    actual = :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

    cond do
      not Regex.match?(~r/\A[0-9a-f]{64}\z/, clean) ->
        {:error, :invalid_digest, "material_archive_sha256 must be a 64-character hex digest.",
         "Compute sha256sum of the raw .tar.gz archive before base64 encoding."}

      actual == clean ->
        :ok

      true ->
        {:error, :digest_mismatch,
         "Uploaded archive SHA-256 (#{actual}) does not match material_archive_sha256 (#{clean}).",
         "Re-verify the raw .tar.gz digest and retry the upload."}
    end
  end

  defp verify_bytes_digest(_bytes, _other) do
    {:error, :invalid_digest, "material_archive_sha256 must be a 64-character hex digest.",
     "Compute sha256sum of the raw .tar.gz archive before base64 encoding."}
  end

  defp parse_adoption_status(raw) when is_binary(raw) do
    case Map.fetch(@adoption_statuses, raw) do
      {:ok, status} ->
        {:ok, status}

      :error ->
        {:error, :invalid_adoption_status,
         "adoption_status must be one of revised, test, or none.",
         "Pass adoption_status: \"revised\" | \"test\" | \"none\"."}
    end
  end

  defp parse_adoption_status(_other) do
    {:error, :invalid_adoption_status, "adoption_status must be one of revised, test, or none.",
     "Pass adoption_status: \"revised\" | \"test\" | \"none\"."}
  end

  @doc false
  @spec build_request_input(map()) ::
          {:ok, map()} | {:error, atom(), String.t(), String.t()}
  def build_request_input(params) when is_map(params) do
    with {:ok, lane} <- parse_lane(params["lane"] || params["kind"]),
         {:ok, runbook} <- parse_runbook(params["runbook"]) do
      input =
        %{
          lane: lane,
          title: params["title"],
          success: params["success"]
        }
        |> maybe_put(:offer, params["offer"])
        |> maybe_put(:request_id, params["request_id"])
        |> maybe_put(:payer_wallet, params["payer_wallet"])
        |> maybe_put(:accepted_max_cents, params["accepted_max_cents"])
        |> maybe_put(:project_name, params["project_name"])
        |> maybe_put(:customer_company, params["customer_company"])
        |> maybe_put(:customer_contact_name, params["customer_contact_name"])
        |> maybe_put(:customer_contact_email, params["customer_contact_email"])
        |> maybe_put(:adoption_workflow, params["adoption_workflow"])
        |> maybe_put(:adoption_setup, params["adoption_setup"])
        |> maybe_put(:adoption_owner, params["adoption_owner"])
        |> maybe_put(:adoption_target, params["adoption_target"])
        |> maybe_put(:adoption_failure_cost, params["adoption_failure_cost"])
        |> maybe_put(:adoption_blocker, params["adoption_blocker"])
        |> maybe_put(:material_archive_base64, params["material_archive_base64"])
        |> maybe_put(:runbook, runbook)

      {:ok, input}
    end
  end

  defp parse_lane(raw) do
    case Map.get(@lanes, to_string(raw || "")) do
      nil ->
        {:error, :invalid_lane,
         "lane must be one of skills, evals, environments, models, forecasting, or model_climb.",
         "Pass lane: \"skills\" | \"evals\" | \"environments\" | \"models\" | \"forecasting\" | \"model_climb\"."}

      lane ->
        {:ok, lane}
    end
  end

  @runbook_keys ~w(mode auto_deliver max_gpu_cents default_gpu default_learning_rate default_training_mode)
  @runbook_modes %{"supervised" => :supervised, "auto" => :auto}
  @runbook_gpus %{"auto" => :auto, "L4" => :L4, "G4" => :G4, "A100" => :A100, "H100" => :H100}
  @runbook_train_modes %{"sft" => :sft, "rl" => :rl}

  @doc false
  @spec parse_runbook(term()) ::
          {:ok, map() | nil} | {:error, :invalid_runbook, String.t(), String.t()}
  def parse_runbook(nil), do: {:ok, nil}

  def parse_runbook(raw) when is_map(raw) do
    unknown = Map.keys(raw) |> Enum.map(&to_string/1) |> Enum.reject(&(&1 in @runbook_keys))

    with [] <- unknown,
         {:ok, mode} <- parse_runbook_atom(raw, "mode", @runbook_modes),
         {:ok, auto_deliver} <- parse_runbook_bool(raw, "auto_deliver"),
         {:ok, max_gpu_cents} <- parse_runbook_int(raw, "max_gpu_cents", 0, 1_000_000),
         {:ok, default_gpu} <- parse_runbook_atom(raw, "default_gpu", @runbook_gpus),
         {:ok, lr} <- parse_runbook_lr(raw, "default_learning_rate"),
         {:ok, train_mode} <-
           parse_runbook_atom(raw, "default_training_mode", @runbook_train_modes) do
      parsed =
        %{}
        |> maybe_put(:mode, mode)
        |> maybe_put(:auto_deliver, auto_deliver)
        |> maybe_put(:max_gpu_cents, max_gpu_cents)
        |> maybe_put(:default_gpu, default_gpu)
        |> maybe_put(:default_learning_rate, lr)
        |> maybe_put(:default_training_mode, train_mode)

      {:ok, parsed}
    else
      unknown when is_list(unknown) ->
        runbook_error("Unsupported runbook field(s): #{Enum.join(Enum.sort(unknown), ", ")}.")

      {:error, reason} ->
        runbook_error(reason)
    end
  end

  def parse_runbook(_other), do: runbook_error("runbook must be a JSON object.")

  defp parse_runbook_atom(raw, key, allowed_map) do
    case Map.fetch(raw, key) do
      :error ->
        {:ok, nil}

      {:ok, nil} ->
        {:ok, nil}

      {:ok, val} when is_binary(val) ->
        case Map.fetch(allowed_map, val) do
          {:ok, atom} ->
            {:ok, atom}

          :error ->
            {:error,
             "runbook.#{key} must be one of: #{allowed_map |> Map.keys() |> Enum.sort() |> Enum.join(", ")}."}
        end

      {:ok, _other} ->
        {:error,
         "runbook.#{key} must be one of: #{allowed_map |> Map.keys() |> Enum.sort() |> Enum.join(", ")}."}
    end
  end

  defp parse_runbook_bool(raw, key) do
    case Map.fetch(raw, key) do
      :error -> {:ok, nil}
      {:ok, nil} -> {:ok, nil}
      {:ok, val} when is_boolean(val) -> {:ok, val}
      {:ok, _other} -> {:error, "runbook.#{key} must be a boolean."}
    end
  end

  defp parse_runbook_int(raw, key, min_v, max_v) do
    case Map.fetch(raw, key) do
      :error ->
        {:ok, nil}

      {:ok, nil} ->
        {:ok, nil}

      {:ok, val} when is_integer(val) and val >= min_v and val <= max_v ->
        {:ok, val}

      {:ok, _other} ->
        {:error, "runbook.#{key} must be an integer between #{min_v} and #{max_v}."}
    end
  end

  defp parse_runbook_lr(raw, key) do
    case Map.fetch(raw, key) do
      :error -> {:ok, nil}
      {:ok, nil} -> {:ok, nil}
      {:ok, val} when is_number(val) and val > 0 and val <= 1 -> {:ok, val * 1.0}
      {:ok, _other} -> {:error, "runbook.#{key} must be a number in (0, 1]."}
    end
  end

  defp runbook_error(message) do
    {:error, :invalid_runbook, message,
     "Allowed runbook fields: mode (supervised|auto), auto_deliver (boolean), max_gpu_cents (0..1000000), default_gpu (auto|L4|G4|A100|H100), default_learning_rate ((0,1]), default_training_mode (sft|rl)."}
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp cast_uuid(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> :not_found
    end
  end

  defp order_not_found(conn) do
    ExactResponse.send_error(
      conn,
      404,
      :order_not_found,
      "Your person has no Techtree order with that id.",
      "List orders at #{url(~p"/api/v1/techtree/account/orders")}."
    )
  end

  defp private_json(conn, answer),
    do: conn |> put_resp_header("cache-control", "no-store") |> json(answer)

  defp unavailable(conn) do
    ExactResponse.send_error(
      conn,
      503,
      :unavailable,
      "That could not be reached right now.",
      "Try again in a moment."
    )
  end

  @doc false
  def validation_message(error, fallback), do: Factory.format_error(error, fallback)
end
