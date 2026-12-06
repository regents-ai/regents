defmodule RegentsWeb.Autolaunch.CoveredCallComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  alias Phoenix.LiveView.JS
  alias Regent.Primitives, as: P
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.CoveredCalls
  alias Regents.Autolaunch.CoveredCalls.{Book, Deployment, Terms}
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, SwapForm}
  alias RegentsWeb.Autolaunch.CoveredCallsFormat, as: F
  alias RegentsWeb.Autolaunch.{OnchainSteps, StakeComponent}

  @tickets [:list, :fill, :bid, :sell_to_bid]
  @typed [:exercise, :raise_bid]
  @approvals ~w(stock_approval usdc_approval)
  @soon 3 * 86_400

  @action_labels %{
    list: "List calls",
    fill: "Buy calls",
    exercise: "Exercise",
    cancel: "Stop selling",
    collect_strike: "Collect USDC",
    bid: "Place bid",
    sell_to_bid: "Sell now",
    raise_bid: "Raise",
    cancel_bid: "Stop",
    refund_bid: "Refund"
  }
  @step_labels %{
    "usdc_approval" => "Approve USDC",
    "list" => "Confirm listing",
    "fill" => "Confirm purchase",
    "exercise" => "Confirm exercise",
    "cancel" => "Confirm stop",
    "claim" => "Confirm collection",
    "collect_strike" => "Confirm collection",
    "bid" => "Confirm bid",
    "sell_to_bid" => "Confirm sale",
    "raise_bid" => "Confirm raise",
    "cancel_bid" => "Confirm stop",
    "refund_bid" => "Confirm refund"
  }
  @titles %{
    list: "You’re listing",
    fill: "You’re buying",
    exercise: "You’re exercising",
    claim: "You’re collecting",
    collect_strike: "You’re collecting",
    refund_bid: "You’re collecting",
    bid: "You’re bidding",
    sell_to_bid: "You’re selling",
    raise_bid: "You’re raising",
    cancel: "You’re stopping",
    cancel_bid: "You’re stopping"
  }
  @done_titles %{
    list: "Listed",
    fill: "Bought",
    exercise: "Exercised",
    cancel: "Stopped",
    claim: "Collected",
    collect_strike: "Collected",
    bid: "Bid placed",
    sell_to_bid: "Sold",
    raise_bid: "Raised",
    cancel_bid: "Stopped",
    refund_bid: "Refunded"
  }
  @blocked_copy %{
    not_enough_usdc: "Not enough USDC on Base",
    corporate_action: "A split or dividend is scheduled before this expiry",
    fills_closed: "Sales closed at expiry",
    sold_out: "Not that many left",
    exercise_closed: "Window closed",
    more_than_held: "More than you hold",
    not_seller: "Only the seller's wallet can do this",
    nothing_to_cancel: "Nothing left to stop",
    nothing_to_claim: "Nothing to collect yet",
    nothing_to_collect: "No USDC to collect yet",
    not_bidder: "Only the bidder's wallet can do this",
    bid_expired: "Bid expired",
    more_than_bid: "More than the bid wants",
    nothing_to_refund: "Nothing to refund"
  }
  @refusal_copy %{
    expiry_not_offered: "Choose one of the Friday expiries.",
    expiry_passed: "That expiry has passed. Choose a later Friday.",
    unknown_listing: "This listing no longer exists.",
    unknown_bid: "This bid no longer exists.",
    wrong_signer: "Use one of your account's own wallets."
  }

  @impl true
  def mount(socket) do
    OnchainSteps.mount(socket, &take_account/2,
      inputs: %{},
      quote: nil,
      refusal: nil,
      reviewed: nil,
      landed: MapSet.new(),
      openings: 0,
      typed: false,
      notice: nil,
      listing: nil,
      bid: nil,
      holding: nil,
      order: nil,
      variant: "primary",
      balance_for: nil,
      balance_reads: 0
    )
  end

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}

  def update(assigns, socket) do
    socket = assign(socket, assigns)

    socket =
      if socket.assigns.typed, do: socket, else: assign(socket, inputs: defaults(socket.assigns))

    {:ok, socket |> OnchainSteps.adopt() |> sync()}
  end

  @impl true
  def handle_event(ev, p, s)
      when ev in ~w(onchain_active_wallet step_sent step_failed check_again close_review) do
    OnchainSteps.step_event(ev, p, s,
      on_active: &sync/1,
      clear_notice: true,
      flow: :covered_calls,
      network: "Base"
    )
  end

  def handle_event("refresh_funds", _, s),
    do: {:noreply, s |> update(:balance_reads, &(&1 + 1)) |> sync()}

  def handle_event("change", p, s),
    do:
      {:noreply, s |> assign(inputs: Map.take(p, ["amount"]), typed: true, notice: nil) |> sync()}

  def handle_event("review", p, s) do
    s =
      if s.assigns.kind in @typed and is_map_key(p, "amount"),
        do: assign(s, inputs: Map.take(p, ["amount"]), typed: true),
        else: s

    {:noreply, reviewed(s)}
  end

  @impl true
  def handle_async(:quote, {:ok, {req, sig, res}}, s) do
    if {:ok, req} == request(s.assigns) and sig == OnchainSteps.signer(s) do
      case res do
        {:ok, p} -> {:noreply, assign(s, quote: {req, sig, p}, refusal: nil)}
        {:error, r} -> {:noreply, assign(s, quote: nil, refusal: r)}
      end
    else
      {:noreply, s}
    end
  end

  def handle_async(:quote, {:exit, _}, s),
    do: {:noreply, assign(s, quote: nil, refusal: :chain_unavailable)}

  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &step_reverted/2)}

  def handle_async(:balance, {:ok, {key, bal}}, s) do
    if key == s.assigns.balance_for,
      do: send(self(), {:covered_call_wallet, s.assigns.symbol, bal})

    {:noreply, s}
  end

  def handle_async(:balance, {:exit, _}, s), do: {:noreply, s}

  defp sync(s) do
    sig = OnchainSteps.signer(s)
    s = OnchainSteps.reviewed_for_signer(s, sig, &OnchainSteps.close_review/1)

    case {sig, request(s.assigns)} do
      {sig, {:ok, req}} when is_binary(sig) ->
        a = Map.take(s.assigns, [:symbol, :kind, :current_human_id])

        s
        |> assign(refusal: nil)
        |> start_async(:quote, fn -> {req, sig, prepare(a, req, sig)} end)

      {_, req} ->
        assign(s, quote: nil, refusal: if(match?({:error, _}, req), do: elem(req, 1)))
    end
    |> OnchainSteps.assign_mismatch()
    |> read_balance()
  end

  defp read_balance(%{assigns: %{kind: k} = a} = s) when k in @tickets do
    w = OnchainSteps.linked_wallet(a)
    key = {w, a.balance_reads}

    if key == a.balance_for,
      do: s,
      else:
        s
        |> assign(balance_for: key)
        |> cancel_async(:balance)
        |> start_async(:balance, fn -> {key, balance(a.symbol, a.current_human_id, w)} end)
  end

  defp read_balance(s), do: s
  defp balance(_, _, nil), do: nil

  defp balance(sym, id, w) do
    case CoveredCalls.read_covered_call_positions(sym, %{wallet: w},
           actor: %Human{human_account_id: id}
         ) do
      {:ok, pos} -> %{balance: pos.balance, exercise_by: exercise_by(pos)}
      _ -> nil
    end
  end

  defp exercise_by(%{holdings: hs, now: now}) do
    for(
      %{listing: %{expiry: e}, held: h} <- hs,
      h > 0,
      c = e + Terms.exercise_window(),
      now < c and e - now <= @soon,
      do: c
    )
    |> Enum.min(fn -> nil end)
  end

  defp reviewed(s) do
    case {OnchainSteps.signer(s), request(s.assigns)} do
      {nil, _} ->
        assign(s,
          notice: OnchainSteps.no_signer(s.assigns, "Sign in to use your wallet here.", "Base")
        )

      {_, {:error, :invalid_amount}} ->
        assign(s, notice: unreadable(s.assigns.kind))

      {sig, {:ok, req}} ->
        open_review(s, sig, req)
    end
  end

  defp open_review(s, sig, req) do
    case prepare(s.assigns, req, sig) do
      {:ok, %{blocked: b} = p} when b in [nil, :approve_first] ->
        OnchainSteps.start_review(s, sig, p, quote: {req, sig, p})

      {:ok, p} ->
        assign(s, quote: {req, sig, p}, notice: blocked_words(p.blocked, s.assigns) <> ".")

      {:error, r} ->
        assign(s, notice: refusal_words(r) || unreadable(s.assigns.kind))
    end
  end

  defp unreadable(k) when k in [:list, :bid],
    do: "Enter an amount above zero and prices to the cent, with a dot for decimals (1.50)."

  defp unreadable(_), do: "Enter an amount above zero, with a dot for decimals (1.5)."

  defp confirmed(s, %{review: %{id: id, signer: sig}, name: n}) do
    Book.expire(s.assigns.symbol)
    s = update(s, :balance_reads, &(&1 + 1))

    send(
      self(),
      {:covered_calls_changed, s.assigns.symbol,
       %{
         listing_id: s.assigns.listing[:id],
         seller: s.assigns.listing[:seller],
         bid_id: s.assigns.bid[:id],
         bidder: s.assigns.bid[:bidder],
         wallet: sig
       }}
    )

    s |> OnchainSteps.land_step(id, n, &steps/1, &finished/1) |> sync()
  end

  defp step_reverted(s, e) do
    note = reverted_copy(s.assigns.kind)

    OnchainSteps.rebuild_reverted(
      s,
      e,
      note,
      &(&1 |> OnchainSteps.close_review() |> reviewed() |> OnchainSteps.rebuilt(note))
    )
  end

  defp finished(%{assigns: %{kind: k, reviewed: p}} = s) do
    send(self(), {:covered_call_done, %{kind: k, lines: done_lines(k, p.facts, s.assigns)}})
    OnchainSteps.close_review(s, cleared(k, s.assigns))
  end

  defp prepare(a, req, sig) do
    case CoveredCalls.prepare_covered_call_steps(a.symbol, a.kind, Map.put(req, :signer, sig),
           actor: %Human{human_account_id: a.current_human_id}
         ) do
      {:ok, p} -> {:ok, p}
      {:error, err} -> {:error, CoveredCalls.reason(err)}
    end
  end

  defp take_account(s, acct), do: OnchainSteps.take_account(s, acct, &sync/1)
  defp request(%{kind: k, order: nil}) when k in @tickets, do: {:error, :invalid_amount}
  defp request(%{kind: k, order: o}) when k in @tickets, do: {:ok, o}

  defp request(%{kind: k, inputs: i, unit: u} = a) when k in @typed do
    case F.parse_tokens(i["amount"], u) do
      nil -> {:error, :invalid_amount}
      amt -> {:ok, Map.put(subject(a), :amount, amt)}
    end
  end

  defp request(a), do: {:ok, subject(a)}
  defp subject(%{bid: nil, listing: l}), do: %{listing_id: l.id}
  defp subject(%{bid: b}), do: %{bid_id: b.id}

  defp defaults(%{kind: :exercise, listing: l, unit: u, holding: h}),
    do: %{"amount" => F.tokens(h || l.filled, u)}

  defp defaults(_), do: %{}
  defp cleared(k, _) when k in @tickets, do: []
  defp cleared(_, a), do: [inputs: defaults(a), typed: false]

  @impl true
  def render(assigns) do
    prep = OnchainSteps.current_quote(assigns, request(assigns))
    steps = steps(assigns)

    assigns =
      assign(assigns,
        prepared: prep,
        blocked: prep && blocked_words(prep.blocked, assigns),
        refused: refusal_words(assigns.refusal),
        steps: steps,
        next_step: if(assigns.review, do: OnchainSteps.next_step(steps))
      )

    ~H"""
    <section id={@id} class="covered-call-panel" phx-hook="OnchainSteps" data-refresh-funds>
      <div
        id={"#{@id}-buttons"}
        class="token-swap__stack"
        phx-hook="SiteButtons"
        phx-mounted={JS.ignore_attributes("data-input")}
      >
        <div class="covered-call-panel__body" inert={!is_nil(@review)}>
          <form
            :if={@kind in [:exercise, :raise_bid]}
            id={"#{@id}-form"}
            class="covered-call-panel__form"
            phx-change="change"
            phx-submit="review"
            phx-target={@myself}
          >
            <div class="rg-field">
              <label for={"#{@id}-amount"}>Amount</label>
              <span class="covered-call-panel__input">
                <input
                  id={"#{@id}-amount"}
                  name="amount"
                  type="text"
                  value={@inputs["amount"]}
                  inputmode="decimal"
                  autocomplete="off"
                  spellcheck="false"
                  placeholder="0"
                />
                <span aria-hidden="true">{@symbol}</span>
              </span>
            </div>
            <.action {action_assigns(assigns)} type="submit" />
          </form>
          <.action :if={@kind not in [:exercise, :raise_bid]} {action_assigns(assigns)} type="button" />
        </div>

        <StakeComponent.stake_review {OnchainSteps.review_assigns(assigns, title: @reviewed && title(@kind), facts: review_facts(assigns))} />
      </div>

      <SwapForm.lost_note class="covered-call-panel__problem" />
    </section>
    """
  end

  defp review_facts(%{reviewed: nil}), do: []

  defp review_facts(%{id: id, kind: k, reviewed: r} = a),
    do: [
      ["Stock", review_stock(%{id: "#{id}-review-stock", stock: r.market})] | facts(k, r.facts, a)
    ]

  defp action_assigns(a),
    do:
      Map.take(
        a,
        ~w(id variant kind symbol unit prepared blocked refused notice review linked mismatch myself)a
      )

  defp action(assigns) do
    ~H"""
    <dl
      :if={@prepared && @kind in [:exercise, :claim, :collect_strike, :cancel]}
      class="covered-call-panel__facts"
    >
      <div :for={[label, value] <- facts(@kind, @prepared.facts, assigns)}>
        <dt>{label}</dt><dd>{value}</dd>
      </div>
    </dl>
    <p :if={@refused} class="covered-call-panel__problem" role="alert">{@refused}</p>
    <SwapForm.glint_button
      :if={@linked != nil}
      id={"#{@id}-review"}
      type={@type}
      variant={@variant}
      phx-click={@type == "button" && "review"}
      phx-target={@type == "button" && @myself}
      disabled={@blocked != nil}
      aria-describedby={@blocked && "#{@id}-why"}
    >{action_label(@kind, @symbol)}</SwapForm.glint_button>
    <SwapForm.sign_in_button :if={@linked == nil} />
    <p :if={@blocked || reason_line?(@kind)} id={"#{@id}-why"} class="covered-call-panel__reason">
      {@blocked}
    </p>
    <p class="onchain-note" role="status" hidden={!@mismatch}>{@mismatch}</p>
    <SwapForm.refusal_line id={"#{@id}-notice"} text={@notice && is_nil(@review) && @notice} />
    """
  end

  attr :id, :string, required: true
  attr :done, :map, required: true
  attr :dismiss, :string, required: true
  attr :target, :any, default: nil
  attr :portfolio, :boolean, default: true

  def toast(assigns) do
    ~H"""
    <SwapForm.toast id={@id} title={done_title(@done.kind)} dismiss_event={@dismiss} target={@target}>
      <p :for={line <- @done.lines}>{line}</p>
      <AutolaunchHelpers.portfolio_link :if={@portfolio} />
    </SwapForm.toast>
    """
  end

  attr :id, :string, required: true
  attr :at, :integer, required: true

  def local_time(assigns) do
    ~H"""
    <time
      id={@id}
      class="covered-calls__local"
      datetime={F.iso(@at)}
      phx-hook="AutolaunchLocalTime"
      phx-mounted={JS.ignore_attributes(["data-local"])}
    >{F.expiry(@at)}</time><small class="covered-calls__utc">{F.utc_time(@at)}</small>
    """
  end

  attr :id, :string, required: true
  attr :market, :map, required: true

  def stock(assigns) do
    assigns = assign(assigns, stock: Deployment.identity(assigns.market))

    ~H"""
    <p class="covered-calls__stock">
      {@stock.symbol} · {@stock.issuer} tokenized stock · {@stock.chain} ·
      <P.address id={@id} address={@stock.stock} />
    </p>
    """
  end

  defp review_stock(assigns),
    do:
      ~H"{@stock.symbol}, {@stock.issuer}, {@stock.chain}, <P.address id={@id} address={@stock.stock} />"

  defp facts(:list, f, %{unit: u, symbol: s}) do
    prem = F.total(f.amount, f.premium_per_token, u)
    fee = Terms.fee(prem)

    [
      ["Calls", "#{F.tokens(f.amount, u)} #{s}"],
      ["Strike", "#{F.unit_price(f.strike_per_token)} per #{s}"],
      ["Opens", F.expiry(f.expiry)],
      ["Closes", F.window_closes(f.expiry)],
      ["Premium", "#{F.usd(prem)} if all sell"],
      ["Fee", F.usd(fee)],
      ["You receive", "#{F.usd(prem - fee)} if all sell, paid as each buyer buys"],
      ["If exercised", F.usd(F.total(f.amount, f.strike_per_token, u))],
      ["Locked", "Once sold, until #{F.window_closes(f.expiry)}"]
    ]
  end

  defp facts(:fill, f, %{unit: u, symbol: s, listing: l}) do
    [
      ["Calls", "#{F.tokens(f.amount, u)} #{s}"],
      ["You pay", F.usd_due(f.premium)],
      ["Fee", "None on top"],
      ["To exercise", F.usd_due(f.strike)],
      ["Break-even", "#{F.usd_due(l.strike_per_token + l.premium_per_token)} per #{s}"],
      ["Opens", F.expiry(f.expiry)],
      ["Closes", F.window_closes(f.expiry)]
    ]
  end

  defp facts(:exercise, f, %{unit: u, symbol: s}),
    do: [
      ["You pay", F.usd_due(f.strike)],
      ["To collect", "#{F.tokens(f.amount, u)} #{s}"],
      ["Window closes", F.window_closes(f.expiry)]
    ]

  defp facts(:bid, f, %{unit: u, symbol: s}) do
    [
      ["Calls", "#{F.tokens(f.amount, u)} #{s}"],
      ["Strike", "#{F.unit_price(f.strike_per_token)} per #{s}"],
      ["Premium", "#{F.unit_price(f.premium_per_token)} per #{s}"],
      ["You pay", "#{F.usd_due(f.escrow)}, held until a seller sells to you"],
      ["Fills", "Not guaranteed"],
      ["To exercise", F.usd_due(F.total(f.amount, f.strike_per_token, u))],
      ["Break-even", "#{F.usd_due(f.strike_per_token + f.premium_per_token)} per #{s}"],
      ["Opens", F.expiry(f.expiry)],
      ["Closes", F.window_closes(f.expiry)]
    ]
  end

  defp facts(:sell_to_bid, f, %{unit: u, symbol: s}) do
    [
      ["Calls", "#{F.tokens(f.amount, u)} #{s}"],
      ["Premium", F.usd(f.premium)],
      ["Fee", F.usd(f.fee)],
      ["You receive", "#{F.usd(f.receive)}, paid now"],
      ["If exercised", F.usd(f.strike)],
      ["Opens", F.expiry(f.expiry)],
      ["Closes", F.window_closes(f.expiry)],
      ["Locked", "Once sold, until #{F.window_closes(f.expiry)}"]
    ]
  end

  defp facts(:raise_bid, f, %{unit: u, symbol: s}),
    do: [["More calls", "#{F.tokens(f.amount, u)} #{s}"], ["You pay", F.usd_due(f.escrow)]]

  defp facts(:cancel_bid, f, %{unit: u, symbol: s}),
    do: [["Unsold", "#{F.tokens(f.unsold, u)} #{s}"], ["Freed", F.usd(f.released)]]

  defp facts(:refund_bid, f, _), do: [["You receive", F.usd(f.amount)]]
  defp facts(k, %{amount: 0}, _) when k in [:claim, :collect_strike], do: []
  defp facts(:cancel, %{unsold: 0}, _), do: []

  defp facts(:claim, f, %{unit: u, symbol: s}),
    do: [["You receive", "#{F.tokens(f.amount, u)} #{s}"]]

  defp facts(:collect_strike, f, _), do: [["You receive", F.usd(f.amount)]]
  defp facts(:cancel, f, %{unit: u, symbol: s}), do: [["Unsold", "#{F.tokens(f.unsold, u)} #{s}"]]

  defp done_lines(k, f, %{unit: u, symbol: s}) when k in [:list, :bid],
    do: [
      "#{F.tokens(f.amount, u)} #{s} at #{F.unit_price(f.strike_per_token)}, #{F.window(f.expiry)}"
    ]

  defp done_lines(:fill, f, %{unit: u, symbol: s}),
    do: ["Calls on #{F.tokens(f.amount, u)} #{s} for #{F.usd_due(f.premium)}"]

  defp done_lines(:exercise, f, %{unit: u, symbol: s}),
    do: ["#{F.tokens(f.amount, u)} #{s} for #{F.usd_due(f.strike)}, ready to collect"]

  defp done_lines(:claim, f, %{unit: u, symbol: s}), do: ["#{F.tokens(f.amount, u)} #{s}"]
  defp done_lines(k, f, _) when k in [:collect_strike, :refund_bid], do: [F.usd(f.amount)]

  defp done_lines(:cancel, f, %{unit: u, symbol: s}),
    do: ["#{F.tokens(f.unsold, u)} #{s} unsold, ready to collect"]

  defp done_lines(:sell_to_bid, f, %{unit: u, symbol: s}),
    do: ["Calls on #{F.tokens(f.amount, u)} #{s} for #{F.usd(f.receive)}"]

  defp done_lines(:raise_bid, f, %{unit: u, symbol: s}),
    do: ["#{F.tokens(f.amount, u)} #{s} more for #{F.usd_due(f.escrow)}"]

  defp done_lines(:cancel_bid, f, _), do: ["#{F.usd(f.released)} ready to refund"]

  defp steps(a), do: OnchainSteps.tracked_steps(a, @approvals, &step_label(&1, a))
  defp reason_line?(k), do: k in @tickets or k in @typed
  defp action_label(:claim, s), do: "Collect #{s}"
  defp action_label(k, _), do: Map.fetch!(@action_labels, k)
  defp step_label("stock_approval", %{symbol: s}), do: "Approve #{s}"
  defp step_label(n, _), do: Map.fetch!(@step_labels, n)
  defp done_title(k), do: Map.fetch!(@done_titles, k)
  defp title(k), do: Map.fetch!(@titles, k)

  defp reverted_copy(:fill),
    do: "The purchase did not go through and nothing moved. Someone may have bought these first."

  defp reverted_copy(:sell_to_bid),
    do:
      "The sale did not go through and nothing moved. Someone may have sold into this bid first."

  defp reverted_copy(_), do: "That did not go through and nothing moved."
  defp blocked_words(b, _) when b in [nil, :approve_first], do: nil
  defp blocked_words(:not_enough_stock, %{symbol: s}), do: "Not enough #{s} in this wallet"
  defp blocked_words(:exercise_not_open, %{listing: l}), do: "Opens #{F.expiry(l.expiry)}"

  defp blocked_words(:below_minimum_sale, %{bid: b, unit: u, symbol: s}),
    do: "Minimum sale #{F.tokens(Terms.least_sale(b), u)} #{s}"

  defp blocked_words(r, _), do: Map.fetch!(@blocked_copy, r)
  defp refusal_words(r) when r in [nil, :invalid_amount], do: nil

  defp refusal_words(r),
    do: Map.get(@refusal_copy, r, "We couldn't reach Base just now. Try again in a moment.")
end
