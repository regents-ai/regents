defmodule RegentsWeb.Autolaunch.ExposureComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  alias Regent.Primitives, as: P
  alias RegentChain.Review
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Exposure
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, SwapForm}
  alias RegentsWeb.Autolaunch.ExposureFormat, as: F
  alias RegentsWeb.Autolaunch.OnchainSteps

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
  def mount(socket),
    do:
      OnchainSteps.mount(socket, &take_account/2,
        inputs: %{},
        prepared: nil,
        refusal: nil,
        unsent: false,
        holdings: nil,
        holdings_key: nil,
        refresh: nil,
        leg: nil
      )

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}
  def update(%{refresh: ref}, %{assigns: %{refresh: ref}} = s), do: {:ok, sync(s)}
  def update(%{refresh: _}, s), do: {:ok, s}
  def update(assigns, s), do: {:ok, s |> assign(assigns) |> OnchainSteps.adopt() |> sync()}

  @impl true
  def handle_event("onchain_active_wallet", p, s) do
    active = OnchainSteps.active_wallet(p)
    {:noreply, if(active == s.assigns.active, do: s, else: s |> assign(active: active) |> sync())}
  end

  def handle_event("change", p, s),
    do: {:noreply, s |> assign(inputs: inputs(s.assigns.kind, p)) |> prepare_form()}

  def handle_event("prepare_and_send", %{"form" => form, "step" => name}, s)
      when is_map(form) and is_binary(name) do
    s = assign(s, inputs: inputs(s.assigns.kind, form), unsent: false)

    with sig when is_binary(sig) <- OnchainSteps.signer(s),
         {:ok, req} <- request(s.assigns),
         {:ok, prep} <- prepare(s.assigns, req, sig) do
      s = put_prepared(s, sig, prep)

      {:reply, if(sendable?(prep, name), do: %{review: s.assigns.review, send: name}, else: %{}),
       s}
    else
      nil ->
        {:reply, %{}, sync(s)}

      {:error, _} ->
        {:reply, %{}, s |> sync() |> assign(unsent: true, press_note: OnchainSteps.unsent_note())}
    end
  end

  def handle_event("step_failed", %{"reason" => "step_unknown"}, %{assigns: %{unsent: true}} = s),
    do: {:noreply, s}

  def handle_event(ev, p, s) when ev in ~w(step_sent step_failed check_again),
    do: OnchainSteps.step_event(ev, p, s, flow: :exposure, network: "Base")

  @impl true
  def handle_async(:prepare, {:ok, {inputs, sig, res}}, s) do
    if inputs == s.assigns.inputs and sig == OnchainSteps.signer(s) do
      case res do
        {:ok, p} ->
          {:noreply, s |> put_prepared(sig, p) |> refresh_later(p)}

        {:error, r} ->
          {:noreply, s |> assign(prepared: nil, refusal: r) |> OnchainSteps.put_review(nil)}
      end
    else
      {:noreply, s}
    end
  end

  def handle_async(:prepare, {:exit, _}, s),
    do: {:noreply, assign(s, refusal: :chain_unavailable)}

  def handle_async(:holdings, {:ok, {key, {:ok, h}}}, s),
    do: {:noreply, if(key == s.assigns.holdings_key, do: assign(s, holdings: h), else: s)}

  def handle_async(:holdings, _, s), do: {:noreply, s}

  def handle_async({:onchain_step, h}, res, s) do
    {:noreply,
     OnchainSteps.checked(s, h, res, fn s, e ->
       send(self(), {:exposure_changed, s.assigns.series.address})

       if e.step.step in ~w(buy sell mint redeem),
         do: send(self(), {:exposure_done, %{kind: e.step.step, lines: []}})

       sync(s)
     end)}
  end

  attr :id, :string, required: true
  attr :done, :map, required: true
  attr :dismiss, :string, required: true

  def toast(assigns) do
    ~H"""
    <SwapForm.toast id={@id} title={done_title(@done.kind)} dismiss_event={@dismiss}>
      <p :for={line <- @done.lines}>{line}</p>
      <AutolaunchHelpers.portfolio_link />
    </SwapForm.toast>
    """
  end

  defp done_title(k), do: Map.fetch!(@done_titles, k)
  defp sync(s), do: s |> read_holdings() |> prepare_form()

  defp prepare_form(s) do
    case {OnchainSteps.signer(s), request(s.assigns)} do
      {sig, {:ok, req}} when is_binary(sig) ->
        inputs = s.assigns.inputs
        a = Map.take(s.assigns, [:series, :kind, :current_human_id])

        s
        |> OnchainSteps.reviewed_for_signer(
          sig,
          &(&1 |> assign(prepared: nil) |> OnchainSteps.put_review(nil))
        )
        |> assign(refusal: nil)
        |> start_async(:prepare, fn -> {inputs, sig, prepare(a, req, sig)} end)

      {_, req} ->
        s
        |> assign(prepared: nil, refusal: if(match?({:error, _}, req), do: elem(req, 1)))
        |> OnchainSteps.put_review(nil)
    end
    |> OnchainSteps.assign_mismatch()
  end

  defp read_holdings(%{assigns: %{kind: k}} = s) when k in [:buy, :sell, :mint, :redeem] do
    case OnchainSteps.signer(s) do
      nil ->
        assign(s, holdings: nil, holdings_key: nil)

      sig ->
        %{series: %{address: ser}, current_human_id: id} = s.assigns
        key = {ser, sig, id}
        s = if key == s.assigns.holdings_key, do: s, else: assign(s, holdings: nil)

        s
        |> assign(holdings_key: key)
        |> start_async(:holdings, fn ->
          {key,
           Exposure.exposure_holdings(ser, %{wallet: sig}, actor: %Human{human_account_id: id})}
        end)
    end
  end

  defp read_holdings(s), do: s

  defp put_prepared(s, sig, p) do
    review = Review.new(s.assigns.id, sig, p.chain, p.steps, s.assigns.inputs)
    s |> assign(prepared: p, refusal: nil) |> OnchainSteps.put_review(review)
  end

  defp refresh_later(s, p) do
    ref = make_ref()

    Phoenix.LiveView.send_update_after(
      self(),
      s.assigns.myself,
      %{refresh: ref},
      refresh_in(p, s.assigns.series)
    )

    assign(s, refresh: ref)
  end

  defp refresh_in(%{blocked: :too_early, facts: %{recordable_at: at}}, _), do: until(at)
  defp refresh_in(%{blocked: :not_overdue}, %{next: %{deadline: d}}), do: until(d + 1)
  defp refresh_in(_, _), do: @stale_ms

  defp until(unix),
    do: ((unix - System.os_time(:second)) * 1_000 + 2_000) |> max(1_000) |> min(@stale_ms)

  defp prepare(a, req, sig) do
    case Exposure.prepare_exposure(a.series.address, a.kind, Map.put(req, :signer, sig),
           actor: %Human{human_account_id: a.current_human_id}
         ) do
      {:ok, p} -> {:ok, p}
      {:error, err} -> {:error, Exposure.reason(err)}
    end
  end

  defp take_account(s, acct), do: OnchainSteps.take_account(s, acct, &sync/1)

  defp request(%{inputs: i} = a),
    do:
      if(Enum.any?(Map.values(i), &String.contains?(&1, ",")),
        do: {:error, :comma_amount},
        else: typed(a)
      )

  defp typed(%{kind: :buy, inputs: i, leg: leg}),
    do: parse_leg(i["amount"], @usdc_decimals, %{leg: leg})

  defp typed(%{kind: :sell, inputs: i, leg: leg, series: s}),
    do: parse_leg(i["amount"], s.stock.decimals, %{leg: leg})

  defp typed(%{kind: :mint, inputs: i, series: s}),
    do: parse_leg(i["amount"], s.stock.decimals, %{})

  defp typed(%{kind: :redeem, inputs: i, series: %{status: :ended} = s}) do
    {o, se} =
      {leg_amount(i["overnight"], s.stock.decimals), leg_amount(i["session"], s.stock.decimals)}

    if is_integer(o) and is_integer(se) and o + se > 0,
      do: {:ok, %{overnight: o, session: se}},
      else: {:error, :invalid_amount}
  end

  defp typed(%{kind: :redeem, inputs: i, series: s}) do
    case F.parse_tokens(i["pairs"] || "", s.stock.decimals) do
      nil -> {:error, :invalid_amount}
      pairs -> {:ok, %{overnight: pairs, session: pairs}}
    end
  end

  defp typed(_), do: {:ok, %{}}

  defp parse_leg(raw, dec, extra) do
    case F.parse_tokens(raw || "", dec) do
      nil -> {:error, :invalid_amount}
      amt -> {:ok, Map.put(extra, :amount, amt)}
    end
  end

  defp leg_amount(t, d),
    do: if(String.trim(t || "") in ["", "0"], do: 0, else: F.parse_tokens(t, d))

  defp inputs(k, f) when k in [:buy, :sell, :mint], do: Map.take(f, ~w(amount))
  defp inputs(:redeem, f), do: Map.take(f, ~w(pairs overnight session))
  defp inputs(_, _), do: %{}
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

  defp room(s), do: max(s.deposit_cap - s.accounted, 0)

  defp max_fill(id, k, leg, ser, h) do
    Enum.reduce(filled(%{kind: k, leg: leg, series: ser}, h), %JS{}, fn {name, val}, js ->
      JS.dispatch(js, "autolaunch:fill",
        to: "##{id}-form input[name=#{name}]",
        detail: %{value: val}
      )
    end)
  end

  defp amount_fields(:buy, _, _, i), do: [{"amount", "Spend", i["amount"], "USDC"}]

  defp amount_fields(:sell, s, leg, i),
    do: [{"amount", "Sell", i["amount"], Map.fetch!(s, leg).symbol}]

  defp amount_fields(:mint, s, _, i), do: [{"amount", "Amount", i["amount"], s.stock.symbol}]

  defp amount_fields(:redeem, %{status: :ended} = s, _, i),
    do: [
      {"overnight", "After-hours", i["overnight"], s.overnight.symbol},
      {"session", "Market-hours", i["session"], s.session.symbol}
    ]

  defp amount_fields(:redeem, _, _, i), do: [{"pairs", "Pairs", i["pairs"], "of each"}]
  defp amount_fields(_, _, _, _), do: []

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        steps: steps(assigns),
        fields: amount_fields(assigns.kind, assigns.series, assigns.leg, assigns.inputs),
        blocked: assigns.prepared && blocked_words(assigns.prepared.blocked, assigns),
        refused: refusal_words(assigns.refusal)
      )

    ~H"""
    <section id={@id} class="exposure-panel" phx-hook="OnchainSteps" data-onchain-prepare>
      <form
        :if={@fields != []}
        id={"#{@id}-form"}
        class="exposure-panel__form"
        phx-change="change"
        phx-submit="change"
        phx-target={@myself}
      >
        <label :for={{name, label, value, unit} <- @fields} class="exposure-panel__field">
          <span>{label}</span>
          <span class="exposure-panel__input">
            <input
              name={name}
              value={value}
              inputmode="decimal"
              autocomplete="off"
              spellcheck="false"
              placeholder="0"
              phx-debounce="250"
              data-onchain-input={name}
            />
            <span aria-hidden="true">{unit}</span>
          </span>
        </label>
        <p :if={@holdings} class="exposure-panel__balance">
          <span>{balance(@kind, @holdings, @series, @leg)}</span>
          <button type="button" phx-click={max_fill(@id, @kind, @leg, @series, @holdings)}>Max</button>
        </p>
      </form>

      <dl :if={@prepared && @prepared.facts != %{}} class="exposure-panel__facts">
        <%= for {dt, dd} <- fact_rows(@kind, @prepared.facts, @series) do %>
          <dt>{dt}</dt><dd>{dd}</dd>
        <% end %>
      </dl>

      <p :if={@refused} class="exposure-panel__problem" role="alert">{@refused}</p>
      <p class="exposure-panel__note" hidden={!@mismatch}>{@mismatch}</p>

      <ol class="exposure-panel__steps">
        <li :for={step <- @steps} class="exposure-panel__step" data-state={step.state}>
          <P.button
            variant={if step.approval?, do: "secondary"}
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
          >Check again</P.button>
        </li>
      </ol>

      <p :if={@press_note} class="exposure-panel__note" role="status">{@press_note}</p>
      <SwapForm.lost_note class="exposure-panel__note" />
    </section>
    """
  end

  defp balance(:buy, h, _, _), do: "Wallet: #{F.tokens(h.usdc, @usdc_decimals)} USDC"

  defp balance(:sell, h, s, leg),
    do: "Wallet: #{F.tokens(Map.fetch!(h, leg), s.stock.decimals)} #{Map.fetch!(s, leg).symbol}"

  defp balance(:mint, h, s, _),
    do: "Wallet: #{F.tokens(h.stock, s.stock.decimals)} #{s.stock.symbol}"

  defp balance(:redeem, h, s, _),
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

  defp fact_rows(:update, %{source: %{round: r}} = f, _),
    do: [{"Price", "#{kind_word(f.kind)} #{F.moment(f.at)} New York"}, {"Feed round", r}]

  defp fact_rows(:update, f, _),
    do: [{"Price", "#{kind_word(f.kind)} #{F.moment(f.at)} New York"}]

  defp fact_rows(:end, f, _), do: [{"Missing price", "#{F.moment(f.at)} New York"}]
  defp expected(nil, _), do: "—"
  defp expected(a, d), do: F.tokens(a, d)
  defp kind_word(:open), do: "Open,"
  defp kind_word(:close), do: "Close,"

  defp steps(%{kind: k, review: r, presses: ps, prepared: p} = a) do
    Enum.map(step_names(k, p), fn name ->
      e = r && OnchainSteps.entry(ps, r, name)
      d = e && OnchainSteps.describe(e, "Base")
      app? = name in @approvals

      %{
        name: name,
        label: label(name, a),
        approval?: app?,
        disabled?: p != nil and not sendable?(p, name),
        state: step_state(d, app?, p),
        words: d && d.state != :confirmed && d.words,
        entry: e,
        stalled?: d && d.state == :stalled
      }
    end)
  end

  defp sendable?(%{steps: steps, blocked: b}, n),
    do: Enum.any?(steps, &(&1.step == n)) and (n in @approvals or is_nil(b))

  defp step_state(%{state: s}, _, _) when s in [:pending, :stalled], do: :pending
  defp step_state(%{state: :confirmed}, _, _), do: :done
  defp step_state(%{}, _, _), do: :failed
  defp step_state(_, true, %{approved: true}), do: :done
  defp step_state(_, _, _), do: :ready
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
  defp label(n, _), do: Map.fetch!(@step_labels, n)
  defp blocked_words(nil, _), do: nil

  defp blocked_words(:not_open, %{series: %{next: %{recordable_at: at}}}),
    do: "Opens #{F.moment(at)} New York at the earliest"

  defp blocked_words(:not_open, _), do: "Opens once the first close is applied"

  defp blocked_words(:above_cap, %{series: s}),
    do: "Only #{F.tokens(room(s), s.stock.decimals)} #{s.stock.symbol} left under the cap"

  defp blocked_words(:not_enough_stock, %{series: s}),
    do: "Not enough #{s.stock.symbol} in this wallet"

  defp blocked_words(:too_early, %{prepared: %{facts: %{recordable_at: at}}}),
    do: "Can be recorded from #{F.moment(at)} New York"

  defp blocked_words(:not_overdue, %{series: %{next: n}}),
    do: "Possible after #{F.moment(n.deadline)} New York"

  defp blocked_words(r, _), do: Map.fetch!(@blocked_copy, r)
  defp refusal_words(r) when r in [nil, :invalid_amount, :wrong_signer], do: nil
  defp refusal_words(:comma_amount), do: "Write amounts with a point, as in 0.4."
  defp refusal_words(:unknown_series), do: "This series isn't on this site."
  defp refusal_words(_), do: "Base couldn't be read just now. Try again in a moment."
end
