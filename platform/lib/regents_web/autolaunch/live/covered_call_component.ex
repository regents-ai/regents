defmodule RegentsWeb.Autolaunch.CoveredCallComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Phoenix.LiveView.JS
  alias Regent.Primitives, as: P
  alias RegentChain.Review
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.CoveredCalls
  alias Regents.Autolaunch.CoveredCalls.{Book, Deployment, Terms}
  alias RegentsWeb.Autolaunch.Components.{PortfolioLink, SwapForm}
  alias RegentsWeb.Autolaunch.CoveredCallsFormat, as: F
  alias RegentsWeb.Autolaunch.{OnchainSteps, StakeComponent}
  alias RegentsWeb.Live.Session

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
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(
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
     )}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(assigns, socket) do
    socket = assign(socket, assigns)

    socket =
      if socket.assigns.typed, do: socket, else: assign(socket, inputs: defaults(socket.assigns))

    {:ok, socket |> OnchainSteps.adopt() |> sync()}
  end

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do: {:noreply, socket |> OnchainSteps.take_active(params) |> sync()}

  def handle_event("refresh_funds", _params, socket),
    do: {:noreply, socket |> update(:balance_reads, &(&1 + 1)) |> sync()}

  def handle_event("change", params, socket),
    do:
      {:noreply,
       socket |> assign(inputs: Map.take(params, ["amount"]), typed: true, notice: nil) |> sync()}

  def handle_event("review", params, socket) do
    socket =
      if socket.assigns.kind in @typed and is_map_key(params, "amount"),
        do: assign(socket, inputs: Map.take(params, ["amount"]), typed: true),
        else: socket

    {:noreply, reviewed(socket)}
  end

  def handle_event("step_sent", params, socket),
    do: {:noreply, socket |> OnchainSteps.sent(params) |> assign(notice: nil)}

  def handle_event("step_failed", params, socket),
    do: {:noreply, OnchainSteps.failed(socket, params, :covered_calls, "Base")}

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  def handle_event("close_review", _params, socket),
    do: {:noreply, socket |> assign(notice: nil) |> closed()}

  @impl true
  def handle_async(:quote, {:ok, {request, signer, result}}, socket) do
    if {:ok, request} == request(socket.assigns) and signer == signer(socket) do
      case result do
        {:ok, prepared} ->
          {:noreply, assign(socket, quote: {request, signer, prepared}, refusal: nil)}

        {:error, reason} ->
          {:noreply, assign(socket, quote: nil, refusal: reason)}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_async(:quote, {:exit, _reason}, socket),
    do: {:noreply, assign(socket, quote: nil, refusal: :chain_unavailable)}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  def handle_async(:balance, {:ok, {key, balance}}, socket) do
    if key == socket.assigns.balance_for,
      do: send(self(), {:covered_call_wallet, socket.assigns.symbol, balance})

    {:noreply, socket}
  end

  def handle_async(:balance, {:exit, _reason}, socket), do: {:noreply, socket}

  defp sync(socket) do
    signer = signer(socket)
    socket = OnchainSteps.reviewed_for_signer(socket, signer, &closed/1)

    case {signer, request(socket.assigns)} do
      {signer, {:ok, request}} when is_binary(signer) ->
        assigns = Map.take(socket.assigns, [:symbol, :kind, :current_human_id])

        socket
        |> assign(refusal: nil)
        |> start_async(:quote, fn -> {request, signer, prepare(assigns, request, signer)} end)

      {_signer, request} ->
        refusal = if match?({:error, _}, request), do: elem(request, 1)
        assign(socket, quote: nil, refusal: refusal)
    end
    |> assign(mismatch: OnchainSteps.mismatch_note(socket.assigns.linked, socket.assigns.active))
    |> read_balance()
  end

  defp read_balance(%{assigns: %{kind: kind} = assigns} = socket) when kind in @tickets do
    wallet =
      if is_list(assigns.linked),
        do: OnchainSteps.shown_wallet(assigns.linked, assigns.signed_in, assigns.active)

    key = {wallet, assigns.balance_reads}
    %{symbol: symbol, current_human_id: id} = assigns

    if key == assigns.balance_for do
      socket
    else
      socket
      |> assign(balance_for: key)
      |> cancel_async(:balance)
      |> start_async(:balance, fn -> {key, balance(symbol, id, wallet)} end)
    end
  end

  defp read_balance(socket), do: socket

  defp balance(_symbol, _id, nil), do: nil

  defp balance(symbol, id, wallet) do
    case CoveredCalls.read_covered_call_positions(symbol, %{wallet: wallet},
           actor: %Human{human_account_id: id}
         ) do
      {:ok, positions} -> %{balance: positions.balance, exercise_by: exercise_by(positions)}
      {:error, _error} -> nil
    end
  end

  defp exercise_by(%{holdings: holdings, now: now}) do
    for(
      %{listing: %{expiry: expiry}, held: held} <- holdings,
      held > 0,
      closes = expiry + Terms.exercise_window(),
      now < closes and expiry - now <= @soon,
      do: closes
    )
    |> Enum.min(fn -> nil end)
  end

  defp reviewed(socket) do
    case {signer(socket), request(socket.assigns)} do
      {nil, _request} ->
        assign(socket,
          notice:
            OnchainSteps.no_signer(socket.assigns, "Sign in to use your wallet here.", "Base")
        )

      {_signer, {:error, :invalid_amount}} ->
        assign(socket, notice: unreadable(socket.assigns.kind))

      {signer, {:ok, request}} ->
        open_review(socket, signer, request)
    end
  end

  defp open_review(socket, signer, request) do
    case prepare(socket.assigns, request, signer) do
      {:ok, %{blocked: blocked} = prepared} when blocked in [nil, :approve_first] ->
        openings = socket.assigns.openings + 1

        review =
          Review.new(socket.assigns.id, signer, prepared.chain, prepared.steps, %{
            "opening" => Integer.to_string(openings)
          })

        socket
        |> assign(reviewed: prepared, landed: MapSet.new(), openings: openings)
        |> assign(notice: nil, press_note: nil, quote: {request, signer, prepared})
        |> OnchainSteps.put_review(review)

      {:ok, prepared} ->
        socket
        |> assign(quote: {request, signer, prepared})
        |> assign(notice: blocked_words(prepared.blocked, socket.assigns) <> ".")

      {:error, reason} ->
        assign(socket, notice: refusal_words(reason) || unreadable(socket.assigns.kind))
    end
  end

  defp unreadable(kind) when kind in [:list, :bid],
    do: "Enter an amount above zero and prices to the cent, with a dot for decimals (1.50)."

  defp unreadable(_kind), do: "Enter an amount above zero, with a dot for decimals (1.5)."

  defp confirmed(socket, %{review: %{id: id, signer: signer}, name: name}) do
    Book.expire(socket.assigns.symbol)
    socket = update(socket, :balance_reads, &(&1 + 1))

    send(
      self(),
      {:covered_calls_changed, socket.assigns.symbol,
       %{
         listing_id: socket.assigns.listing[:id],
         seller: socket.assigns.listing[:seller],
         bid_id: socket.assigns.bid[:id],
         bidder: socket.assigns.bid[:bidder],
         wallet: signer
       }}
    )

    case socket.assigns.review do
      %{id: ^id} ->
        socket = assign(socket, landed: MapSet.put(socket.assigns.landed, name))

        if Enum.all?(steps(socket.assigns), &(&1.state == :done)),
          do: finished(socket),
          else: socket

      _other_review ->
        socket
    end
    |> sync()
  end

  defp step_reverted(socket, entry) do
    note = reverted_copy(socket.assigns.kind)

    OnchainSteps.rebuild_reverted(socket, entry, note, fn socket ->
      socket |> closed() |> reviewed() |> OnchainSteps.rebuilt(note)
    end)
  end

  defp finished(socket) do
    %{kind: kind, reviewed: prepared} = socket.assigns

    send(
      self(),
      {:covered_call_done, %{kind: kind, lines: done_lines(kind, prepared.facts, socket.assigns)}}
    )

    socket |> assign(cleared(kind, socket.assigns)) |> closed()
  end

  defp closed(socket),
    do:
      socket
      |> assign(reviewed: nil, landed: MapSet.new(), press_note: nil)
      |> OnchainSteps.put_review(nil)

  defp prepare(assigns, request, signer) do
    actor = %Human{human_account_id: assigns.current_human_id}

    case CoveredCalls.prepare_covered_call_steps(
           assigns.symbol,
           assigns.kind,
           Map.put(request, :signer, signer), actor: actor) do
      {:ok, prepared} -> {:ok, prepared}
      {:error, error} -> {:error, CoveredCalls.reason(error)}
    end
  end

  defp signer(socket), do: OnchainSteps.signer(socket.assigns.linked, socket.assigns.active)
  defp take_account(socket, account), do: OnchainSteps.take_account(socket, account, &sync/1)

  defp request(%{kind: kind, order: nil}) when kind in @tickets, do: {:error, :invalid_amount}
  defp request(%{kind: kind, order: order}) when kind in @tickets, do: {:ok, order}

  defp request(%{kind: kind, inputs: inputs, unit: unit} = assigns) when kind in @typed do
    case F.parse_tokens(inputs["amount"], unit) do
      nil -> {:error, :invalid_amount}
      amount -> {:ok, Map.put(subject(assigns), :amount, amount)}
    end
  end

  defp request(assigns), do: {:ok, subject(assigns)}

  defp subject(%{bid: nil, listing: listing}), do: %{listing_id: listing.id}
  defp subject(%{bid: bid}), do: %{bid_id: bid.id}

  defp defaults(%{kind: :exercise, listing: listing, unit: unit, holding: held}),
    do: %{"amount" => F.tokens(held || listing.filled, unit)}

  defp defaults(_assigns), do: %{}

  defp cleared(kind, _assigns) when kind in @tickets, do: []
  defp cleared(_kind, assigns), do: [inputs: defaults(assigns), typed: false]

  defp current(%{quote: {request, signer, prepared}} = assigns) do
    if {:ok, request} == request(assigns) and
         signer == OnchainSteps.signer(assigns.linked, assigns.active), do: prepared
  end

  defp current(_assigns), do: nil

  @impl true
  def render(assigns) do
    prepared = current(assigns)
    steps = steps(assigns)

    assigns =
      assign(assigns,
        prepared: prepared,
        blocked: prepared && blocked_words(prepared.blocked, assigns),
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

        <StakeComponent.stake_review
          id={"#{@id}-review-panel"}
          open={!!@review}
          title={@reviewed && title(@kind)}
          facts={
            (@reviewed &&
               [
                 ["Stock", review_stock(%{id: "#{@id}-review-stock", stock: @reviewed.market})]
                 | facts(@kind, @reviewed.facts, assigns)
               ]) || []
          }
          steps={@steps}
          next_step={@next_step}
          notice={@press_note}
          target={@myself}
          signer={@review && @review.signer}
          chain_name={@review && @review.chain.name}
          mismatch={@mismatch}
        />
      </div>

      <p class="covered-call-panel__problem" role="status" data-onchain-lost>
        <span>Connection lost. Nothing was sent.</span>
      </p>
    </section>
    """
  end

  defp action_assigns(assigns) do
    Map.take(assigns, [
      :id,
      :variant,
      :kind,
      :symbol,
      :unit,
      :prepared,
      :blocked,
      :refused,
      :notice,
      :review,
      :linked,
      :mismatch,
      :myself
    ])
  end

  attr :id, :string, required: true
  attr :type, :string, required: true
  attr :kind, :atom, required: true
  attr :symbol, :string, required: true
  attr :unit, :integer, required: true
  attr :prepared, :map, default: nil
  attr :blocked, :string, default: nil
  attr :refused, :string, default: nil
  attr :notice, :string, default: nil
  attr :review, :map, default: nil
  attr :linked, :any, required: true
  attr :mismatch, :any, default: nil
  attr :variant, :string, default: "primary"
  attr :myself, :any, required: true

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
    <P.button
      :if={@linked != nil}
      id={"#{@id}-review"}
      type={@type}
      variant={@variant}
      class="token-swap__submit"
      phx-click={@type == "button" && "review"}
      phx-target={@type == "button" && @myself}
      disabled={@blocked != nil}
      aria-describedby={@blocked && "#{@id}-why"}
      data-press="motion"
      phx-mounted={JS.ignore_attributes("style")}
    >
      <span class="site-glint" aria-hidden="true"></span>{action_label(@kind, @symbol)}
    </P.button>
    <P.button
      :if={@linked == nil}
      type="button"
      class="token-swap__submit"
      data-account-target="sign-in"
    >Sign in</P.button>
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
      <PortfolioLink.portfolio_link :if={@portfolio} />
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

  defp review_stock(assigns) do
    ~H"""
    {@stock.symbol}, {@stock.issuer}, {@stock.chain}, <P.address id={@id} address={@stock.stock} />
    """
  end

  defp facts(:list, f, %{unit: u, symbol: s}) do
    premium = F.total(f.amount, f.premium_per_token, u)
    fee = Terms.fee(premium)

    [
      ["Calls", "#{F.tokens(f.amount, u)} #{s}"],
      ["Strike", "#{F.unit_price(f.strike_per_token)} per #{s}"],
      ["Opens", F.expiry(f.expiry)],
      ["Closes", F.window_closes(f.expiry)],
      ["Premium", "#{F.usd(premium)} if all sell"],
      ["Fee", F.usd(fee)],
      ["You receive", "#{F.usd(premium - fee)} if all sell, paid as each buyer buys"],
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

  defp facts(:refund_bid, f, _a), do: [["You receive", F.usd(f.amount)]]
  defp facts(kind, %{amount: 0}, _a) when kind in [:claim, :collect_strike], do: []
  defp facts(:cancel, %{unsold: 0}, _a), do: []

  defp facts(:claim, f, %{unit: u, symbol: s}),
    do: [["You receive", "#{F.tokens(f.amount, u)} #{s}"]]

  defp facts(:collect_strike, f, _a), do: [["You receive", F.usd(f.amount)]]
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
  defp done_lines(k, f, _a) when k in [:collect_strike, :refund_bid], do: [F.usd(f.amount)]

  defp done_lines(:cancel, f, %{unit: u, symbol: s}),
    do: ["#{F.tokens(f.unsold, u)} #{s} unsold, ready to collect"]

  defp done_lines(:sell_to_bid, f, %{unit: u, symbol: s}),
    do: ["Calls on #{F.tokens(f.amount, u)} #{s} for #{F.usd(f.receive)}"]

  defp done_lines(:raise_bid, f, %{unit: u, symbol: s}),
    do: ["#{F.tokens(f.amount, u)} #{s} more for #{F.usd_due(f.escrow)}"]

  defp done_lines(:cancel_bid, f, _a), do: ["#{F.usd(f.released)} ready to refund"]

  defp steps(assigns),
    do: OnchainSteps.tracked_steps(assigns, @approvals, &step_label(&1, assigns))

  defp reason_line?(kind), do: kind in @tickets or kind in @typed
  defp action_label(:claim, symbol), do: "Collect #{symbol}"
  defp action_label(kind, _symbol), do: Map.fetch!(@action_labels, kind)
  defp step_label("stock_approval", %{symbol: symbol}), do: "Approve #{symbol}"
  defp step_label(name, _assigns), do: Map.fetch!(@step_labels, name)
  defp title(kind), do: Map.fetch!(@titles, kind)
  defp done_title(kind), do: Map.fetch!(@done_titles, kind)

  defp reverted_copy(:fill),
    do: "The purchase did not go through and nothing moved. Someone may have bought these first."

  defp reverted_copy(:sell_to_bid),
    do:
      "The sale did not go through and nothing moved. Someone may have sold into this bid first."

  defp reverted_copy(_kind), do: "That did not go through and nothing moved."

  defp blocked_words(blocked, _a) when blocked in [nil, :approve_first], do: nil
  defp blocked_words(:not_enough_stock, %{symbol: s}), do: "Not enough #{s} in this wallet"
  defp blocked_words(:exercise_not_open, %{listing: l}), do: "Opens #{F.expiry(l.expiry)}"

  defp blocked_words(:below_minimum_sale, %{bid: b, unit: u, symbol: s}),
    do: "Minimum sale #{F.tokens(Terms.least_sale(b), u)} #{s}"

  defp blocked_words(reason, _a), do: Map.fetch!(@blocked_copy, reason)

  defp refusal_words(reason) when reason in [nil, :invalid_amount], do: nil

  defp refusal_words(reason),
    do: Map.get(@refusal_copy, reason, "We couldn't reach Base just now. Try again in a moment.")
end
