defmodule RegentsWeb.AdminPilotsLive do
  @moduledoc "The founder's manual Techtree pilot desk. Each decision runs as the signed-in founder."
  use RegentsWeb, :live_view

  alias Regent.Primitives
  alias Regents.Techtree.{Enquiries, Factory}
  alias Regents.Techtree.Factory.Order

  @lanes [:skills, :evals, :environments, :models, :forecasting]

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Regents.PubSub, "techtree:pilot_payments")

    {:ok,
     socket
     |> assign(
       page_title: "Pilot desk",
       lane: :skills,
       model_tier: "standard",
       page_description: "Review orders, payments and factory results for Techtree pilots.",
       request_id: Ecto.UUID.generate(),
       notice: nil,
       receipt_order_id: nil,
       attempt_notes: [],
       selected_enquiry: nil,
       order: nil
     )
     |> allow_upload(:materials, accept: [".gz"], max_entries: 1, max_file_size: 5_242_880)}
  end

  @impl true
  def handle_params(%{"id" => id}, _uri, socket), do: {:noreply, load_order(socket, id)}

  def handle_params(params, _uri, socket) do
    admin = socket.assigns.admin

    case {Factory.list_admin_pilots(actor: admin),
          Enquiries.list_enquiries(
            query: [filter: [service: [in: @lanes]]],
            actor: admin,
            page: [limit: 50]
          )} do
      {{:ok, orders}, {:ok, page}} ->
        enquiry = Enum.find(page.results, &(&1.id == params["enquiry"]))

        {:noreply,
         assign(socket,
           order: nil,
           orders: orders,
           figures: figures(orders),
           enquiries: page.results,
           lane: if(enquiry, do: enquiry.service, else: :skills),
           selected_enquiry: enquiry
         )}

      _ ->
        {:noreply,
         socket
         |> assign(orders: [], figures: [], enquiries: [], order: nil)
         |> note(:error, "The pilot desk could not be loaded. Refresh to try again.")}
    end
  end

  @impl true
  def handle_info({:pilot_payment_verified, id}, socket) do
    if (socket.assigns.live_action == :show and socket.assigns.order) &&
         socket.assigns.order.id == id do
      {:noreply,
       socket
       |> load_order(id)
       |> note(:info, "Payment received. Review the receipt before approving it.")}
    else
      {:noreply,
       socket
       |> note(:info, "Payment received for another pilot.")
       |> assign(:receipt_order_id, id)}
    end
  end

  @impl true
  def handle_event("select_quote", %{"pilot" => attrs}, socket) do
    lane = Enum.find(@lanes, socket.assigns.lane, &(to_string(&1) == attrs["lane"]))
    tier = if attrs["model_tier"] == "moe", do: "moe", else: "standard"
    {:noreply, assign(socket, lane: lane, model_tier: tier)}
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
        refund: Factory.pilot_refund(order)
      )
    else
      _ -> assign(socket, order: nil)
    end
  end

  # The desk's five figures, from the pilot orders it has loaded.
  defp figures(orders) do
    minutes = for %{handling_minutes: minutes} when is_integer(minutes) <- orders, do: minutes

    paying =
      for %{paid_at: %DateTime{}, human_account_id: id} when is_integer(id) <- orders, do: id

    [
      {"Requests", length(orders)},
      {"Delivered", Enum.count(orders, &(&1.state == :delivered))},
      {"Adopted", Enum.count(orders, &(&1.adoption_status in [:revised, :test]))},
      {"Repeat",
       paying |> Enum.frequencies() |> Enum.count(fn {_account, paid} -> paid >= 2 end)},
      {"Minutes", if(minutes == [], do: "—", else: round(Enum.sum(minutes) / length(minutes)))}
    ]
  end

  # The customer's adoption plan, then how it went once they report it.
  defp adoption_answers(order) do
    plan = [
      {"Workflow", order.adoption_workflow},
      {"Setup", order.adoption_setup},
      {"Owner", order.adoption_owner},
      {"Target", order.adoption_target}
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

  defp minutes(1), do: "1 minute"
  defp minutes(count), do: "#{count} minutes"

  defp note_outcome(nil, _), do: "No completed measurement was recorded."

  defp note_outcome(%{"status" => "invalid_proposal", "reason" => "invalid_task"}, _),
    do: "Discarded before scoring. The proposed task failed validation."

  defp note_outcome(%{"status" => "invalid_proposal"}, _),
    do: "Discarded before scoring. The proposal had an invalid format."

  defp note_outcome(%{"decision" => "keep", "score" => score}, %{"score_before" => nil}),
    do: "Kept as the first measured candidate. Observed score #{score}."

  defp note_outcome(%{"decision" => decision, "score" => score, "retained_score" => retained}, _) do
    action = if decision == "keep", do: "Kept", else: "Discarded"
    "#{action}. Observed score #{score}. Retained score #{retained || "unmeasured"}."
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
  defp usd(cents), do: String.trim_leading(money(cents), "$")
  defp quoted_price(%{accepted_max_cents: amount}) when is_integer(amount), do: amount

  defp quoted_price(%{quote_amount: amount}) when is_integer(amount),
    do: Order.quote_cents(amount)

  defp quoted_price(_), do: nil

  defp displayed_price(%{offer: nil, quote_amount: micros}) when is_integer(micros),
    do:
      (micros
       |> Decimal.new()
       |> Decimal.div(1_000_000)
       |> Decimal.normalize()
       |> Decimal.to_string(:normal)) <> " USDC"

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

  defp money(cents) when is_integer(cents),
    do:
      "$" <>
        (Decimal.new(cents) |> Decimal.div(100) |> Decimal.round(2) |> Decimal.to_string(:normal))

  defp upload_error(:too_many_files), do: "Choose a single archive."
  defp upload_error(_), do: "Choose a .tar.gz archive of up to 5 MB."
  defp stamp(%DateTime{} = dt), do: Calendar.strftime(dt, "%b %-d, %Y · %H:%M UTC")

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

  defp state_name(state),
    do: state |> to_string() |> String.replace("_", " ") |> String.capitalize()
end
