defmodule RegentsWeb.Techtree.OrdersLive do
  @moduledoc """
  The signed-in person's Techtree Uplift Factory orders
  (`Regents.Techtree.Factory.Order`), listed newest first at
  `/techtree/account/orders`, and each order's detail page at
  `/techtree/account/orders/:id`.

  Every read and cancellation goes strictly through `Regents.Techtree.Factory`
  Ash domain code interfaces with `actor: Identity.human_actor(socket)`. Only
  the ordering person's own orders are visible; an order belonging to someone
  else or a malformed id raises `RegentsWeb.NotFoundError`. Signed out, the
  page reads nothing and offers the site's sign-in. Each connected read spends
  one of `:techtree_project_reads` (`Regents.Limits`) and wraps database access
  in `RegentsWeb.Techtree.Outage`.
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  alias Regent.Primitives
  alias Regents.Limits
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Order, PilotInvoice, Runbook, SkillPreflight}
  alias Regents.Techtree.Projects.Package
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.FormErrors
  alias RegentsWeb.Showcase.BreakUi
  alias RegentsWeb.Techtree.{BreakUiFixtures, CoreComponents, Format, Layouts, Outage, Services}
  alias RegentsWeb.Techtree.Components.{AdoptionGateEvidence, SkillInsights, UpliftProcess}

  @cancellable_states [:requested, :checking, :quoted, :accepted, :awaiting_payment]
  @orders_page_size 25

  # The adoption plan's fields: name, label, hint, longest answer, and required? per lane.
  defp plan_fields(:skills) do
    [
      {:adoption_workflow, "Workflow", "The recurring work this Skill does for your team.", 500,
       true},
      {:adoption_setup, "Setup", "Agent, model, and way the Skill loads.", 500, true},
      {:adoption_owner, "Owner", "The person who will install the result.", 200, true},
      {:adoption_target, "Target", "The result that would make you adopt it.", 500, true}
    ] ++ optional_plan_fields()
  end

  defp plan_fields(:evals) do
    [
      {:adoption_workflow, "Workflow", "The release check or gate this evaluation suite guards.",
       500, true},
      {:adoption_setup, "Setup", "CI runner, harness, and model under test.", 500, true},
      {:adoption_owner, "Owner", "The person or team running the suite.", 200, true},
      {:adoption_target, "Target", "The agreement or coverage bar needed before adopting it.",
       500, true}
    ] ++ optional_plan_fields()
  end

  defp plan_fields(:environments) do
    [
      {:adoption_workflow, "Workflow", "The training or evaluation loop using this environment.",
       500, true},
      {:adoption_setup, "Setup", "Container runtime, trainer, and agent harness.", 500, true},
      {:adoption_owner, "Owner", "The person or team operating the environment.", 200, true},
      {:adoption_target, "Target", "The verifier reliability bar needed before adopting it.", 500,
       true}
    ] ++ optional_plan_fields()
  end

  defp plan_fields(:models) do
    [
      {:adoption_workflow, "Workflow", "The production task or route this model serves.", 500,
       true},
      {:adoption_setup, "Setup", "Serving engine, hardware, and base checkpoint.", 500, true},
      {:adoption_owner, "Owner", "The person or team deploying the checkpoint.", 200, true},
      {:adoption_target, "Target",
       "The held-out score and latency bar needed before adopting it.", 500, true}
    ] ++ optional_plan_fields()
  end

  defp plan_fields(:forecasting) do
    [
      {:adoption_workflow, "Workflow",
       "The recurring decision or market this forecaster informs.", 500, true},
      {:adoption_setup, "Setup", "Data feed, cadence, and execution pipeline.", 500, true},
      {:adoption_owner, "Owner", "The person or team operating the forecaster.", 200, true},
      {:adoption_target, "Target", "The calibration or Brier bar needed before adopting it.", 500,
       true}
    ] ++ optional_plan_fields()
  end

  defp plan_fields(:model_climb) do
    [
      {:adoption_workflow, "Workflow",
       "The production route or benchmark this climbed model serves.", 500, true},
      {:adoption_setup, "Setup", "Serving engine, hardware, and pinned parent checkpoint.", 500,
       true},
      {:adoption_owner, "Owner", "The person or team promoting the climbed artifact.", 200, true},
      {:adoption_target, "Target", "The held-out release-gate lift needed before adopting it.",
       500, true}
    ] ++ optional_plan_fields()
  end

  defp plan_fields(_other) do
    [
      {:adoption_workflow, "Workflow", "The recurring work this deliverable supports.", 500,
       true},
      {:adoption_setup, "Setup", "Runtime, harness, and model setup.", 500, true},
      {:adoption_owner, "Owner", "The person or team installing the result.", 200, true},
      {:adoption_target, "Target", "The measured result needed before adopting it.", 500, true}
    ] ++ optional_plan_fields()
  end

  defp optional_plan_fields do
    [
      {:adoption_failure_cost, "Failure cost today (optional)",
       "What does failure cost today? (retries, review time, bad actions, latency, or spend)",
       500, false},
      {:adoption_blocker, "Deployment blocker (optional)",
       "If we meet the target bar, what could still prevent deployment? (approval, diff format, agent harness, security review)",
       500, false}
    ]
  end

  @impl true
  def mount(params, session, socket) do
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(params), else: :demo

    {:ok,
     socket
     |> assign(
       client_tag: Map.fetch!(session, "client_tag"),
       break_ui_mode: break_ui_mode,
       action_notice: nil,
       pilot_review: nil
     )
     |> allow_upload(:materials, accept: [".gz"], max_entries: 1, max_file_size: 5_242_880)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    mode = BreakUiFixtures.resolve_mode(params, socket)

    if BreakUi.enabled?() and mode != :demo do
      fixture_assigns =
        case socket.assigns.live_action do
          :index -> BreakUiFixtures.orders_index_assigns(mode, params)
          :show -> BreakUiFixtures.orders_show_assigns(mode, params["id"] || "")
        end

      {:noreply,
       socket
       |> assign(
         access_context: BreakUiFixtures.dev_access_context(socket),
         break_ui_mode: mode,
         orders_page: 1
       )
       |> assign(fixture_assigns)}
    else
      socket =
        assign(socket,
          page_title: "Orders",
          orders: nil,
          orders_scope: "all",
          orders_page: 1,
          agent_names: %{},
          order: nil,
          order_preflight: nil,
          action_notice: nil,
          plan_form: nil,
          report_form: nil
        )

      case Identity.human_actor(socket) do
        nil ->
          {:noreply, socket}

        actor ->
          socket = maybe_subscribe_account_orders(socket, actor)
          {:noreply, load(socket, socket.assigns.live_action, actor, params)}
      end
    end
  end

  defp maybe_subscribe_account_orders(socket, %{human_account_id: id}) when is_integer(id) do
    topic = Factory.account_orders_topic(id)

    if connected?(socket) and socket.assigns[:subscribed_orders_topic] != topic do
      Phoenix.PubSub.subscribe(Regents.PubSub, topic)
      assign(socket, subscribed_orders_topic: topic)
    else
      socket
    end
  end

  defp maybe_subscribe_account_orders(socket, _), do: socket

  @impl true
  def handle_info({:account_order_updated, updated_id}, socket) do
    case Identity.human_actor(socket) do
      nil ->
        {:noreply, socket}

      actor ->
        case socket.assigns.live_action do
          :index ->
            loaded = orders(socket, actor)

            {:noreply,
             socket
             |> assign(orders: loaded, agent_names: resolve_agent_names(loaded))
             |> RegentsWeb.TabBadge.notify(reason: "order_updated")}

          :show
          when is_struct(socket.assigns.order, Order) and socket.assigns.order.id == updated_id ->
            updated = refresh_order(socket.assigns.order, actor)

            {:noreply,
             socket
             |> assign(
               order: updated,
               order_preflight: build_order_preflight(updated),
               agent_names: resolve_agent_names([updated])
             )
             |> reconcile_adoption_forms(updated, actor)
             |> RegentsWeb.TabBadge.notify(reason: "order_updated")}

          _ ->
            {:noreply, RegentsWeb.TabBadge.notify(socket, reason: "order_updated")}
        end
    end
  end

  defp load(socket, :index, actor, params) do
    loaded = orders(socket, actor)
    scope = normalize_orders_scope(params["scope"] || params["status"])
    assign(socket, orders: loaded, orders_scope: scope, agent_names: resolve_agent_names(loaded))
  end

  defp load(socket, :show, actor, %{"id" => id}) do
    case order(socket, actor, id) do
      nil ->
        raise RegentsWeb.NotFoundError, "no order of yours has that id"

      :unreadable ->
        assign(socket, order: :unreadable)

      order ->
        socket
        |> assign(
          order: order,
          order_preflight: build_order_preflight(order),
          agent_names: resolve_agent_names([order]),
          page_title: order.title
        )
        |> assign(adoption_forms(order, actor))
    end
  end

  defp normalize_orders_scope(s) when s in ["active", "past", "all"], do: s
  defp normalize_orders_scope(_), do: "all"

  defp resolve_agent_names(orders) when is_list(orders) do
    orders
    |> Enum.map(& &1.agent_wallet)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Factory.paired_agent_names()
  end

  defp resolve_agent_names(_), do: %{}

  defp build_order_preflight(%Order{lane: :skills} = order) do
    intake =
      case Outage.read(fn -> Factory.get_order_artifacts_for_insight(order.id) end) do
        {:ok, {:ok, %{material_archive: bytes}}} when is_binary(bytes) ->
          case Package.inspect_skills_intake(bytes,
                 allow_synthesized_env: Order.synthesized_env?(order)
               ) do
            {:ok, info} -> info
            _ -> nil
          end

        _ ->
          nil
      end

    SkillPreflight.from_order(order, intake)
  end

  defp build_order_preflight(_), do: nil

  # A pilot order's plan stays open until the order closes, and its report opens
  # once it is delivered. Neither shows on the read-only site.
  defp adoption_forms(%Order{} = order, actor) do
    writable? = not Regents.read_only?()
    supported? = Order.adoption_supported?(order)

    [
      plan_form:
        if(writable? and supported? and not Order.closed?(order),
          do: order |> Factory.form_to_plan_adoption(actor: actor, as: "adoption") |> to_form()
        ),
      report_form:
        if(writable? and supported? and order.state == :delivered,
          do: order |> Factory.form_to_report_adoption(actor: actor, as: "report") |> to_form()
        )
    ]
  end

  defp adoption_forms(_order, _actor), do: [plan_form: nil, report_form: nil]

  # Keep in-progress user input intact across live progress updates while
  # immediately clearing plan_form once the order closes and opening
  # report_form as soon as a live delivery arrives.
  defp reconcile_adoption_forms(socket, %Order{} = order, actor) do
    writable? = not Regents.read_only?()
    supported? = Order.adoption_supported?(order)

    plan_form =
      reconcile_form(
        socket.assigns[:plan_form],
        writable? and supported? and not Order.closed?(order),
        fn ->
          order |> Factory.form_to_plan_adoption(actor: actor, as: "adoption") |> to_form()
        end
      )

    report_form =
      reconcile_form(
        socket.assigns[:report_form],
        writable? and supported? and order.state == :delivered,
        fn ->
          order |> Factory.form_to_report_adoption(actor: actor, as: "report") |> to_form()
        end
      )

    assign(socket, plan_form: plan_form, report_form: report_form)
  end

  defp reconcile_adoption_forms(socket, _order, _actor), do: socket

  defp reconcile_form(_existing, false, _builder), do: nil
  defp reconcile_form(%Phoenix.HTML.Form{} = existing, true, _builder), do: existing
  defp reconcile_form(_existing, true, builder), do: builder.()

  defp orders(socket, actor) do
    account = socket.assigns[:current_human_account]

    with :ok <- admit(socket),
         {:ok, orders} <- Outage.read(fn -> fetch_orders_for(account, actor) end) do
      orders
    else
      _limited_or_down -> :unreadable
    end
  end

  defp fetch_orders_for(nil, actor), do: Factory.list_my_orders!(actor: actor)

  defp fetch_orders_for(account, _actor) do
    {:ok, orders} = Factory.list_account_orders(account)
    orders
  end

  defp order(socket, actor, id) do
    account = socket.assigns[:current_human_account]

    with {:ok, uuid} <- Ecto.UUID.cast(id),
         :ok <- admit(socket),
         {:ok, %Order{} = order} <- Outage.read(fn -> fetch_order_for(account, actor, uuid) end) do
      order
    else
      :error -> nil
      {:ok, nil} -> nil
      _limited_or_down -> :unreadable
    end
  end

  defp fetch_order_for(nil, actor, uuid), do: Factory.get_my_order!(uuid, actor: actor)

  defp fetch_order_for(account, _actor, uuid) do
    case Factory.get_account_order(account, uuid) do
      {:ok, found} -> found
      _ -> nil
    end
  end

  defp admit(socket) do
    if connected?(socket),
      do: Limits.spend(:techtree_project_reads, socket.assigns.client_tag),
      else: :ok
  end

  @impl true
  def handle_event("materials_change", _params, socket), do: {:noreply, socket}

  def handle_event("submit_materials", _params, %{assigns: %{order: %Order{} = order}} = socket) do
    with false <- Regents.read_only?(),
         actor when not is_nil(actor) <- Identity.human_actor(socket),
         :ok <- admit(socket),
         {[entry], []} <- uploaded_entries(socket, :materials),
         {:ok, {:ok, updated}} <-
           Outage.read(fn ->
             consume_uploaded_entry(socket, entry, &submit_archive(&1.path, order.id, actor))
           end) do
      {:noreply,
       assign(socket, order: updated, action_notice: {"info", "Materials received for review."})}
    else
      {:ok, {:error, reason}} ->
        {:noreply,
         assign(socket,
           action_notice:
             {"warning", Factory.format_error(reason, "Check the archive and try again.")}
         )}

      _ ->
        {:noreply,
         assign(socket,
           action_notice:
             {"warning", "Upload one .tar.gz file of up to 5 MiB to this open order."}
         )}
    end
  end

  def handle_event(
        "confirm_pilot_payment",
        %{"transaction_hash" => hash},
        %{assigns: %{order: %Order{} = order}} = socket
      ) do
    with false <- Regents.read_only?(),
         actor when not is_nil(actor) <- Identity.human_actor(socket),
         :ok <- admit(socket),
         {:ok, result} <-
           Outage.read(fn -> Factory.confirm_pilot_payment(order.id, hash, actor: actor) end) do
      case result do
        {:ok, settled} ->
          {:noreply,
           assign(socket,
             order: settled,
             action_notice:
               {"info", "Payment received. Sean will confirm it before starting work."}
           )}

        {:error, message} ->
          {:noreply,
           assign(socket,
             action_notice:
               {"warning", Factory.format_error(message, "Check this order and try again.")}
           )}
      end
    else
      _ ->
        {:noreply,
         assign(socket, action_notice: {"warning", "Payment verification is unavailable."})}
    end
  end

  def handle_event("filter_orders", %{"scope" => scope}, socket) do
    {:noreply, assign(socket, orders_scope: normalize_orders_scope(scope), orders_page: 1)}
  end

  def handle_event("orders_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :orders_page, Format.parse_page(page))}
  end

  def handle_event("cancel_order", _params, %{assigns: %{order: %Order{} = order}} = socket) do
    with false <- Regents.read_only?(),
         actor when not is_nil(actor) <- Identity.human_actor(socket),
         :ok <- admit(socket),
         {:ok, result} <- Outage.read(fn -> Factory.cancel_order(order, actor: actor) end) do
      {:noreply, apply_cancel_result(socket, result, order, actor)}
    else
      true ->
        {:noreply,
         assign(socket,
           action_notice: {"warning", "Orders cannot be modified on the read-only site."}
         )}

      nil ->
        {:noreply, socket}

      _limited_or_down ->
        {:noreply,
         assign(socket,
           action_notice:
             {"error", "The order could not be cancelled right now. Try again in a moment."}
         )}
    end
  end

  def handle_event(
        "onchain_active_wallet",
        _params,
        %{assigns: %{order: %Order{state: :awaiting_payment} = order}} = socket
      ) do
    case Identity.human_actor(socket) do
      %{wallet_addresses: wallets} ->
        if is_nil(order.paid_at) and order.payer_wallet in wallets and not Regents.read_only?() do
          invoice = PilotInvoice.details(order)

          review =
            RegentChain.Review.new(
              "pilot-charge-wallet",
              order.payer_wallet,
              %{chain_id: 8453, name: "Base", rpc_url: "https://mainnet.base.org"},
              [RegentChain.Review.signature("pay", invoice.typed_data)]
            )

          {:noreply,
           socket
           |> assign(pilot_review: review)
           |> push_event("onchain-steps:review", %{
             component_id: "pilot-charge-wallet",
             review: review
           })}
        else
          {:noreply, socket}
        end

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event(
        "step_signed",
        %{"review_id" => id, "step" => "pay", "signature" => signature},
        %{assigns: %{pilot_review: %{id: id, steps: [step]}, order: order}} = socket
      ) do
    with false <- Regents.read_only?(),
         actor when not is_nil(actor) <- Identity.human_actor(socket),
         {:ok, result} <-
           Outage.read(fn ->
             Factory.authorize_pilot_payment(
               order.id,
               signature,
               step.typed_data["message"]["validBefore"],
               actor: actor
             )
           end) do
      case result do
        {:ok, charge} ->
          {:noreply,
           assign(socket,
             order: charge,
             action_notice:
               {"info",
                "Authorization received. Sean will review the payment before starting work."}
           )}

        {:error, message} ->
          {:noreply,
           assign(socket,
             action_notice:
               {"warning", Factory.format_error(message, "Check this order and try again.")}
           )}
      end
    else
      _ ->
        {:noreply,
         assign(socket,
           action_notice: {"warning", "The payment authorization could not be saved."}
         )}
    end
  end

  def handle_event("step_failed", _params, socket),
    do:
      {:noreply,
       assign(socket,
         action_notice:
           {"warning", "The wallet did not sign. Open the paying wallet and try again."}
       )}

  def handle_event("remove_material", %{"ref" => ref}, socket),
    do: {:noreply, cancel_upload(socket, :materials, ref)}

  def handle_event(
        "validate_adoption",
        %{"adoption" => params},
        %{assigns: %{plan_form: %Phoenix.HTML.Form{} = form}} = socket
      ),
      do: {:noreply, assign(socket, plan_form: AshPhoenix.Form.validate(form, params))}

  def handle_event(
        "validate_report",
        %{"report" => params},
        %{assigns: %{report_form: %Phoenix.HTML.Form{} = form}} = socket
      ),
      do: {:noreply, assign(socket, report_form: AshPhoenix.Form.validate(form, params))}

  def handle_event(
        "plan_adoption",
        %{"adoption" => params},
        %{assigns: %{plan_form: %Phoenix.HTML.Form{} = form}} = socket
      ),
      do: {:noreply, save_adoption(socket, :plan_form, form, params)}

  def handle_event(
        "report_adoption",
        %{"report" => params},
        %{assigns: %{report_form: %Phoenix.HTML.Form{} = form}} = socket
      ),
      do: {:noreply, save_adoption(socket, :report_form, form, params)}

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp save_adoption(socket, key, form, params) do
    with actor when not is_nil(actor) <- Identity.human_actor(socket),
         :ok <- admit(socket),
         {:ok, result} <- Outage.read(fn -> AshPhoenix.Form.submit(form, params: params) end) do
      case result do
        {:ok, order} ->
          socket
          |> assign(order: order, action_notice: {"info", "Saved."})
          |> assign(adoption_forms(order, actor))

        {:error, form} ->
          assign(socket, [{key, form}, action_notice: refusal(form, form_fields(key))])
      end
    else
      nil ->
        socket

      _limited_or_down ->
        assign(socket,
          action_notice:
            {"warning", "Your answer could not be saved right now. Try again in a moment."}
        )
    end
  end

  defp form_fields(:plan_form),
    do: [
      :adoption_workflow,
      :adoption_setup,
      :adoption_owner,
      :adoption_target,
      :adoption_failure_cost,
      :adoption_blocker
    ]

  defp form_fields(:report_form), do: [:adoption_status, :return_trigger]

  # A refusal no field on the form shows, such as an order that closed meanwhile.
  defp refusal(form, fields) do
    if Enum.any?(fields, &(FormErrors.messages(form[&1]) != [])),
      do: nil,
      else: {"warning", "This answer could not be saved. Refresh the page and try again."}
  end

  # consume_uploaded_entry supplies the server-created temporary path for this upload.
  # sobelow_skip ["Traversal.FileModule"]
  defp submit_archive(path, id, actor) do
    with {:ok, bytes} <- File.read(path),
         {:ok, order} <- Factory.submit_pilot_materials(id, Base.encode64(bytes), actor: actor) do
      {:ok, {:ok, order}}
    else
      {:error, _} = failure -> {:postpone, failure}
    end
  end

  defp apply_cancel_result(socket, {:ok, cancelled}, _order, actor) do
    socket
    |> assign(order: cancelled, action_notice: {"info", "Order cancelled."})
    |> reconcile_adoption_forms(cancelled, actor)
  end

  defp apply_cancel_result(socket, {:error, _error}, order, actor) do
    refreshed = refresh_order(order, actor)

    assign(socket,
      order: refreshed,
      action_notice:
        {"warning",
         "This order is now #{state_name(refreshed.state)} and can no longer be cancelled."}
    )
  end

  defp refresh_order(order, actor) do
    case Outage.read(fn -> Factory.get_my_order!(order.id, actor: actor) end) do
      {:ok, %Order{} = current} -> current
      _other -> order
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <div id="account-shell" class="account-shell">
        <.opening
          eyebrow="Account"
          title="Orders"
          line="Uplift Factory requests, quotes, runs, and delivered packages."
          rise={false}
          book_call={false}
        />
        <div id="route-content" class="account-shell__body">
          <article
            id={if @live_action == :index, do: "orders-page", else: "order-page"}
            class="account-page rg-utility project-page"
          >
            <Regent.Account.signed_out
              :if={not Identity.authenticated?(@access_context)}
              id={
                if @live_action == :index,
                  do: "orders-page-signed-out",
                  else: "order-page-signed-out"
              }
              reason={@signed_out_reason}
            >
              <:sign_in>
                <Primitives.button type="button" data-account-target="sign-in">
                  Sign in
                </Primitives.button>
              </:sign_in>
            </Regent.Account.signed_out>
            <.list
              :if={Identity.authenticated?(@access_context) and @live_action == :index}
              orders={@orders}
              orders_scope={@orders_scope}
              orders_page={Map.get(assigns, :orders_page, 1)}
              agent_names={@agent_names}
            />
            <.show
              :if={Identity.authenticated?(@access_context) and @live_action == :show}
              order={@order}
              order_preflight={@order_preflight}
              agent_names={@agent_names}
              uploads={@uploads}
              action_notice={@action_notice}
              plan_form={@plan_form}
              report_form={@report_form}
            />
          </article>
        </div>
      </div>
    </Layouts.page>
    """
  end

  attr :orders, :any, required: true
  attr :orders_scope, :string, default: "all"
  attr :orders_page, :integer, default: 1
  attr :agent_names, :map, default: %{}

  defp list(assigns) do
    {counts, visible_orders} =
      if is_list(assigns.orders) do
        active = Enum.filter(assigns.orders, &Order.active?/1)
        past = Enum.filter(assigns.orders, &Order.closed?/1)

        filtered =
          case assigns.orders_scope do
            "active" -> active
            "past" -> past
            _ -> assigns.orders
          end

        {%{all: length(assigns.orders), active: length(active), past: length(past)}, filtered}
      else
        {%{all: 0, active: 0, past: 0}, assigns.orders}
      end

    pagination =
      if is_list(visible_orders),
        do: Format.paginate(visible_orders, assigns.orders_page, @orders_page_size),
        else: nil

    assigns =
      assign(assigns,
        counts: counts,
        visible_orders: visible_orders,
        orders_pagination: pagination
      )

    ~H"""
    <Primitives.notice :if={@orders == :unreadable} tone="error">
      Your orders couldn’t be read. Refresh the page to try again.
    </Primitives.notice>
    <Primitives.empty_state
      :if={@orders == []}
      id="orders-empty"
      title="No orders yet"
      class="account-panel"
    >
      When you or your paired agent submit a Techtree Uplift order, it appears here live in real time. Choose a service to request an invoice.
      <:action>
        <ul class="project-services" aria-label="Next steps">
          <li :for={service <- Services.all() ++ [Services.forecasting()]}>
            <.link navigate={Services.path(service.id)}>{service.name}</.link>
          </li>
          <li>
            <.link navigate={~p"/techtree/account/projects"}>Delivered projects</.link>
          </li>
          <li>
            <a href={~p"/account"}>Account overview</a>
          </li>
        </ul>
      </:action>
    </Primitives.empty_state>
    <div :if={is_list(@orders) and @orders != []} class="skill-orders-bar">
      <div class="skill-filters" role="group" aria-label="Filter orders by status">
        <button
          :for={
            {key, label, count} <- [
              {"all", "All", @counts.all},
              {"active", "Active", @counts.active},
              {"past", "Completed", @counts.past}
            ]
          }
          id={"orders-filter-#{key}"}
          type="button"
          class={["skill-filter-btn", @orders_scope == key && "is-active"]}
          phx-click="filter_orders"
          phx-value-scope={key}
          aria-pressed={to_string(@orders_scope == key)}
        >
          {label} <span class="skill-filter-btn__count">{Format.int(count)}</span>
        </button>
      </div>
      <p class="project-note">
        Looking for completed deliverables? <.link navigate={~p"/techtree/account/projects"}>Open delivered projects</.link>.
      </p>
    </div>
    <p
      :if={is_list(@visible_orders) and @visible_orders == [] and is_list(@orders) and @orders != []}
      class="project-note"
    >
      No orders in this filter.
    </p>
    <ol
      :if={@orders_pagination && @orders_pagination.items != []}
      id="orders-list"
      class="project-list"
    >
      <li :for={order <- @orders_pagination.items} id={"order-#{order.id}"}>
        <.link patch={~p"/techtree/account/orders/#{order.id}"} class="project-list__link">
          <span class="project-list__title" title={order.title} dir="auto">{order.title}</span>
          <span class="project-list__meta">
            {Services.fetch!(order.lane).name} · Requested
            <.day at={order.requested_at} /><span
              :if={present?(order.agent_wallet)}
              title={order.agent_wallet}
            > · via {agent_label(order.agent_wallet, @agent_names)}</span><span :if={
              present?(order.preferred_model)
            }> · {order.preferred_model}</span><span :if={
              order.quote_amount && !Order.skills_promo?(order)
            }> · {format_quote(order.quote_amount)}</span><span :if={order.refunded_at}> · Refunded {format_cents(
              order.refund_cents
            )}</span><span :if={live_stage_text(order)}> · {live_stage_text(order)}</span>
          </span>
        </.link>
        <a
          :if={order.state == :delivered}
          id={"order-download-#{order.id}"}
          href={~p"/techtree/account/orders/#{order.id}/package"}
          class="rg-button rg-button--quiet"
          download
        >
          Download .tar.gz
        </a>
        <.order_state state={customer_state(order)} />
      </li>
    </ol>
    <CoreComponents.pager
      :if={@orders_pagination}
      id="orders-pager"
      pagination={@orders_pagination}
      event="orders_page"
      noun="orders"
    />
    """
  end

  attr :order, :any, required: true
  attr :order_preflight, :any, default: nil
  attr :agent_names, :map, default: %{}
  attr :action_notice, :any, default: nil

  attr :uploads, :map, required: true
  attr :plan_form, Phoenix.HTML.Form, default: nil
  attr :report_form, Phoenix.HTML.Form, default: nil

  defp show(assigns) do
    ~H"""
    <Primitives.notice :if={@order == :unreadable} tone="error">
      This order couldn’t be read. Refresh the page to try again.
    </Primitives.notice>
    <.order_detail
      :if={match?(%Order{}, @order)}
      order={@order}
      order_preflight={@order_preflight}
      agent_names={@agent_names}
      uploads={@uploads}
      action_notice={@action_notice}
      plan_form={@plan_form}
      report_form={@report_form}
    />
    """
  end

  attr :order, Order, required: true
  attr :order_preflight, :any, default: nil
  attr :agent_names, :map, default: %{}
  attr :action_notice, :any, default: nil

  attr :uploads, :map, required: true
  attr :plan_form, Phoenix.HTML.Form, default: nil
  attr :report_form, Phoenix.HTML.Form, default: nil

  defp order_detail(assigns) do
    order = assigns.order
    card_promo? = Order.skills_promo?(order)
    runbook = Runbook.to_bridge_map(order.runbook)

    cancellable? =
      is_nil(order.paid_at) and order.state in @cancellable_states and not Regents.read_only?()

    {show_cli, package_cli, trace_cli} = cli_commands(order)

    assigns =
      assign(assigns,
        pilot?: Order.pilot?(order),
        card_promo?: card_promo?,
        stripe_rail?: Order.stripe_rail?(order),
        card_checkout: Order.stripe_checkout_url(order),
        invoice:
          if(card_promo? or Order.stripe_rail?(order), do: nil, else: PilotInvoice.details(order)),
        refund: PilotInvoice.refund(order),
        runbook: runbook,
        cancellable?: cancellable?,
        show_cli: show_cli,
        package_cli: package_cli,
        trace_cli: trace_cli,
        milestones: milestones(order),
        plan_fields: plan_fields(order.lane),
        plan_saved?: plan_saved?(order),
        status_errors: report_status_errors(assigns.report_form)
      )

    ~H"""
    <header class="project-head">
      <.link patch={~p"/techtree/account/orders"} class="project-head__back">Orders</.link>
      <h2 id="order-title" dir="auto">{@order.title}</h2>
      <p class="project-head__meta">
        {Services.fetch!(@order.lane).name} · Requested
        <.day at={@order.requested_at} /><span :if={present?(@order.project_name)}> · <code>{@order.project_name}</code></span><span
          :if={present?(@order.agent_wallet)}
          id="order-paired-agent-attribution"
        > · Submitted by paired agent <strong title={@order.agent_wallet}>{agent_label(
          @order.agent_wallet,
          @agent_names
        )}</strong></span>
      </p>
    </header>

    <Primitives.notice :if={@action_notice} id="order-action-notice" tone={elem(@action_notice, 0)}>
      {elem(@action_notice, 1)}
    </Primitives.notice>

    <section class="account-panel project-verdict" aria-labelledby="order-status-title">
      <div class="project-verdict__head">
        <h2 id="order-status-title">Status</h2>
        <.order_state state={customer_state(@order)} />
      </div>
      <p>{order_state_line(@order, @card_promo?)}</p>
      <Primitives.notice :if={@order.disputed_at} id="order-dispute-notice" tone="warning">
        A Stripe payment dispute is recorded on this order. Automated release is paused until the dispute is resolved.
      </Primitives.notice>
      <p :if={@pilot? and !@card_promo?}>{Order.pilot_terms(@order)}</p>
      <% refund_notice = if !@card_promo?, do: pilot_refund_notice(@order, @refund, @stripe_rail?) %>
      <p :if={@pilot? and !@card_promo? and is_integer(@order.amount_due_cents)}>
        Final pilot cost: <span dir="ltr">{format_cents(@order.amount_due_cents)}</span>.
        <span :if={refund_notice}>{refund_notice}</span>
      </p>
      <p :if={refund_notice && !(@pilot? and is_integer(@order.amount_due_cents))}>
        {refund_notice}
      </p>
      <p :if={@card_promo? and @order.state == :delivered and is_integer(@order.amount_due_cents)}>
        Final price <span dir="ltr">{format_cents(@order.amount_due_cents)}</span>.
      </p>
      <p :if={@card_promo? and is_integer(@order.refund_cents) and @order.refund_cents > 0}>
        Refund {if @order.refunded_at, do: "confirmed", else: "due"}
        <span dir="ltr">{format_cents(@order.refund_cents)}</span> to your card.
      </p>
      <div
        :if={@order.state == :delivered || @order.delivered_project_id || @cancellable?}
        class="project-download__action"
      >
        <a
          :if={@order.state == :delivered}
          id="order-download-package-link"
          href={~p"/techtree/account/orders/#{@order.id}/package"}
          class="rg-button rg-button--primary"
          download
        >
          <span class="rg-button__label">Download package (.tar.gz)</span>
        </a>
        <.link
          :if={@order.delivered_project_id}
          id="order-delivered-project-link"
          navigate={~p"/techtree/account/projects/#{@order.delivered_project_id}"}
          class="rg-button rg-button--secondary"
        >
          <span class="rg-button__label">Open delivered project</span>
        </.link>
        <Primitives.button
          :if={@cancellable?}
          id="order-cancel-button"
          type="button"
          variant="secondary"
          phx-click="cancel_order"
          data-confirm="Cancel this unpaid Uplift Factory order?"
        >
          Cancel order
        </Primitives.button>
      </div>
      <dl :if={@milestones != []} class="project-facts project-facts--row">
        <div :for={{label, timestamp} <- @milestones}>
          <dt>{label}</dt>
          <dd><.day at={timestamp} /></dd>
        </div>
      </dl>
    </section>

    <section class="account-panel" aria-labelledby="order-uplift-process-title">
      <h2 id="order-uplift-process-title">Uplift process</h2>
      <SkillInsights.live_telemetry_panel order={@order} id_prefix="order" />
      <UpliftProcess.workbench
        id={"order-uplift-#{@order.id}"}
        model={UpliftProcess.from_order(@order)}
        compact
      />
      <div :if={live_events(@order) != []} id="order-live-timeline">
        <h3>Live job activity</h3>
        <ul class="project-plain-list">
          <li :for={ev <- live_events(@order)}>
            <strong>{SkillInsights.human_stage(ev["stage"])}</strong><span :if={
              present?(ev["message"])
            }> · {ev["message"]}</span>
            <% formatted_at = Format.format_iso_at(ev["at"]) %>
            <span :if={formatted_at} class="project-note"> ({formatted_at})</span>
          </li>
        </ul>
      </div>
    </section>

    <SkillInsights.preflight_contract_card
      :if={@order_preflight}
      id="order-preflight-card"
      preflight={@order_preflight}
      lane={@order.lane}
    />

    <SkillInsights.env_evolution_card
      :if={@order.lane == :skills and is_map((@order.live_progress || %{})["env_evolution"])}
      id="order-env-evolution"
      env_evolution={(@order.live_progress || %{})["env_evolution"]}
    />

    <SkillInsights.specialization_verification_card
      :if={is_map((@order.live_progress || %{})["specialization_verification"])}
      id="order-specialization-verification"
      verification={(@order.live_progress || %{})["specialization_verification"]}
    />

    <section
      :if={
        @order.input_fileverse_url || @order.input_fileverse_ddoc_id ||
          @order.output_fileverse_url || @order.output_fileverse_ddoc_id ||
          @order.delivered_project_id
      }
      id="order-outputs-card"
      class="account-panel account-details"
      aria-labelledby="order-outputs-title"
    >
      <h2 id="order-outputs-title">Initial &amp; final outputs (Fileverse.io)</h2>
      <dl>
        <div>
          <dt>Initial submitted Skill &amp; collateral</dt>
          <dd>
            <a
              :if={@order.input_fileverse_url}
              id="order-initial-fileverse-link"
              href={@order.input_fileverse_url}
              target="_blank"
              rel="noopener noreferrer"
            >
              Open initial input on Fileverse.io ↗
            </a>
            <span :if={!@order.input_fileverse_url && @order.input_fileverse_ddoc_id}>
              Syncing to Fileverse.io (<code>{@order.input_fileverse_ddoc_id}</code>)
            </span>
            <span :if={!@order.input_fileverse_url && !@order.input_fileverse_ddoc_id}>
              Stored on Techtree (SHA-256 <code>{@order.material_sha256}</code>)
            </span>
          </dd>
        </div>
        <div>
          <dt>Final uplift output</dt>
          <dd>
            <a
              :if={@order.output_fileverse_url}
              id="order-final-fileverse-link"
              href={@order.output_fileverse_url}
              target="_blank"
              rel="noopener noreferrer"
            >
              Open final output on Fileverse.io ↗
            </a>
            <span :if={!@order.output_fileverse_url && @order.output_fileverse_ddoc_id}>
              Syncing final output to Fileverse.io (<code>{@order.output_fileverse_ddoc_id}</code>)
            </span>
            <span :if={!@order.output_fileverse_url && !@order.output_fileverse_ddoc_id}>
              {if @order.delivered_project_id,
                do: "Delivered in your account project below.",
                else: "Available once the uplift run completes."}
            </span>
          </dd>
        </div>
      </dl>
    </section>

    <section
      :if={(@card_promo? and @order.invoice_sent_at) or (@stripe_rail? and @card_checkout)}
      id="skills-card-invoice"
      class="account-panel"
      aria-labelledby="skills-card-invoice-title"
    >
      <h2 id="skills-card-invoice-title">Card payment</h2>
      <p>Maximum charge <strong>{format_cents(@order.accepted_max_cents)} USD</strong></p>
      <details>
        <summary>Payment terms</summary>
        <p>{Order.pilot_terms(@order)}</p>
      </details>
      <a
        :if={
          @card_checkout && @order.state == :awaiting_payment && !@order.paid_at &&
            !Regents.read_only?()
        }
        id="skills-promo-stripe-checkout"
        class="rg-button rg-button--primary"
        href={@card_checkout}
        rel="noopener noreferrer"
      >
        Pay by card <Regent.Icons.icon name="arrow-up-right" />
      </a>
    </section>

    <section :if={@invoice} id="pilot-invoice" class="account-panel" aria-labelledby="invoice-heading">
      <h2 id="invoice-heading">{Services.fetch!(@order.lane).name} invoice</h2>
      <p>
        Maximum charge {format_quote(@invoice.amount_usdc_micro)} · {invoice_status(@invoice.status)} · {invoice_rail_label(
          @invoice
        )}
      </p>
      <p>Paying wallet <code>{@invoice.from}</code>. Treasury <code>{@invoice.to}</code>.</p>
      <div
        :if={
          @order.state == :awaiting_payment and is_nil(@order.paid_at) and not Regents.read_only?()
        }
        id="pilot-charge-wallet"
        phx-hook="OnchainSteps"
      >
        <p>
          Your wallet signs one authorization for the invoice amount. Techtree submits it and pays the network fee.
        </p>
        <Primitives.button type="button" data-onchain-step="pay">Authorize {format_quote(
          @invoice.amount_usdc_micro
        )}</Primitives.button>
        <p :if={@order.payment_authorized_at}>Authorization received. Awaiting verified payment.</p>
      </div>
      <form
        :if={
          @order.state in [:awaiting_payment, :cancelled] and is_nil(@order.paid_at) and
            not @stripe_rail? and not Regents.read_only?()
        }
        phx-submit="confirm_pilot_payment"
        id="pilot-invoice-confirm"
      >
        <label>Sponsored payment transaction hash<input
          name="transaction_hash"
          maxlength="66"
          required
          pattern="0x[0-9a-fA-F]{64}"
          autocapitalize="none"
          autocorrect="off"
          spellcheck="false"
        /></label>
        <Primitives.button type="submit" variant="secondary">Verify payment</Primitives.button>
      </form>
      <p :if={@order.payment_transaction_hash}>
        Received payment <code>{@order.payment_transaction_hash}</code>
      </p>
    </section>

    <section class="account-panel account-details" aria-labelledby="order-scope-title">
      <h2 id="order-scope-title">Goal &amp; quote</h2>
      <dl>
        <div>
          <dt>Goal</dt>
          <dd class="project-goal">{@order.success}</dd>
        </div>
        <div :if={@order.quote_amount && !@card_promo?}>
          <dt>Quoted amount</dt>
          <dd>{format_quote(@order.quote_amount)}</dd>
        </div>
        <div :if={@order.quote_scope}>
          <dt>Quoted scope</dt>
          <dd class="project-goal">{@order.quote_scope}</dd>
        </div>
        <div :if={@order.quote_expires_at}>
          <dt>Quote expires</dt>
          <dd><.day at={@order.quote_expires_at} allow_future /></dd>
        </div>
        <div :if={@order.payment_reference}>
          <dt>Payment reference</dt>
          <dd><code>{@order.payment_reference}</code></dd>
        </div>
        <div :if={@order.external_job_id}>
          <dt>Factory job</dt>
          <dd><code>{@order.external_job_id}</code></dd>
        </div>
        <div :if={present?(@order.preferred_model)}>
          <dt>Preferred production model</dt>
          <dd>
            <code>{@order.preferred_model}</code><span
              :if={present?((@order.live_progress || %{})["target_harness"])}
              class="project-note"
            > · harness <code>{(@order.live_progress || %{})["target_harness"]}</code></span><span
              :if={@order.runbook && present?(@order.runbook.target_effort)}
              class="project-note"
            > · {@order.runbook.target_effort} effort</span>
          </dd>
        </div>
        <div :if={@order.runbook && present?(@order.runbook.env_mode)}>
          <dt>Environment mode</dt>
          <dd>{SkillInsights.human_env_mode(@order.runbook.env_mode)}</dd>
        </div>
        <div :if={@order.runbook && is_binary(@order.runbook.repo_url)}>
          <dt>Repository URL (Repo2RLEnv)</dt>
          <dd>
            <a href={@order.runbook.repo_url} target="_blank" rel="noopener noreferrer">
              {@order.runbook.repo_url}
            </a>
          </dd>
        </div>
        <div :if={@order.collateral_urls != []}>
          <dt>Collateral URLs</dt>
          <dd>
            <ul class="project-plain-list">
              <li :for={c_url <- @order.collateral_urls}>
                <a href={c_url} target="_blank" rel="noopener noreferrer">{c_url}</a>
              </li>
            </ul>
          </dd>
        </div>
      </dl>
    </section>

    <AdoptionGateEvidence.result_card
      :if={is_map((@order.live_progress || %{})["adoption_gate_v1"])}
      id="order-adoption-gate-result"
      gate={(@order.live_progress || %{})["adoption_gate_v1"]}
    />

    <section
      :if={@plan_form || @report_form || @plan_saved?}
      id="order-adoption"
      class="account-panel account-details"
      aria-labelledby="order-adoption-title"
    >
      <h2 id="order-adoption-title">Adoption</h2>
      <p :if={@plan_form}>Tell us how you will use the result, so the test matches your setup.</p>
      <.form
        :if={@plan_form}
        for={@plan_form}
        id="order-adoption-plan"
        class="project-form"
        novalidate
        phx-change="validate_adoption"
        phx-submit="plan_adoption"
      >
        <Primitives.field
          :let={field}
          :for={{name, label, hint, max, required?} <- @plan_fields}
          id={@plan_form[name].id}
          label={label}
          errors={FormErrors.messages(@plan_form[name])}
        >
          <input
            id={field.id}
            name={@plan_form[name].name}
            value={@plan_form[name].value}
            maxlength={max}
            aria-required={if required?, do: "true"}
            phx-debounce="blur"
            aria-invalid={field.aria_invalid}
            aria-describedby={field.described_by}
          />
          <:hint>{hint}</:hint>
        </Primitives.field>
        <Primitives.button type="submit" variant="secondary">Save</Primitives.button>
      </.form>
      <dl :if={@plan_saved?}>
        <div
          :for={{name, label, _hint, _max, required?} <- @plan_fields}
          :if={required? or (is_binary(Map.get(@order, name)) and Map.get(@order, name) != "")}
        >
          <dt>{String.replace_suffix(label, " (optional)", "")}</dt>
          <dd class="project-goal">{Map.get(@order, name)}</dd>
        </div>
      </dl>
      <.form
        :if={@report_form}
        for={@report_form}
        id="order-adoption-report"
        class="project-form"
        novalidate
        phx-change="validate_report"
        phx-submit="report_adoption"
      >
        <fieldset
          class="project-choices"
          aria-describedby={if @status_errors != [], do: "order-adoption-status-errors"}
        >
          <legend>Status</legend>
          <%!-- Sends the group even with nothing chosen, so its "required" line can show. --%>
          <input type="hidden" name={@report_form[:adoption_status].name} value="" />
          <label :for={{value, label} <- Order.adoption_statuses(@order)}>
            <input
              type="radio"
              name={@report_form[:adoption_status].name}
              value={value}
              checked={to_string(@report_form[:adoption_status].value) == Atom.to_string(value)}
            />
            {label}
          </label>
          <div id="order-adoption-status-errors" class="rg-field-errors" aria-live="polite">
            <p :for={error <- @status_errors}>{error}</p>
          </div>
        </fieldset>
        <Primitives.field
          :let={field}
          id={@report_form[:return_trigger].id}
          label="Next job"
          errors={FormErrors.messages(@report_form[:return_trigger])}
        >
          <input
            id={field.id}
            name={@report_form[:return_trigger].name}
            value={@report_form[:return_trigger].value}
            maxlength="500"
            phx-debounce="blur"
            aria-invalid={field.aria_invalid}
            aria-describedby={field.described_by}
          />
          <:hint>An event that would bring you back, such as a model change or a new failure.</:hint>
        </Primitives.field>
        <Primitives.button type="submit" variant="secondary">Save</Primitives.button>
      </.form>
    </section>

    <section
      :if={
        @pilot? and !@card_promo? and @order.state in [:awaiting_payment, :paid] and
          is_nil(@order.started_at) and
          not Regents.read_only?()
      }
      id="pilot-materials"
      class="account-panel"
      aria-labelledby="pilot-materials-title"
    >
      <h2 id="pilot-materials-title">Benchmark materials</h2>
      <p>{Order.pilot_intake(@order)}</p>
      <p :if={Order.managed_pilot?(@order)}>
        Your submitted materials may be processed on Google Colab. Upload only material you can share for this run.
      </p>
      <p :if={@order.materials_approved_at}>
        Sean approved this archive. A replacement will need a new review.
      </p>
      <form id="pilot-materials-form" phx-change="materials_change" phx-submit="submit_materials">
        <label>Materials archive (.tar.gz, up to 5 MiB)<.live_file_input upload={@uploads.materials} /></label>
        <p :for={error <- upload_errors(@uploads.materials)} role="alert">{upload_message(error)}</p>
        <div :for={entry <- @uploads.materials.entries}>
          {entry.client_name}
          <button type="button" phx-click="remove_material" phx-value-ref={entry.ref}>Remove</button>
          <p :for={error <- upload_errors(@uploads.materials, entry)} role="alert">
            {upload_message(error)}
          </p>
        </div>
        <Primitives.button type="submit">{if @order.material_sha256,
          do: "Replace materials for review",
          else: "Submit materials"}</Primitives.button>
      </form>
    </section>

    <section
      :if={@pilot? and @order.state == :delivered and @order.handoff_explanation}
      class="account-panel"
      aria-labelledby="order-handoff"
    >
      <h2 id="order-handoff">Sean’s delivery notes</h2>
      <p class="project-goal">{@order.handoff_explanation}</p>
      <a
        :if={@order.include_trace}
        id="order-trace-download"
        download
        href={~p"/techtree/account/orders/#{@order.id}/trace"}
      >Download run trace (JSON)</a>
    </section>

    <section class="account-panel account-details" aria-labelledby="order-materials-title">
      <h2 id="order-materials-title">
        {if @pilot?, do: "Materials on file", else: "Materials & runbook"}
      </h2>
      <dl>
        <div :if={@order.material_sha256}>
          <dt>Materials SHA-256</dt>
          <dd class="project-checksum">
            <code id="order-material-sha256">{@order.material_sha256}</code>
            <Primitives.copy_icon
              id="order-material-sha256-copy"
              text={@order.material_sha256}
              label="Copy the materials checksum"
            />
          </dd>
        </div>
        <div :if={is_integer(@order.material_size)}>
          <dt>Archive size</dt>
          <dd>{size(@order.material_size)}</dd>
        </div>
        <div :if={is_nil(@order.material_sha256)}>
          <dt>Materials</dt>
          <dd><span class="project-note">No materials archive attached.</span></dd>
        </div>
        <div :if={!@pilot?}>
          <dt>Runbook policy</dt>
          <dd>
            <ul class="project-plain-list">
              <li>Mode: <code>{@runbook["mode"]}</code></li>
              <li>Auto-deliver: {if @runbook["auto_deliver"], do: "on", else: "off"}</li>
              <li>Max GPU budget: {format_cents(@runbook["max_gpu_cents"])}</li>
              <li>Default GPU: <code>{@runbook["default_gpu"]}</code></li>
              <li>Training mode: <code>{@runbook["default_training_mode"]}</code></li>
              <li>Learning rate: <code>{@runbook["default_learning_rate"]}</code></li>
            </ul>
          </dd>
        </div>
      </dl>
    </section>

    <section class="account-panel account-details" aria-labelledby="order-cli-title">
      <h2 id="order-cli-title">CLI commands</h2>
      <dl>
        <div>
          <dt>Inspect order</dt>
          <dd class="project-checksum">
            <code id="order-cli-show">{@show_cli}</code>
            <Primitives.copy_icon
              id="order-cli-show-copy"
              text={@show_cli}
              label="Copy the CLI inspect command"
            />
          </dd>
        </div>
        <div :if={@package_cli}>
          <dt>Download verified package</dt>
          <dd class="project-checksum">
            <code id="order-cli-package">{@package_cli}</code>
            <Primitives.copy_icon
              id="order-cli-package-copy"
              text={@package_cli}
              label="Copy the CLI package download command"
            />
          </dd>
        </div>
        <div :if={@trace_cli}>
          <dt>Read released run trace</dt>
          <dd class="project-checksum">
            <code id="order-cli-trace">{@trace_cli}</code>
            <Primitives.copy_icon
              id="order-cli-trace-copy"
              text={@trace_cli}
              label="Copy the CLI run trace command"
            />
          </dd>
        </div>
      </dl>
    </section>
    """
  end

  attr :state, :atom, required: true

  defp order_state(assigns) do
    ~H"""
    <Primitives.status tone={state_tone(@state)} class="project-verdict__status">
      {state_name(@state)}
    </Primitives.status>
    """
  end

  attr :at, DateTime, required: true
  attr :allow_future, :boolean, default: false

  defp day(assigns) do
    ~H"""
    <%= if Format.valid_timestamp?(@at) do %>
      <time datetime={DateTime.to_iso8601(@at)}>
        {Format.format_date(@at, allow_future?: @allow_future)}
      </time>
    <% else %>
      <span>—</span>
    <% end %>
    """
  end

  defp pilot_refund_notice(%Order{refunded_at: %DateTime{}} = order, _refund, _stripe_rail?) do
    "Refund confirmed: #{format_cents(order.refund_cents)} #{refund_destination(order)}."
  end

  defp pilot_refund_notice(%Order{refund_state: state} = order, _refund, true)
       when state in [:refund_due, :refund_submitted, :refund_failed] do
    label =
      case state do
        :refund_failed -> "Stripe refund requires retry"
        :refund_submitted -> "Stripe refund in progress"
        :refund_due -> "Stripe refund queued"
      end

    "#{label}: #{format_cents(order.refund_cents)} to your card via Stripe."
  end

  defp pilot_refund_notice(%Order{} = order, refund, stripe_rail?) do
    if refund || (stripe_rail? && is_integer(order.refund_cents) && order.refund_cents > 0) do
      "Refund due: #{format_cents(order.refund_cents)} #{refund_destination(order)}."
    else
      nil
    end
  end

  defp present?(value) when is_binary(value), do: String.trim(value) != ""
  defp present?(_), do: false

  defp refund_destination(order) do
    if Order.stripe_rail?(order),
      do: "to your card via Stripe",
      else: "to the original paying wallet"
  end

  defp milestones(order) do
    [
      {"Requested", order.requested_at},
      {"Checking", order.checking_at},
      {"Quoted", order.quoted_at},
      {"Payment received", order.paid_at},
      {"Payment confirmed by Sean", order.payment_approved_at},
      {"Materials approved", order.materials_approved_at},
      {"Run started", order.started_at},
      {"Claimed", order.claimed_at},
      {"Staged for review", order.staged_at},
      {"Delivered", order.delivered_at},
      {"Refunded", order.refunded_at},
      {"Disputed", order.disputed_at},
      {"Cancelled", order.cancelled_at},
      {"Refused", order.refused_at},
      {"Expired", order.expired_at}
    ]
    |> Enum.filter(fn {_label, ts} -> match?(%DateTime{}, ts) and Format.valid_timestamp?(ts) end)
  end

  defp state_name(:intake), do: "Preparing invoice"
  defp state_name(:payment_received), do: "Payment received"
  defp state_name(:approved), do: "Ready to start"
  defp state_name(:review), do: "Delivery in review"
  defp state_name(:awaiting_payment), do: "Awaiting payment"
  defp state_name(:accepted), do: "Accepted"
  defp state_name(:requested), do: "Requested"
  defp state_name(:checking), do: "Checking"
  defp state_name(:quoted), do: "Quoted"
  defp state_name(:paid), do: "Paid"
  defp state_name(:running), do: "Running"
  defp state_name(:awaiting_decision), do: "Awaiting review"
  defp state_name(:delivered), do: "Delivered"
  defp state_name(:failed), do: "Failed"
  defp state_name(:refused), do: "Refused"
  defp state_name(:expired), do: "Expired"
  defp state_name(:cancelled), do: "Cancelled"

  defp state_tone(:delivered), do: "success"
  defp state_tone(state) when state in [:paid, :running, :quoted], do: "info"
  defp state_tone(state) when state in [:failed, :refused, :awaiting_decision], do: "warning"
  defp state_tone(_state), do: "neutral"

  defp upload_message(:too_large), do: "The file exceeds 5 MiB."
  defp upload_message(:too_many_files), do: "Attach one archive."
  defp upload_message(_error), do: "Attach a .tar.gz archive."

  defp customer_state(%{state: state, started_at: nil, paid_at: %DateTime{}} = order)
       when state in [:awaiting_payment, :paid] do
    cond do
      not Order.pilot?(order) -> state
      order.payment_approved_at && order.materials_approved_at -> :approved
      true -> :payment_received
    end
  end

  defp customer_state(order), do: order.state

  defp order_state_line(%{state: :intake}, true),
    do: "We’re reviewing your files and preparing your price."

  defp order_state_line(%{state: :awaiting_payment, paid_at: nil}, true),
    do: "Your price is ready. Pay by card to go ahead."

  defp order_state_line(order, _card_promo?), do: state_line(customer_state(order))

  defp state_line(:payment_received),
    do: "Sean reviews your payment and materials before starting work."

  defp state_line(:intake), do: "Sean is preparing the invoice and materials request."

  defp state_line(:awaiting_payment),
    do: "Sign the payment authorization and upload the requested materials."

  defp state_line(:approved),
    do: "Sean has approved your payment and materials. Your run is ready for him to start."

  defp state_line(:review), do: "The run is complete. Sean is reviewing the report for delivery."

  defp state_line(:accepted),
    do: "You accepted an earlier Skills pilot offer."

  defp state_line(:requested),
    do: "Request received. Techtree’s team will review the materials and issue a fixed quote."

  defp state_line(:checking),
    do: "Materials and scope are being checked before quoting."

  defp state_line(:quoted),
    do: "Your fixed quote is ready. Sean confirms payment and materials before starting the run."

  defp state_line(:paid),
    do: "Payment confirmed. Sean controls when factory work starts."

  defp state_line(:running),
    do: "Uplift Factory has claimed this order and is running the workflow."

  defp state_line(:awaiting_decision),
    do: "Run paused awaiting operator review before final delivery."

  defp state_line(:delivered),
    do: "Verified package delivered. Open the project to inspect results and download."

  defp state_line(:failed),
    do: "The run stopped with an error. Techtree’s team will follow up with diagnostics."

  defp state_line(:refused),
    do: "This request was declined during scoping."

  defp state_line(:expired),
    do: "The quote expired before payment."

  defp state_line(:cancelled),
    do: "Your order was cancelled."

  defp invoice_status("paid"), do: "Payment received"
  defp invoice_status("cancelled"), do: "Cancelled"
  defp invoice_status("awaiting_payment"), do: "Prepayment required"

  defp invoice_rail_label(%{rail: "tempo_mpp"}), do: "Tempo Mainnet (USDC.e)"
  defp invoice_rail_label(%{rail: "arc_x402"}), do: "Circle Arc Mainnet (USDC)"
  defp invoice_rail_label(%{rail: "arc_usdc"}), do: "Circle Arc Mainnet (USDC)"
  defp invoice_rail_label(_invoice), do: "Base Mainnet (USDC)"

  defp cli_commands(order) do
    show_cli = "regents call techtree_orders_show --scope techtree -a id=#{order.id} --json"

    package_cli =
      if order.delivered_project_id,
        do:
          "regents call techtree_account_project_package --scope techtree -a id=#{order.delivered_project_id} --json"

    trace_cli =
      if order.state == :delivered and order.include_trace,
        do: "regents call techtree_orders_trace --scope techtree -a id=#{order.id} --json"

    {show_cli, package_cli, trace_cli}
  end

  defp plan_saved?(order) do
    Order.adoption_supported?(order) and order.state == :delivered and
      is_binary(order.adoption_workflow)
  end

  defp report_status_errors(nil), do: []
  defp report_status_errors(form), do: FormErrors.messages(form[:adoption_status])

  defp format_quote(usdc_micro) when is_integer(usdc_micro) and usdc_micro > 0 do
    cents = Order.quote_cents(usdc_micro)
    format_cents(cents) <> " USDC"
  end

  defp format_quote(_other), do: "—"

  defp format_cents(cents) when is_integer(cents) and cents >= 0, do: Format.cents(cents)
  defp format_cents(_other), do: "—"

  defp size(bytes), do: Format.bytes(bytes)

  defp live_stage_text(%{live_progress: %{"stage" => stage}}) when is_binary(stage) do
    case String.trim(stage) do
      "" -> nil
      trimmed -> "Stage: #{SkillInsights.human_stage(trimmed)}"
    end
  end

  defp live_stage_text(_), do: nil

  defp live_events(%{live_progress: %{"events" => events}}) when is_list(events),
    do: Enum.reverse(events)

  defp live_events(_), do: []

  defp agent_label(wallet, agent_names) when is_binary(wallet) do
    short =
      if byte_size(wallet) > 12,
        do: "#{String.slice(wallet, 0, 6)}…#{String.slice(wallet, -4, 4)}",
        else: wallet

    case Map.get(agent_names || %{}, String.downcase(wallet)) do
      %{name: name} when is_binary(name) and name != "" -> "#{name} (#{short})"
      _ -> short
    end
  end
end
