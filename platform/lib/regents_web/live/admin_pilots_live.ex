defmodule RegentsWeb.AdminPilotsLive do
  @moduledoc "The founder's manual Techtree pilot desk. Each decision runs as the signed-in founder."
  use RegentsWeb, :live_view

  alias Regent.Primitives
  alias Regents.Techtree.Billing.{SelfServe, StripeConfig, StripeSync, WebhookQuarantine}
  alias Regents.Techtree.{Enquiries, Factory}
  alias Regents.Techtree.Projects.Package
  alias RegentsWeb.Showcase.BreakUi
  alias RegentsWeb.Techtree.{BreakUiFixtures, CoreComponents, Format}
  alias RegentsWeb.Techtree.Components.SkillInsights

  alias Regents.Techtree.Factory.{
    Fileverse,
    Offer,
    Order,
    Outreach,
    PaymentRails,
    SkillsX402Promo
  }

  @lanes [:skills, :evals, :environments, :models, :forecasting, :model_climb]
  @outreach_stages [:contacted, :replied, :committed, :pilot_opened, :declined]
  @state_filters ~w(all active paid running review delivered failed refunded)
  @desk_page_size 25
  # $150/hr = $2.50/min = 250 cents/min internal founder handling benchmark.
  @handling_cents_per_minute 250

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Regents.PubSub, "techtree:pilot_payments")

    {:ok,
     socket
     |> assign(
       page_title: "Pilot desk",
       lane: :skills,
       lanes: @lanes,
       model_tier: "standard",
       page_description: "Review orders, payments and factory results for Techtree pilots.",
       request_id: Ecto.UUID.generate(),
       notice: nil,
       receipt_order_id: nil,
       attempt_notes: [],
       selected_enquiry: nil,
       outreach: [],
       dod: dod_scoreboard([]),
       promo_slots: SkillsX402Promo.slot_summary(0),
       envs_slots: SelfServe.slot_summary(:environments, 0),
       quarantined_webhooks_count: 0,
       quarantined_webhooks: [],
       overdue_refund_orders: [],
       stripe_configured?: StripeConfig.configured?(),
       fileverse_enabled?: Fileverse.configured?(),
       state_filter: "all",
       filtered_orders: [],
       orders_page: 1,
       outreach_page: 1,
       enquiries_page: 1,
       stalled_paid_orders: [],
       staged_env_evolution: nil,
       order: nil
     )
     |> allow_upload(:materials, accept: [".gz"], max_entries: 1, max_file_size: 5_242_880)}
  end

  @impl true
  def handle_params(%{"id" => id} = params, _uri, socket) do
    if dev_break_ui_active?(params, socket) do
      mode = BreakUiFixtures.resolve_mode(params, socket)
      {:noreply, assign(socket, BreakUiFixtures.admin_pilots_show_assigns(mode, id))}
    else
      {:noreply, load_order(socket, id)}
    end
  end

  def handle_params(params, _uri, socket) do
    if dev_break_ui_active?(params, socket) do
      mode = BreakUiFixtures.resolve_mode(params, socket)

      {:noreply,
       socket
       |> assign(orders_page: 1, outreach_page: 1, enquiries_page: 1)
       |> assign(BreakUiFixtures.admin_pilots_index_assigns(mode, params))}
    else
      {:noreply, load_desk(socket, params)}
    end
  end

  defp dev_break_ui_active?(params, socket) do
    BreakUi.enabled?() and
      (is_nil(socket.assigns[:admin]) or BreakUiFixtures.resolve_mode(params, socket) != :demo)
  end

  defp load_desk(socket, params \\ %{}) do
    admin = socket.assigns.admin

    case {Factory.list_admin_pilots(actor: admin), Factory.list_pilot_outreach(actor: admin),
          Enquiries.list_enquiries(
            query: [filter: [service: [in: @lanes]]],
            actor: admin,
            page: [limit: 50]
          )} do
      {{:ok, orders}, {:ok, outreach}, {:ok, page}} ->
        enquiry = Enum.find(page.results, &(&1.id == params["enquiry"]))
        filter = normalize_filter(params["state"] || socket.assigns[:state_filter] || "all")

        assign(socket,
          order: nil,
          orders: orders,
          state_filter: filter,
          filtered_orders: filter_orders(orders, filter),
          stalled_paid_orders: stalled_paid_orders(orders),
          overdue_refund_orders: overdue_refund_orders(orders),
          promo_slots: fetch_promo_slots(),
          envs_slots: fetch_envs_slots(),
          quarantined_webhooks_count: WebhookQuarantine.pending_count(),
          quarantined_webhooks: WebhookQuarantine.list_pending(limit: 25),
          stripe_configured?: StripeConfig.configured?(),
          fileverse_enabled?: Fileverse.configured?(),
          outreach: outreach,
          figures: figures(orders, outreach),
          dod: dod_scoreboard(orders),
          enquiries: page.results,
          lane: resolve_desk_lane(enquiry, socket),
          selected_enquiry: enquiry
        )

      _ ->
        socket
        |> assign(
          orders: [],
          filtered_orders: [],
          stalled_paid_orders: [],
          outreach: [],
          figures: [],
          dod: dod_scoreboard([]),
          enquiries: [],
          order: nil
        )
        |> note(:error, "The pilot desk could not be loaded. Refresh to try again.")
    end
  end

  defp fetch_promo_slots do
    case Factory.x402_promo_slot_status() do
      {:ok, summary} -> summary
      _ -> SkillsX402Promo.slot_summary(0)
    end
  end

  defp fetch_envs_slots do
    case Factory.self_serve_slot_status(:environments) do
      {:ok, summary} -> summary
      _ -> SelfServe.slot_summary(:environments, 0)
    end
  end

  defp resolve_desk_lane(nil, socket), do: socket.assigns[:lane] || :skills
  defp resolve_desk_lane(enquiry, _socket), do: enquiry.service

  @impl true
  def handle_info({:pilot_payment_verified, id}, socket) do
    cond do
      (socket.assigns.live_action == :show and socket.assigns.order) &&
          socket.assigns.order.id == id ->
        {:noreply,
         socket
         |> load_order(id)
         |> note(:info, "Payment received. Review the receipt before approving it.")}

      socket.assigns.live_action == :show ->
        {:noreply,
         socket
         |> note(:info, "Payment received for another pilot.")
         |> assign(:receipt_order_id, id)}

      true ->
        {:noreply,
         socket
         |> load_desk()
         |> note(:info, "Payment received for another pilot.")
         |> assign(:receipt_order_id, id)}
    end
  end

  def handle_info({:pilot_order_updated, id}, socket) do
    cond do
      (socket.assigns.live_action == :show and socket.assigns.order) &&
          socket.assigns.order.id == id ->
        {:noreply, load_order(socket, id)}

      socket.assigns.live_action == :show ->
        {:noreply, socket}

      true ->
        {:noreply, load_desk(socket)}
    end
  end

  @impl true
  def handle_event("filter_state", %{"state" => raw}, socket) do
    filter = normalize_filter(raw)

    {:noreply,
     assign(socket,
       state_filter: filter,
       filtered_orders: filter_orders(socket.assigns.orders || [], filter),
       orders_page: 1
     )}
  end

  def handle_event("orders_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :orders_page, Format.parse_page(page))}
  end

  def handle_event("outreach_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :outreach_page, Format.parse_page(page))}
  end

  def handle_event("enquiries_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :enquiries_page, Format.parse_page(page))}
  end

  def handle_event("select_quote", %{"pilot" => attrs}, socket) do
    lane = Enum.find(@lanes, socket.assigns.lane, &(to_string(&1) == attrs["lane"]))
    tier = if attrs["model_tier"] == "moe", do: "moe", else: "standard"
    {:noreply, assign(socket, lane: lane, model_tier: tier)}
  end

  def handle_event("log_outreach", %{"outreach" => raw}, socket) do
    attrs =
      raw
      |> Enum.reject(fn {_k, v} -> v in [nil, ""] end)
      |> Map.new(fn
        {"lane", v} ->
          {"lane", Enum.find(@lanes, :skills, &(to_string(&1) == v))}

        {"stage", v} ->
          {"stage", Enum.find(@outreach_stages, :contacted, &(to_string(&1) == v))}

        {k, v} when is_binary(v) ->
          {k, String.trim(v)}

        pair ->
          pair
      end)

    case Factory.create_pilot_outreach(attrs, actor: socket.assigns.admin) do
      {:ok, _created} ->
        {:noreply, socket |> load_desk() |> note(:info, "Outreach logged.")}

      {:error, error} ->
        {:noreply, failure(socket, error)}
    end
  end

  def handle_event("update_outreach_stage", %{"outreach_id" => id, "stage" => raw_stage}, socket) do
    admin = socket.assigns.admin
    stage = Enum.find(@outreach_stages, &(to_string(&1) == raw_stage))

    with {:ok, uuid} <- Ecto.UUID.cast(id),
         true <- not is_nil(stage),
         {:ok, %Outreach{} = entry} <- Factory.get_pilot_outreach(uuid, actor: admin),
         {:ok, _updated} <- Factory.update_pilot_outreach(entry, %{stage: stage}, actor: admin) do
      {:noreply, socket |> load_desk() |> note(:info, "Outreach stage updated.")}
    else
      _ ->
        {:noreply, note(socket, :error, "Could not update outreach stage.")}
    end
  end

  def handle_event("adopt", %{"pilot" => attrs}, socket) do
    attrs = Map.reject(attrs, fn {_key, value} -> value == "" end)

    case invoice_attrs(attrs) do
      {:ok, terms} ->
        apply_action(
          socket,
          &Factory.adopt_pilot(
            &1,
            Map.take(terms, ["model_tier", "diagnostic_fee_cents", "payer_wallet"]),
            &2
          ),
          "Request converted into a draft invoice."
        )

      {:error, msg} ->
        {:noreply, note(socket, :error, msg)}
    end
  end

  def handle_event("open", %{"pilot" => attrs}, socket) do
    attrs = attrs |> Enum.reject(fn {_k, v} -> v == "" end) |> Map.new()

    with {:ok, terms} <- invoice_attrs(attrs),
         {:ok, order} <- Factory.open_pilot(terms, actor: socket.assigns.admin) do
      {:noreply,
       push_patch(assign(socket, :request_id, Ecto.UUID.generate()),
         to: ~p"/admin/techtree/pilots/#{order.id}"
       )}
    else
      {:error, error} -> {:noreply, failure(socket, error)}
    end
  end

  def handle_event("validate_upload", _, socket), do: {:noreply, socket}

  # LiveView supplies its own temporary path after enforcing the 5 MiB upload limit.
  # sobelow_skip ["Traversal.FileModule"]
  def handle_event("upload_materials", _params, socket) do
    if match?({[_entry], []}, uploaded_entries(socket, :materials)) do
      [result] =
        consume_uploaded_entries(socket, :materials, fn %{path: path}, _ ->
          bytes = File.read!(path)

          {:ok,
           Factory.submit_pilot_materials(socket.assigns.order.id, Base.encode64(bytes),
             actor: socket.assigns.admin
           )}
        end)

      {:noreply, applied(socket, result, "Materials validated and saved for review.")}
    else
      {:noreply, note(socket, :error, "Choose a complete .tar.gz archive up to 5 MB.")}
    end
  end

  def handle_event("refresh", _, socket),
    do: {:noreply, load_order(socket, socket.assigns.order.id)}

  def handle_event("record_call", %{"call_notes" => notes}, socket) do
    apply_action(
      socket,
      &Factory.log_pilot_call(&1, %{call_notes: notes}, &2),
      "Call notes saved."
    )
  end

  def handle_event("record_handling", %{"handling_minutes" => minutes}, socket) do
    apply_action(
      socket,
      &Factory.record_handling(&1, %{handling_minutes: minutes}, &2),
      "Minutes saved."
    )
  end

  def handle_event("invoice_sent", _, socket),
    do:
      apply_action(
        socket,
        &Factory.send_pilot_invoice/2,
        "Invoice and material request marked sent."
      )

  def handle_event("save_stripe_quote", %{"quote" => attrs}, socket) do
    case dollars_to_cents(attrs["amount_dollars"]) do
      {:ok, cents} ->
        apply_action(
          socket,
          &Factory.quote_skills_promo(
            &1,
            %{
              stripe_payment_link: String.trim(attrs["stripe_payment_link"] || ""),
              amount_cents: cents
            },
            &2
          ),
          "Quote and card checkout are ready on the customer’s order."
        )

      :error ->
        {:noreply, note(socket, :error, "Enter the quote in dollars and cents.")}
    end
  end

  def handle_event("verify_payment", %{"hash" => hash}, socket),
    do:
      apply_action(
        socket,
        &Factory.confirm_pilot_payment(&1.id, String.trim(hash), &2),
        "Payment receipt verified. Approval is a separate step."
      )

  def handle_event("record_stripe_payment", %{"payment" => attrs}, socket) do
    case dollars_to_cents(attrs["amount_dollars"]) do
      {:ok, cents} ->
        receipt = %{
          receipt_reference: String.trim(attrs["receipt_reference"] || ""),
          client_reference_id: String.trim(attrs["client_reference_id"] || ""),
          amount_cents: cents,
          currency: "usd"
        }

        notice =
          if socket.assigns.order.state == :cancelled,
            do: "Stripe receipt recorded. A full refund is due.",
            else: "Stripe receipt recorded. Approve the payment before starting."

        apply_action(
          socket,
          &Factory.confirm_skills_promo_payment(&1, receipt, &2),
          notice
        )

      :error ->
        {:noreply,
         note(socket, :error, "Enter the paid amount from Stripe in dollars and cents.")}
    end
  end

  def handle_event("record_legacy_payment", %{"payment" => attrs}, socket) do
    attrs = Map.reject(attrs, &(&1 == {"receipt_paid_at", ""}))

    apply_action(
      socket,
      &Factory.record_legacy_payment(&1, attrs, &2),
      "Original quote settlement recorded. Review and approve the payment separately."
    )
  end

  def handle_event("approve_payment", _, socket),
    do: apply_action(socket, &Factory.approve_pilot_payment/2, "Payment approved.")

  def handle_event("approve_materials", _, socket),
    do: apply_action(socket, &Factory.approve_pilot_materials/2, "Materials approved.")

  def handle_event("start", %{"cap_dollars" => cap}, socket) do
    max_cents = Order.pilot_cogs_max_cents(socket.assigns.order)

    case dollars_to_cents(cap) do
      {:ok, cents} when cents > 0 and cents <= max_cents ->
        apply_action(
          socket,
          &Factory.start_pilot(&1, %{cogs_cap_cents: cents}, &2),
          "Released to the factory for a capped Colab run."
        )

      _ ->
        {:noreply,
         note(
           socket,
           :error,
           "Enter a positive cap of at most #{money(max_cents)}, in whole cents."
         )}
    end
  end

  def handle_event("handoff", %{"handoff" => attrs}, socket) do
    case handoff_attrs(socket.assigns.order, attrs) do
      {:ok, details} ->
        apply_action(
          socket,
          &Factory.handoff_pilot(&1, details, &2),
          "Results released to the customer's account."
        )

      :error ->
        {:noreply, note(socket, :error, "Enter the actual cost in dollars and cents.")}
    end
  end

  def handle_event("end_prepaid", _, socket),
    do:
      apply_action(
        socket,
        &Factory.end_prepaid_pilot/2,
        "Pilot closed. The full prepayment is now due back to the customer."
      )

  def handle_event("verify_refund", %{"hash" => hash}, socket),
    do:
      apply_action(
        socket,
        &Factory.confirm_pilot_refund(&1.id, String.trim(hash), &2),
        "Refund receipt verified."
      )

  def handle_event("submit_manual_refund", %{"refund" => attrs}, socket) do
    case dollars_to_cents(attrs["amount_dollars"]) do
      {:ok, cents} when cents > 0 ->
        params = %{
          refund_cents: cents,
          refund_transaction_hash: String.trim(attrs["transaction_hash"] || ""),
          manual_refund_note: String.trim(attrs["note"] || ""),
          cancel_job: attrs["cancel_job"] == "true"
        }

        apply_action(
          socket,
          &Factory.issue_manual_refund(&1, params, &2),
          "Manual #{money(cents)} refund recorded."
        )

      _ ->
        {:noreply,
         note(socket, :error, "Enter a positive refund amount in dollars and cents (e.g. 1.00).")}
    end
  end

  def handle_event("trigger_stripe_refund", _params, socket) do
    apply_action(
      socket,
      &Factory.trigger_stripe_refund(&1, &2),
      "Stripe refund queued via Oban."
    )
  end

  def handle_event("reconcile_stripe_order", _params, socket) do
    case reconcile_selected_stripe_order(socket) do
      {:ok, outcome} ->
        {:noreply,
         socket
         |> load_order(socket.assigns.order.id)
         |> note(:info, "Stripe reconciliation finished: #{format_sync_outcome(outcome)}.")}

      {:error, message} ->
        {:noreply, note(socket, :error, message)}
    end
  end

  def handle_event("replay_quarantine_dry_run", _params, socket) do
    {:noreply, run_quarantine_replay(socket, true)}
  end

  def handle_event("replay_quarantine_live", _params, socket) do
    {:noreply, run_quarantine_replay(socket, false)}
  end

  def handle_event("discard_quarantined_webhook", %{"id" => id}, socket) do
    with :ok <- require_founder_write(socket),
         :ok <- WebhookQuarantine.discard(id) do
      {:noreply,
       socket
       |> load_desk()
       |> note(:info, "Quarantined webhook discarded.")}
    else
      {:error, msg} when is_binary(msg) -> {:noreply, note(socket, :error, msg)}
      :not_found -> {:noreply, note(socket, :error, "Quarantined webhook was already resolved.")}
      _ -> {:noreply, note(socket, :error, "Invalid quarantined webhook ID.")}
    end
  end

  def handle_event("sync_fileverse", _params, socket) do
    apply_action(
      socket,
      &Factory.sync_order_fileverse(&1, &2),
      "Fileverse.io links refreshed."
    )
  end

  def handle_event("record_stripe_refund", %{"refund" => attrs}, socket) do
    case dollars_to_cents(attrs["amount_dollars"]) do
      {:ok, cents} ->
        receipt = %{
          refund_reference: String.trim(attrs["refund_reference"] || ""),
          amount_cents: cents
        }

        apply_action(
          socket,
          &Factory.confirm_skills_promo_refund(&1, receipt, &2),
          "Stripe refund recorded."
        )

      :error ->
        {:noreply,
         note(socket, :error, "Enter the refunded amount from Stripe in dollars and cents.")}
    end
  end

  defp handoff_attrs(order, attrs) do
    details = %{
      handoff_explanation: attrs["explanation"],
      include_trace: attrs["include_trace"] == "true"
    }

    if Order.skills_promo?(order) do
      with {:ok, cents} <- dollars_to_cents(attrs["actual_cost_dollars"]) do
        {:ok, Map.merge(details, %{include_trace: false, actual_cost_cents: cents})}
      end
    else
      {:ok, details}
    end
  end

  defp apply_action(socket, action, success),
    do:
      {:noreply,
       applied(socket, action.(socket.assigns.order, actor: socket.assigns.admin), success)}

  defp applied(socket, {:ok, _}, success),
    do: socket |> load_order(socket.assigns.order.id) |> note(:info, success)

  defp applied(socket, {:error, error}, _success), do: failure(socket, error)
  defp failure(socket, error) when is_binary(error), do: note(socket, :error, error)

  defp failure(socket, error),
    do:
      note(
        socket,
        :error,
        Factory.format_error(
          error,
          "This change could not be saved. Refresh the order and try again."
        )
      )

  defp note(socket, tone, message),
    do: assign(socket, notice: {to_string(tone), message}, receipt_order_id: nil)

  defp load_order(socket, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, %Order{} = order} <- Factory.get_admin_pilot(uuid, actor: socket.assigns.admin) do
      assign(socket,
        order: order,
        skills_promo?: Order.skills_promo?(order),
        lane: order.lane,
        model_tier: order.model_tier || "standard",
        attempt_notes: Factory.pilot_review_notes(order, actor: socket.assigns.admin),
        staged_env_evolution: resolve_env_evolution(order, socket.assigns.admin),
        refund: Factory.pilot_refund(order),
        stripe_configured?: StripeConfig.configured?()
      )
    else
      _ -> assign(socket, order: nil, staged_env_evolution: nil)
    end
  end

  defp resolve_env_evolution(%Order{staged_sha256: sha} = order, admin) when is_binary(sha) do
    case Factory.pilot_review_package(order.id, actor: admin) do
      {:ok, bytes} when is_binary(bytes) ->
        case Package.read(bytes, expected_line: order.lane) do
          {:ok, %{env_evolution: %{} = env}} -> env
          _ -> live_env_evolution(order)
        end

      _ ->
        live_env_evolution(order)
    end
  end

  defp resolve_env_evolution(%Order{} = order, _admin), do: live_env_evolution(order)

  defp live_env_evolution(%Order{live_progress: %{"env_evolution" => %{} = env}}), do: env
  defp live_env_evolution(_), do: nil

  defp runbook_field(%Order{runbook: %{} = runbook}, key) do
    Map.get(runbook, key) || Map.get(runbook, Atom.to_string(key))
  end

  defp runbook_field(_, _), do: nil

  # Desk summary figures separating Qualified Outreach (573(d)) from Orders Requested,
  # plus Founder Contribution-per-Job across delivered/closed paid jobs.
  @doc false
  def figures(orders, outreach \\ []) do
    minutes = for %{handling_minutes: m} when is_integer(m) <- orders, do: m

    closed_paid_contributions =
      for order <- orders,
          Order.closed?(order) and not is_nil(order.paid_at),
          do: contribution_per_job(order).contribution_cents

    avg_contrib =
      if closed_paid_contributions == [],
        do: "—",
        else:
          money(round(Enum.sum(closed_paid_contributions) / length(closed_paid_contributions)))

    [
      {"Qualified Outreach", length(outreach)},
      {"Orders Requested", length(orders)},
      {"Delivered", Enum.count(orders, &(&1.state == :delivered))},
      {"Adopted", Enum.count(orders, &(&1.adoption_status in [:revised, :test]))},
      {"Minutes", if(minutes == [], do: "—", else: round(Enum.sum(minutes) / length(minutes)))},
      {"Avg Contribution", avg_contrib}
    ]
  end

  @doc """
  Computes the 5/3/1 commercial pilot Definition-of-Done scoreboard:
  - `paid_pilots` (`X / 5`): paid pilots not cancelled/failed with full refund
  - `adopted_pilots` (`Y / 3`): delivered orders independently reported as adopted (`:revised` or `:test`)
  - `repeat_paid_teams` (`Z / 1`): distinct customer teams/accounts with >= 2 paid pilots
  - `negative_diagnostics_paid`: delivered paid pilots that settled on a negative/diagnostic verdict with positive net receipts
  """
  @spec dod_scoreboard([Order.t()]) :: map()
  def dod_scoreboard(orders) when is_list(orders) do
    paid = Enum.filter(orders, &paid_pilot?/1)

    adopted =
      Enum.count(orders, fn o ->
        o.state == :delivered and o.adoption_status in [:revised, :test]
      end)

    repeat_teams =
      paid
      |> Enum.map(&team_key/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.frequencies()
      |> Enum.count(fn {_team, count} -> count >= 2 end)

    negative_paid = Enum.count(orders, &negative_diagnostic_paid?/1)

    %{
      paid_pilots: length(paid),
      paid_target: 5,
      adopted_pilots: adopted,
      adopted_target: 3,
      repeat_paid_teams: repeat_teams,
      repeat_target: 1,
      negative_diagnostics_paid: negative_paid
    }
  end

  @doc """
  Computes Founder Contribution-per-Job at the $150/hr ($2.50/min = 250 cents/min)
  internal handling benchmark:
  `net_receipts_cents - accounted_compute_cents - round(handling_minutes * 250)`.
  """
  @spec contribution_per_job(Order.t()) :: %{
          net_receipts_cents: integer(),
          accounted_compute_cents: integer(),
          handling_minutes: non_neg_integer(),
          handling_cost_cents: non_neg_integer(),
          contribution_cents: integer()
        }
  def contribution_per_job(%Order{} = order) do
    receipts = net_receipts_cents(order)
    compute = accounted_compute_cents(order)

    mins =
      if is_integer(order.handling_minutes) and order.handling_minutes > 0,
        do: order.handling_minutes,
        else: 0

    handling_cents = round(mins * @handling_cents_per_minute)

    %{
      net_receipts_cents: receipts,
      accounted_compute_cents: compute,
      handling_minutes: mins,
      handling_cost_cents: handling_cents,
      contribution_cents: receipts - compute - handling_cents
    }
  end

  defp paid_pilot?(%Order{} = order) do
    not is_nil(order.paid_at) and order.state not in [:cancelled, :failed] and
      order.amount_due_cents != 0
  end

  defp team_key(%Order{} = order) do
    company =
      case order.customer_company do
        c when is_binary(c) -> String.trim(String.downcase(c))
        _ -> ""
      end

    cond do
      company != "" -> {:company, company}
      is_integer(order.human_account_id) -> {:account, order.human_account_id}
      is_binary(order.id) -> {:order, order.id}
      true -> nil
    end
  end

  defp negative_diagnostic_paid?(%Order{} = order) do
    receipts = net_receipts_cents(order)
    verdict = staged_verdict_atom(order.staged_verdict)

    order.state == :delivered and not is_nil(order.paid_at) and receipts > 0 and
      ((not is_nil(verdict) and not Offer.accepted?(order.lane, verdict)) or
         (is_integer(order.accepted_max_cents) and receipts < order.accepted_max_cents))
  end

  defp staged_verdict_atom(v) when v in ["improved", :improved], do: :improved
  defp staged_verdict_atom(v) when v in ["inconclusive", :inconclusive], do: :inconclusive
  defp staged_verdict_atom(v) when v in ["not_improved", :not_improved], do: :not_improved
  defp staged_verdict_atom(v) when v in ["pass_bar_met", :pass_bar_met], do: :pass_bar_met

  defp staged_verdict_atom(v) when v in ["pass_bar_not_met", :pass_bar_not_met],
    do: :pass_bar_not_met

  defp staged_verdict_atom(v) when v in ["completed", :completed], do: :completed

  defp staged_verdict_atom(v) when v in ["insufficient_tasks", :insufficient_tasks],
    do: :insufficient_tasks

  defp staged_verdict_atom(_), do: nil

  defp net_receipts_cents(%Order{paid_at: nil}), do: 0

  defp net_receipts_cents(%Order{amount_due_cents: due}) when is_integer(due), do: max(due, 0)

  defp net_receipts_cents(%Order{accepted_max_cents: max_c, refund_cents: ref})
       when is_integer(max_c),
       do: max(max_c - (ref || 0), 0)

  defp net_receipts_cents(%Order{quote_amount: micros, refund_cents: ref})
       when is_integer(micros),
       do: max(Order.quote_cents(micros) - (ref || 0), 0)

  defp net_receipts_cents(_), do: 0

  defp accounted_compute_cents(%Order{failure_accounting: %{"accounted_cents" => n}})
       when is_number(n) and n >= 0,
       do: round(n)

  defp accounted_compute_cents(_), do: 0

  defp outreach_stages, do: @outreach_stages
  defp pilot_lanes, do: @lanes
  defp progress_pct(value, target), do: round(Format.share_pct(value, target))
  defp non_neg_int(n) when is_integer(n), do: max(0, n)
  defp non_neg_int(_), do: 0

  defp format_figure(n) when is_integer(n), do: Format.int(n)
  defp format_figure(other), do: other

  defp present?(value) when is_binary(value), do: String.trim(value) != ""
  defp present?(_), do: false

  defp format_score(score) when is_number(score), do: Format.number(score, 3)
  defp format_score(nil), do: "unmeasured"
  defp format_score(other), do: to_string(other)

  defp human_refund_state(:not_due), do: "None"
  defp human_refund_state(:refund_due), do: "Refund due"
  defp human_refund_state(:refund_submitted), do: "Refund submitted"
  defp human_refund_state(:refunded), do: "Refunded"
  defp human_refund_state(:refund_failed), do: "Refund failed"
  defp human_refund_state(nil), do: "None"
  defp human_refund_state(other), do: state_name(other)

  defp desk_page_size, do: @desk_page_size

  # The customer's adoption plan, then how it went once they report it.
  defp adoption_answers(order) do
    plan = [
      {"Workflow", order.adoption_workflow},
      {"Setup", order.adoption_setup},
      {"Owner", order.adoption_owner},
      {"Target", order.adoption_target},
      {"Failure cost today", order.adoption_failure_cost},
      {"Deployment blocker", order.adoption_blocker}
    ]

    if order.adoption_reported_at,
      do:
        plan ++
          [
            {"Status", Keyword.fetch!(Order.adoption_statuses(order), order.adoption_status)},
            {"Next job", order.return_trigger}
          ],
      else: plan
  end

  defp minutes(count) when is_integer(count), do: Format.plural(count, "minute", "minutes")
  defp minutes(_), do: "0 minutes"

  defp note_outcome(nil, _), do: "No completed measurement was recorded."

  defp note_outcome(%{"status" => "invalid_proposal", "reason" => "invalid_task"}, _),
    do: "Discarded before scoring. The proposed task failed validation."

  defp note_outcome(%{"status" => "invalid_proposal"}, _),
    do: "Discarded before scoring. The proposal had an invalid format."

  defp note_outcome(%{"decision" => "keep", "score" => score}, %{"score_before" => nil}),
    do: "Kept as the first measured candidate. Observed score #{format_score(score)}."

  defp note_outcome(%{"decision" => decision, "score" => score, "retained_score" => retained}, _) do
    action = if decision == "keep", do: "Kept", else: "Discarded"
    "#{action}. Observed score #{format_score(score)}. Retained score #{format_score(retained)}."
  end

  defp invoice_message(order) do
    if Order.skills_promo?(order),
      do: card_quote_message(order),
      else: wallet_invoice_message(order)
  end

  defp card_quote_message(order) do
    """
    Hi #{order.customer_contact_name || "there"},

    Your quote for “#{order.title}” is ready. The maximum charge is #{money(order.accepted_max_cents)}.
    Sign in to Regents and open your order to pay by card through Stripe.

    #{customer_order(order)}
    """
    |> String.trim()
  end

  defp wallet_invoice_message(order) do
    """
    Hi #{order.customer_contact_name || "there"},

    Your #{state_name(order.lane)} pilot for “#{order.title}” is ready. Sign in to your existing Regents account, open your order and authorize #{usd(order.accepted_max_cents)} USDC on Base.

    #{Order.pilot_intake(order)}

    #{customer_order(order)}

    #{Order.pilot_terms(order)}

    I’ll review payment and materials before starting.
    """
    |> String.trim()
  end

  defp handoff_message(order) do
    """
    Hi #{order.customer_contact_name || "there"},

    The results for “#{order.title}” are ready in your Regents account.

    #{order.handoff_explanation}

    Order and results: #{customer_order(order)}
    Project: #{RegentsWeb.Endpoint.url()}/techtree/account/projects/#{order.delivered_project_id}
    Download: #{RegentsWeb.Endpoint.url()}/techtree/account/projects/#{order.delivered_project_id}/package
    #{if order.include_trace, do: "Customer-safe trace: " <> customer_order(order) <> "/trace"}
    """
    |> String.trim()
  end

  attr(:lane, :atom, required: true)
  attr(:model_tier, :string, required: true)
  attr(:editable_lane, :boolean, default: true)

  defp quote_fields(assigns) do
    assigns =
      assign(assigns, lanes: @lanes, quote: Order.lane_terms(assigns.lane, assigns.model_tier))

    ~H"""
    <label :if={@editable_lane}>
      Factory lane
      <select name="pilot[lane]">
        <option
          :for={lane <- @lanes}
          value={lane}
          selected={lane == @lane}
        >
          {state_name(lane)}
        </option>
      </select>
    </label>
    <label :if={@lane == :models}>
      Model tier
      <select name="pilot[model_tier]">
        <option value="standard" selected={@model_tier == "standard"}>Standard · 3B–14B</option>
        <option value="moe" selected={@model_tier == "moe"}>MoE · 20B–35B</option>
      </select>
    </label>
    <p class="pilot-desk__quote" data-quote={@quote.offer}>
      Customer price <strong>{money(@quote.price_cents)}</strong>
      · Maximum compute <strong>{money(@quote.cogs_max_cents)}</strong>
    </p>
    <p>{@quote.terms}</p>
    <p :if={@lane == :skills}>A valid diagnostic retains $20 and returns $129 to the customer.</p>
    <label :if={@lane != :skills}>
      Retained fee for a valid diagnostic (USD)
      <input
        name="pilot[diagnostic_dollars]"
        type="number"
        min="0"
        max={usd(@quote.price_cents)}
        step="0.01"
        required
      />
    </label>
    """
  end

  defp invoice_attrs(%{"diagnostic_dollars" => amount} = attrs) do
    case dollars_to_cents(amount) do
      {:ok, cents} ->
        {:ok, attrs |> Map.delete("diagnostic_dollars") |> Map.put("diagnostic_fee_cents", cents)}

      _ ->
        {:error, "Enter the retained diagnostic fee in whole cents, including zero if agreed."}
    end
  end

  defp invoice_attrs(attrs), do: {:ok, attrs}

  defp dollars_to_cents(text) when is_binary(text) do
    if Regex.match?(~r/\A[0-9]{1,8}(?:\.[0-9]{1,2})?\z/, text),
      do: {:ok, text |> Decimal.new() |> Decimal.mult(100) |> Decimal.to_integer()},
      else: :error
  end

  defp dollars_to_cents(_), do: :error

  defp usd(cents) when is_integer(cents) do
    sign = if cents < 0, do: "-", else: ""

    sign <>
      (cents
       |> abs()
       |> Decimal.new()
       |> Decimal.div(100)
       |> Decimal.round(2)
       |> Decimal.to_string(:normal))
  end

  defp usd(_), do: ""

  defp quoted_price(%{accepted_max_cents: amount}) when is_integer(amount), do: amount

  defp quoted_price(%{quote_amount: amount}) when is_integer(amount),
    do: Order.quote_cents(amount)

  defp quoted_price(_), do: nil

  defp displayed_price(%{offer: nil, quote_amount: micros}) when is_integer(micros),
    do: Format.number(Decimal.div(Decimal.new(micros), 1_000_000), 6) <> " USDC"

  defp displayed_price(order), do: money(quoted_price(order))

  defp pending_request?(order),
    do:
      is_nil(order.offer) and is_nil(order.quote_amount) and
        order.state in [:requested, :checking]

  defp legacy_quote?(order), do: is_nil(order.offer) and not is_nil(order.quote_amount)

  defp email_draft(email, subject, body) when is_binary(email) do
    if Regex.match?(~r/\A[^@,;:?&#%<>\s]+@[^@,;:?&#%<>\s]+\.[^@,;:?&#%<>\s]+\z/u, email) and
         not Regex.match?(~r/[\p{Cc}\p{Cf}]/u, email) do
      recipient = URI.encode(email, &(URI.char_unreserved?(&1) or &1 == ?@))
      subject = String.replace(subject, ~r/[\p{Cc}\p{Cf}]+/u, " ")
      "mailto:" <> recipient <> "?" <> URI.encode_query([subject: subject, body: body], :rfc3986)
    end
  end

  defp email_draft(_, _, _), do: nil

  defp customer_order(order),
    do: "#{RegentsWeb.Endpoint.url()}/techtree/account/orders/#{order.id}"

  defp money(nil), do: "Pending"
  defp money(cents) when is_integer(cents), do: Format.cents(cents)

  defp upload_error(:too_many_files), do: "Choose a single archive."
  defp upload_error(_), do: "Choose a .tar.gz archive of up to 5 MB."

  defp stamp(%DateTime{} = dt),
    do: Format.format_datetime(dt, format: "%b %-d, %Y · %H:%M UTC")

  defp stamp(_), do: "—"

  defp order_status(%{state: :intake} = order) do
    if Order.skills_promo?(order), do: "Needs card quote", else: state_name(order.state)
  end

  defp order_status(%{state: :awaiting_payment, paid_at: nil}), do: "Awaiting payment"

  defp order_status(%{state: state, started_at: nil}) when state in [:awaiting_payment, :paid],
    do: "Paid · awaiting founder start"

  defp order_status(%{state: :paid}), do: "Queued for factory"
  defp order_status(order), do: state_name(order.state)

  defp review_open?(order),
    do: is_nil(order.started_at) and order.state in [:quoted, :awaiting_payment, :paid]

  defp call_open?(order),
    do:
      is_nil(order.started_at) and
        order.state in [:requested, :checking, :quoted, :intake, :awaiting_payment, :paid]

  defp state_name(:review), do: "Ready for review"
  defp state_name(:model_climb), do: "Model Climb"

  defp state_name(state),
    do: state |> to_string() |> String.replace("_", " ") |> String.capitalize()

  defp state_filters, do: @state_filters

  defp normalize_filter(val) when val in @state_filters, do: val
  defp normalize_filter(_), do: "all"

  defp filter_orders(orders, "all"), do: orders

  defp filter_orders(orders, "active"),
    do: Enum.filter(orders, &(&1.state in [:paid, :running, :awaiting_decision, :review]))

  defp filter_orders(orders, "refunded"),
    do: Enum.filter(orders, &(not is_nil(&1.refunded_at)))

  defp filter_orders(orders, state_str),
    do: Enum.filter(orders, &(Atom.to_string(&1.state) == state_str))

  defp stalled_paid_orders(orders) do
    cutoff = DateTime.add(DateTime.utc_now(), -120, :second)

    Enum.filter(orders, fn o ->
      o.state == :paid and match?(%DateTime{}, o.started_at) and
        DateTime.compare(o.started_at, cutoff) == :lt
    end)
  end

  defp overdue_refund_orders(orders) do
    Enum.filter(orders, &overdue_refund?/1)
  end

  defp overdue_refund?(
         %Order{
           state: state,
           paid_at: %DateTime{},
           refunded_at: nil,
           refund_cents: cents
         } = order
       )
       when state in [:delivered, :failed, :cancelled] and is_integer(cents) and cents > 0 do
    closed_at = order.delivered_at || order.cancelled_at || order.requested_at
    cutoff = DateTime.add(DateTime.utc_now(), -86_400, :second)
    match?(%DateTime{}, closed_at) and DateTime.compare(closed_at, cutoff) == :lt
  end

  defp overdue_refund?(_order), do: false

  defp automated_stripe_refund_eligible?(%Order{} = order, skills_promo?) do
    Order.stripe_rail?(order) and not is_nil(order.paid_at) and is_nil(order.refunded_at) and
      (not skills_promo? or present?(order.stripe_payment_intent_id))
  end

  defp automated_stripe_refund_eligible?(_, _), do: false

  defp require_founder_write(socket) do
    cond do
      Regents.read_only?() ->
        {:error, "Site is currently in read-only mode."}

      not Regents.pilot_founder?(socket.assigns[:admin]) ->
        {:error, "Founder access required."}

      true ->
        :ok
    end
  end

  defp reconcile_selected_stripe_order(socket) do
    order = socket.assigns[:order]

    with :ok <- require_founder_write(socket),
         true <- match?(%Order{}, order) || {:error, "Order not loaded."},
         true <-
           Order.stripe_rail?(order) || {:error, "Reconciliation applies only to Stripe orders."},
         true <-
           present?(order.stripe_checkout_session_id) ||
             {:error, "No Stripe Checkout Session ID is bound to this order."},
         true <- StripeConfig.configured?() || {:error, "Stripe billing is not configured."} do
      case StripeSync.sync_checkout_session(order.stripe_checkout_session_id) do
        {:ok, outcome} -> {:ok, outcome}
        {:error, {_status, msg}} -> {:error, "Stripe sync failed: #{msg}"}
        {:error, reason} -> {:error, "Stripe sync failed: #{inspect(reason)}"}
      end
    end
  end

  defp run_quarantine_replay(socket, dry_run?) do
    case require_founder_write(socket) do
      {:error, msg} ->
        note(socket, :error, msg)

      :ok ->
        result = WebhookQuarantine.replay_all(dry_run: dry_run?)
        summary = format_quarantine_replay_summary(result, dry_run?)
        updated = if dry_run?, do: socket, else: load_desk(socket)
        note(updated, :info, summary)
    end
  end

  defp format_quarantine_replay_summary(%{quarantine: {:ok, q}, dead_letters: dlq}, dry_run?) do
    prefix = if dry_run?, do: "Dry-run", else: "Replay"
    dlq_note = format_dlq_summary(dlq)

    "#{prefix}: checked #{q.checked}, replayed #{q.replayed}, recorded #{q.recorded}, " <>
      "still invalid #{q.still_invalid}#{dlq_note}."
  end

  defp format_quarantine_replay_summary(
         %{quarantine: {:error, :billing_not_configured}},
         _dry_run?
       ) do
    "Stripe webhook secret is not configured; cannot verify quarantined payloads."
  end

  defp format_quarantine_replay_summary(_other, _dry_run?),
    do: "Quarantine replay completed."

  defp format_dlq_summary({:ok, %{retried: n}}) when is_integer(n) and n > 0,
    do: " · retried #{n} Oban DLQ jobs"

  defp format_dlq_summary(_), do: ""

  defp format_sync_outcome(:paid), do: "paid (order funded)"
  defp format_sync_outcome(:already_paid), do: "already paid"
  defp format_sync_outcome(:late_payment_refund_due), do: "late payment captured — refund queued"
  defp format_sync_outcome(:expired), do: "checkout expired (slot released)"
  defp format_sync_outcome(:mismatch), do: "session mismatch rejected (see logs)"
  defp format_sync_outcome(:older), do: "skipped older sync"
  defp format_sync_outcome(other), do: to_string(other)

  defp rail_label(%Order{payment_rail: "stripe_checkout"}), do: "Stripe Checkout"
  defp rail_label(%Order{offer: "skills-pilot-card-v1"}), do: "Stripe card"

  defp rail_label(%Order{payment_reference: ref}) when is_binary(ref) do
    case PaymentRails.parse_rail_from_reference(ref) do
      {:stripe, _} -> "Stripe Checkout"
      {:tempo, _} -> "Tempo MPP"
      {:arc, %{rail: "arc_x402"}} -> "Arc x402"
      {:arc, _} -> "Arc USDC"
      :base -> if String.starts_with?(ref, "base:x402:"), do: "Base x402", else: "Base USDC"
    end
  end

  defp rail_label(_), do: "Manual"

  defp default_manual_refund_cents(%Order{accepted_max_cents: cents})
       when is_integer(cents) and cents > 0,
       do: cents

  defp default_manual_refund_cents(_), do: 100

  defp short_wallet(nil), do: "—"

  defp short_wallet(w) when is_binary(w) and byte_size(w) > 12,
    do: String.slice(w, 0, 6) <> "…" <> String.slice(w, -4, 4)

  defp short_wallet(w), do: w

  defp progress_stage(%Order{live_progress: %{"stage" => s}}) when is_binary(s) and s != "",
    do: s

  defp progress_stage(_), do: nil

  defp progress_message(%Order{live_progress: %{"message" => m}}) when is_binary(m) and m != "",
    do: m

  defp progress_message(_), do: nil

  defp progress_events(%Order{live_progress: %{"events" => events}}) when is_list(events),
    do: Enum.reverse(events)

  defp progress_events(_), do: []
end
