defmodule RegentsWeb.Autolaunch.ExposureComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Regent.Primitives, as: P
  alias RegentChain.Review
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Exposure
  alias RegentsWeb.Autolaunch.Components.{PortfolioLink, SwapForm}
  alias RegentsWeb.Autolaunch.ExposureFormat, as: F
  alias RegentsWeb.Autolaunch.OnchainSteps
  alias RegentsWeb.Live.Session

  @stale_ms 10 * 60_000
  @approvals ~w(stock_approval usdc_approval token_approval)
  @usdc_decimals 6
  @done_titles %{
    "buy" => "Bought",
    "sell" => "Sold",
    "mint" => "Split done",
    "redeem" => "Redeemed"
  }
  @step_labels %{
    "usdc_approval" => "Approve USDC",
    "buy" => "Buy",
    "sell" => "Sell",
    "redeem" => "Redeem",
    "record" => "Record price",
    "settle" => "Apply price",
    "end" => "End after missing price"
  }
  @blocked_copy %{
    approve_first: "Approve first",
    no_liquidity: "Trading opens when liquidity is added",
    too_small: "Too small for the pool to pay anything back",
    not_enough_usdc: "Not enough USDC in this wallet",
    ended: "This series has ended",
    backing_short: "The series holds less stock than it owes, so this can't go through now",
    pair_required: "Until the series ends, redeem equal amounts of each",
    more_than_held: "More than this wallet holds",
    price_too_old: "The feed had no price in the 84 hours before this moment",
    missed_deadline: "Too late to record this price; the series can be ended",
    price_available: "This price can still be applied"
  }

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(
       inputs: %{},
       prepared: nil,
       refusal: nil,
       unsent: false,
       holdings: nil,
       holdings_key: nil,
       refresh: nil,
       leg: nil
     )}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}
  def update(%{refresh: ref}, %{assigns: %{refresh: ref}} = socket), do: {:ok, sync(socket)}
  def update(%{refresh: _older}, socket), do: {:ok, socket}

  def update(assigns, socket),
    do: {:ok, socket |> assign(assigns) |> OnchainSteps.adopt() |> sync()}

  @impl true
  def handle_event("onchain_active_wallet", params, socket) do
    active = OnchainSteps.active_wallet(params)

    if active == socket.assigns.active,
      do: {:noreply, socket},
      else: {:noreply, socket |> assign(active: active) |> sync()}
  end

  def handle_event("change", params, socket),
    do:
      {:noreply, socket |> assign(inputs: inputs(socket.assigns.kind, params)) |> prepare_form()}

  def handle_event("prepare_and_send", %{"form" => form, "step" => name}, socket)
      when is_map(form) and is_binary(name) do
    socket = assign(socket, inputs: inputs(socket.assigns.kind, form), unsent: false)

    with signer when is_binary(signer) <- signer(socket),
         {:ok, request} <- request(socket.assigns),
         {:ok, prepared} <- prepare(socket.assigns, request, signer) do
      socket = put_prepared(socket, signer, prepared)

      if sendable?(prepared, name),
        do: {:reply, %{review: socket.assigns.review, send: name}, socket},
        else: {:reply, %{}, socket}
    else
      nil ->
        {:reply, %{}, sync(socket)}

      {:error, _reason} ->
        {:reply, %{},
         socket |> sync() |> assign(unsent: true, press_note: OnchainSteps.unsent_note())}
    end
  end

  def handle_event("step_sent", params, socket), do: {:noreply, OnchainSteps.sent(socket, params)}

  def handle_event(
        "step_failed",
        %{"reason" => "step_unknown"},
        %{assigns: %{unsent: true}} = socket
      ),
      do: {:noreply, socket}

  def handle_event("step_failed", params, socket),
    do: {:noreply, OnchainSteps.failed(socket, params, :exposure, "Base")}

  def handle_event("check_again", %{"hash" => hash}, socket),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  @impl true
  def handle_async(:prepare, {:ok, {inputs, signer, result}}, socket) do
    if inputs == socket.assigns.inputs and signer == signer(socket) do
      case result do
        {:ok, prepared} ->
          {:noreply, socket |> put_prepared(signer, prepared) |> refresh_later(prepared)}

        {:error, reason} ->
          {:noreply,
           socket |> assign(prepared: nil, refusal: reason) |> OnchainSteps.put_review(nil)}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_async(:prepare, {:exit, _reason}, socket),
    do: {:noreply, assign(socket, refusal: :chain_unavailable)}

  def handle_async(:holdings, {:ok, {key, {:ok, holdings}}}, socket),
    do:
      {:noreply,
       if(key == socket.assigns.holdings_key,
         do: assign(socket, holdings: holdings),
         else: socket
       )}

  def handle_async(:holdings, _unread, socket), do: {:noreply, socket}

  def handle_async({:onchain_step, hash}, result, socket) do
    {:noreply,
     OnchainSteps.checked(socket, hash, result, fn socket, entry ->
       send(self(), {:exposure_changed, socket.assigns.series.address})

       if entry.step.step in ~w(buy sell mint redeem),
         do: send(self(), {:exposure_done, %{kind: entry.step.step, lines: []}})

       sync(socket)
     end)}
  end

  attr :id, :string, required: true
  attr :done, :map, required: true
  attr :dismiss, :string, required: true

  def toast(assigns) do
    ~H"""
    <SwapForm.toast id={@id} title={done_title(@done.kind)} dismiss_event={@dismiss}>
      <p :for={line <- @done.lines}>{line}</p>
      <PortfolioLink.portfolio_link />
    </SwapForm.toast>
    """
  end

  defp done_title(kind), do: Map.fetch!(@done_titles, kind)

  defp sync(socket), do: socket |> read_holdings() |> prepare_form()

  defp prepare_form(socket) do
    case {signer(socket), request(socket.assigns)} do
      {signer, {:ok, request}} when is_binary(signer) ->
        %{inputs: inputs} = socket.assigns
        assigns = Map.take(socket.assigns, [:series, :kind, :current_human_id])

        socket
        |> OnchainSteps.reviewed_for_signer(
          signer,
          &(&1 |> assign(prepared: nil) |> OnchainSteps.put_review(nil))
        )
        |> assign(refusal: nil)
        |> start_async(:prepare, fn -> {inputs, signer, prepare(assigns, request, signer)} end)

      {_signer, request} ->
        refusal = if match?({:error, _}, request), do: elem(request, 1)
        socket |> assign(prepared: nil, refusal: refusal) |> OnchainSteps.put_review(nil)
    end
    |> assign(mismatch: OnchainSteps.mismatch_note(socket.assigns.linked, socket.assigns.active))
  end

  defp read_holdings(%{assigns: %{kind: kind}} = socket)
       when kind in [:buy, :sell, :mint, :redeem] do
    case signer(socket) do
      nil ->
        assign(socket, holdings: nil, holdings_key: nil)

      signer ->
        %{series: %{address: series}, current_human_id: human_id} = socket.assigns
        key = {series, signer, human_id}

        socket =
          if key == socket.assigns.holdings_key, do: socket, else: assign(socket, holdings: nil)

        socket
        |> assign(holdings_key: key)
        |> start_async(:holdings, fn ->
          {key,
           Exposure.exposure_holdings(series, %{wallet: signer},
             actor: %Human{human_account_id: human_id}
           )}
        end)
    end
  end

  defp read_holdings(socket), do: socket

  defp put_prepared(socket, signer, prepared) do
    review =
      Review.new(socket.assigns.id, signer, prepared.chain, prepared.steps, socket.assigns.inputs)

    socket |> assign(prepared: prepared, refusal: nil) |> OnchainSteps.put_review(review)
  end

  defp refresh_later(socket, prepared) do
    ref = make_ref()

    Phoenix.LiveView.send_update_after(
      self(),
      socket.assigns.myself,
      %{refresh: ref},
      refresh_in(prepared, socket.assigns.series)
    )

    assign(socket, refresh: ref)
  end

  defp refresh_in(%{blocked: :too_early, facts: %{recordable_at: at}}, _series), do: until(at)

  defp refresh_in(%{blocked: :not_overdue}, %{next: %{deadline: deadline}}),
    do: until(deadline + 1)

  defp refresh_in(_prepared, _series), do: @stale_ms

  defp until(unix),
    do: ((unix - System.os_time(:second)) * 1_000 + 2_000) |> max(1_000) |> min(@stale_ms)

  defp prepare(assigns, request, signer) do
    actor = %Human{human_account_id: assigns.current_human_id}

    case Exposure.prepare_exposure(
           assigns.series.address,
           assigns.kind,
           Map.put(request, :signer, signer), actor: actor) do
      {:ok, prepared} -> {:ok, prepared}
      {:error, error} -> {:error, Exposure.reason(error)}
    end
  end

  defp signer(socket), do: OnchainSteps.signer(socket.assigns.linked, socket.assigns.active)
  defp take_account(socket, account), do: OnchainSteps.take_account(socket, account, &sync/1)

  defp request(%{inputs: inputs} = assigns),
    do:
      if(Enum.any?(Map.values(inputs), &String.contains?(&1, ",")),
        do: {:error, :comma_amount},
        else: typed(assigns)
      )

  defp typed(%{kind: :buy, inputs: inputs, leg: leg}),
    do: parse_leg(inputs["amount"], @usdc_decimals, %{leg: leg})

  defp typed(%{kind: :sell, inputs: inputs, leg: leg, series: series}),
    do: parse_leg(inputs["amount"], series.stock.decimals, %{leg: leg})

  defp typed(%{kind: :mint, inputs: inputs, series: series}),
    do: parse_leg(inputs["amount"], series.stock.decimals, %{})

  defp typed(%{kind: :redeem, inputs: inputs, series: %{status: :ended} = series}) do
    decimals = series.stock.decimals
    overnight = leg_amount(inputs["overnight"], decimals)
    session = leg_amount(inputs["session"], decimals)

    if is_integer(overnight) and is_integer(session) and overnight + session > 0,
      do: {:ok, %{overnight: overnight, session: session}},
      else: {:error, :invalid_amount}
  end

  defp typed(%{kind: :redeem, inputs: inputs, series: series}) do
    case F.parse_tokens(inputs["pairs"] || "", series.stock.decimals) do
      nil -> {:error, :invalid_amount}
      pairs -> {:ok, %{overnight: pairs, session: pairs}}
    end
  end

  defp typed(_assigns), do: {:ok, %{}}

  defp parse_leg(raw, decimals, extra) do
    case F.parse_tokens(raw || "", decimals) do
      nil -> {:error, :invalid_amount}
      amount -> {:ok, Map.put(extra, :amount, amount)}
    end
  end

  defp leg_amount(text, decimals),
    do: if(String.trim(text || "") in ["", "0"], do: 0, else: F.parse_tokens(text, decimals))

  defp inputs(kind, form) when kind in [:buy, :sell, :mint], do: Map.take(form, ~w(amount))
  defp inputs(:redeem, form), do: Map.take(form, ~w(pairs overnight session))
  defp inputs(_kind, _form), do: %{}

  defp filled(%{kind: :buy}, h), do: %{"amount" => F.tokens(h.usdc, @usdc_decimals)}

  defp filled(%{kind: :sell, leg: leg, series: s}, h),
    do: %{"amount" => F.tokens(Map.fetch!(h, leg), s.stock.decimals)}

  defp filled(%{kind: :mint, series: s}, h),
    do: %{"amount" => F.tokens(min(h.stock, room(s)), s.stock.decimals)}

  defp filled(%{kind: :redeem, series: s}, h) do
    d = s.stock.decimals

    %{
      "pairs" => F.tokens(min(h.overnight, h.session), d),
      "overnight" => F.tokens(h.overnight, d),
      "session" => F.tokens(h.session, d)
    }
  end

  defp room(series), do: max(series.deposit_cap - series.accounted, 0)

  defp max_fill(id, kind, leg, series, holdings) do
    %{kind: kind, leg: leg, series: series}
    |> filled(holdings)
    |> Enum.reduce(%JS{}, fn {name, value}, js ->
      JS.dispatch(js, "autolaunch:fill",
        to: "##{id}-form input[name=#{name}]",
        detail: %{value: value}
      )
    end)
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        steps: steps(assigns),
        blocked: assigns.prepared && blocked_words(assigns.prepared.blocked, assigns),
        refused: refusal_words(assigns.refusal),
        decimals: assigns.series.stock.decimals
      )

    ~H"""
    <section id={@id} class="exposure-panel" phx-hook="OnchainSteps" data-onchain-prepare>
      <form
        :if={@kind in [:buy, :sell, :mint, :redeem]}
        id={"#{@id}-form"}
        class="exposure-panel__form"
        phx-change="change"
        phx-submit="change"
        phx-target={@myself}
      >
        <.amount
          :if={@kind == :buy}
          name="amount"
          label="Spend"
          value={@inputs["amount"]}
          unit="USDC"
        />
        <.amount
          :if={@kind == :sell}
          name="amount"
          label="Sell"
          value={@inputs["amount"]}
          unit={Map.fetch!(@series, @leg).symbol}
        />
        <.amount
          :if={@kind == :mint}
          name="amount"
          label="Amount"
          value={@inputs["amount"]}
          unit={@series.stock.symbol}
        />
        <.amount
          :if={@kind == :redeem and @series.status != :ended}
          name="pairs"
          label="Pairs"
          value={@inputs["pairs"]}
          unit="of each"
        />
        <.amount
          :if={@kind == :redeem and @series.status == :ended}
          name="overnight"
          label="After-hours"
          value={@inputs["overnight"]}
          unit={@series.overnight.symbol}
        />
        <.amount
          :if={@kind == :redeem and @series.status == :ended}
          name="session"
          label="Market-hours"
          value={@inputs["session"]}
          unit={@series.session.symbol}
        />
        <p :if={@holdings} class="exposure-panel__balance">
          <span>{balance(@kind, @holdings, @series, @leg)}</span>
          <button type="button" phx-click={max_fill(@id, @kind, @leg, @series, @holdings)}>Max</button>
        </p>
      </form>

      <dl :if={@prepared && @prepared.facts != %{}} class="exposure-panel__facts">
        <%= for {dt, dd} <- fact_rows(@kind, @prepared.facts, @series) do %>
          <dt>{dt}</dt>
          <dd>{dd}</dd>
        <% end %>
      </dl>

      <p :if={@refused} class="exposure-panel__problem" role="alert">{@refused}</p>
      <p class="exposure-panel__note" hidden={!@mismatch}>{@mismatch}</p>

      <ol class="exposure-panel__steps">
        <li :for={step <- @steps} class="exposure-panel__step" data-state={step.state}>
          <P.button
            variant={if step.approval?, do: "secondary", else: nil}
            data-onchain-step={step.name}
            disabled={step.disabled?}
            aria-describedby={step.disabled? && "#{@id}-#{step.name}-why"}
          >
            <span data-press-label>{step.label}</span>
          </P.button>
          <div class="exposure-panel__step-words">
            <span :if={step.words}>{step.words}</span>
            <span :if={step.disabled?} id={"#{@id}-#{step.name}-why"}>{@blocked}</span>
          </div>
          <P.button
            :if={step.stalled?}
            variant="quiet"
            phx-click="check_again"
            phx-value-hash={step.entry.hash}
            phx-target={@myself}
          >
            Check again
          </P.button>
        </li>
      </ol>

      <p :if={@press_note} class="exposure-panel__note" role="status">{@press_note}</p>
      <p class="exposure-panel__note" role="status" data-onchain-lost>
        <span>Connection lost. Nothing was sent.</span>
      </p>
    </section>
    """
  end

  attr :name, :string, required: true
  attr :label, :string, required: true
  attr :value, :string, default: nil
  attr :unit, :string, required: true

  defp amount(assigns) do
    ~H"""
    <label class="exposure-panel__field">
      <span>{@label}</span>
      <span class="exposure-panel__input">
        <input
          name={@name}
          value={@value}
          inputmode="decimal"
          autocomplete="off"
          spellcheck="false"
          placeholder="0"
          phx-debounce="250"
          data-onchain-input={@name}
        />
        <span aria-hidden="true">{@unit}</span>
      </span>
    </label>
    """
  end

  defp balance(:buy, h, _s, _leg), do: "Wallet: #{F.tokens(h.usdc, @usdc_decimals)} USDC"

  defp balance(:sell, h, s, leg),
    do: "Wallet: #{F.tokens(Map.fetch!(h, leg), s.stock.decimals)} #{Map.fetch!(s, leg).symbol}"

  defp balance(:mint, h, s, _leg),
    do: "Wallet: #{F.tokens(h.stock, s.stock.decimals)} #{s.stock.symbol}"

  defp balance(:redeem, h, s, _leg),
    do:
      "Wallet: #{F.tokens(h.overnight, s.stock.decimals)} After-hours, #{F.tokens(h.session, s.stock.decimals)} Market-hours"

  defp fact_rows(:buy, f, s),
    do: [
      {"You pay", "#{F.tokens(f.amount, f.usdc_decimals)} USDC"},
      {"You receive",
       "about #{expected(f.expected, s.stock.decimals)} #{Map.fetch!(s, f.leg).symbol}, at least #{expected(f.minimum, s.stock.decimals)}"}
    ]

  defp fact_rows(:sell, f, s),
    do: [
      {"You sell", "#{F.tokens(f.amount, s.stock.decimals)} #{Map.fetch!(s, f.leg).symbol}"},
      {"You receive",
       "about #{expected(f.expected, f.usdc_decimals)} USDC, at least #{expected(f.minimum, f.usdc_decimals)}"}
    ]

  defp fact_rows(:mint, f, s) do
    amt = F.tokens(f.amount, s.stock.decimals)

    [
      {"You deposit", "#{amt} #{s.stock.symbol}"},
      {"You receive", "#{amt} #{s.overnight.symbol} and #{amt} #{s.session.symbol}"}
    ]
  end

  defp fact_rows(:redeem, f, s),
    do: [
      {"You receive",
       "#{if(f.paid, do: F.tokens(f.paid, s.stock.decimals), else: "—")} #{s.stock.symbol}"}
    ]

  defp fact_rows(:update, %{source: %{round: round}} = f, _s),
    do: [{"Price", "#{kind_word(f.kind)} #{F.moment(f.at)} New York"}, {"Feed round", round}]

  defp fact_rows(:update, f, _s),
    do: [{"Price", "#{kind_word(f.kind)} #{F.moment(f.at)} New York"}]

  defp fact_rows(:end, f, _s), do: [{"Missing price", "#{F.moment(f.at)} New York"}]

  defp expected(nil, _decimals), do: "—"
  defp expected(amount, decimals), do: F.tokens(amount, decimals)
  defp kind_word(:open), do: "Open,"
  defp kind_word(:close), do: "Close,"

  defp steps(%{kind: kind, review: review, presses: presses, prepared: prepared} = assigns) do
    kind
    |> step_names(prepared)
    |> Enum.map(fn name ->
      entry = review && OnchainSteps.entry(presses, review, name)
      described = entry && OnchainSteps.describe(entry, "Base")
      approval? = name in @approvals

      %{
        name: name,
        label: label(name, assigns),
        approval?: approval?,
        disabled?: prepared != nil and not sendable?(prepared, name),
        state: step_state(described, approval?, prepared),
        words: described && described.state != :confirmed && described.words,
        entry: entry,
        stalled?: described && described.state == :stalled
      }
    end)
  end

  defp sendable?(%{steps: steps, blocked: blocked}, name),
    do: Enum.any?(steps, &(&1.step == name)) and (name in @approvals or is_nil(blocked))

  defp step_state(%{state: state}, _, _) when state in [:pending, :stalled], do: :pending
  defp step_state(%{state: :confirmed}, _, _), do: :done
  defp step_state(%{}, _, _), do: :failed
  defp step_state(_unsent, true, %{approved: true}), do: :done
  defp step_state(_unsent, _, _), do: :ready

  defp step_names(:buy, _), do: ~w(usdc_approval buy)
  defp step_names(:sell, _), do: ~w(token_approval sell)
  defp step_names(:mint, _), do: ~w(stock_approval mint)
  defp step_names(:redeem, _), do: ~w(redeem)
  defp step_names(:end, _), do: ~w(end)
  defp step_names(:update, %{steps: [_ | _] = steps}), do: Enum.map(steps, & &1.step)
  defp step_names(:update, _), do: ~w(record settle)

  defp label("token_approval", %{series: s, leg: leg}), do: "Approve #{Map.fetch!(s, leg).symbol}"
  defp label("stock_approval", %{series: s}), do: "Approve #{s.stock.symbol}"
  defp label("mint", %{series: s}), do: "Split #{s.stock.symbol}"
  defp label(name, _assigns), do: Map.fetch!(@step_labels, name)

  defp blocked_words(nil, _a), do: nil

  defp blocked_words(:not_open, %{series: %{next: %{recordable_at: at}}}),
    do: "Opens #{F.moment(at)} New York at the earliest"

  defp blocked_words(:not_open, _a), do: "Opens once the first close is applied"

  defp blocked_words(:above_cap, %{series: s}),
    do: "Only #{F.tokens(room(s), s.stock.decimals)} #{s.stock.symbol} left under the cap"

  defp blocked_words(:not_enough_stock, %{series: s}),
    do: "Not enough #{s.stock.symbol} in this wallet"

  defp blocked_words(:too_early, %{prepared: %{facts: %{recordable_at: at}}}),
    do: "Can be recorded from #{F.moment(at)} New York"

  defp blocked_words(:not_overdue, %{series: %{next: next}}),
    do: "Possible after #{F.moment(next.deadline)} New York"

  defp blocked_words(reason, _a), do: Map.fetch!(@blocked_copy, reason)

  defp refusal_words(reason) when reason in [nil, :invalid_amount, :wrong_signer], do: nil
  defp refusal_words(:comma_amount), do: "Write amounts with a point, as in 0.4."
  defp refusal_words(:unknown_series), do: "This series isn't on this site."
  defp refusal_words(_unavailable), do: "Base couldn't be read just now. Try again in a moment."
end
