defmodule RegentsWeb.Autolaunch.CoveredCallsPortfolioComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  alias Phoenix.LiveView.AsyncResult
  alias Regent.Primitives, as: P
  alias RegentChain.Address
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.CoveredCalls
  alias Regents.Autolaunch.CoveredCalls.{Deployment, Terms}
  alias RegentsWeb.Autolaunch.CoveredCallComponent
  alias RegentsWeb.Autolaunch.CoveredCallsFormat, as: F

  @chain_unreadable [
    :chain_unavailable,
    :invalid_chain_response,
    :invalid_block_header,
    :wrong_chain
  ]
  @parts [:sold, :premium, :for_sale, :unsold, :locked, :exercised, :held, :lapsed, :to_collect]
  @after_expiry [:exercise, :closed]
  @no_holding %{held: 0, claimable: 0}
  @bid_statuses %{
    open: %{label: "Open", tone: "info"},
    sold: %{label: "Closed", tone: "neutral"},
    cancelled: %{label: "Stopped", tone: "neutral"},
    expired: %{label: "Expired", tone: "neutral"}
  }

  @impl true
  def mount(socket),
    do:
      {:ok,
       assign(socket,
         positions: AsyncResult.loading(),
         read_for: nil,
         done: nil,
         due: nil,
         unread: []
       )}

  @impl true
  def update(%{read: true, pressed: press}, socket),
    do: {:ok, if(mine?(socket.assigns.positions.result, press), do: read(socket), else: socket)}

  def update(%{read: true}, socket), do: {:ok, read(socket)}
  def update(%{done: done}, socket), do: {:ok, assign(socket, done: done)}

  def update(assigns, socket) do
    socket = assign(socket, assigns)

    if socket.assigns.read_for == socket.assigns.current_human_id,
      do: {:ok, socket},
      else: {:ok, socket |> assign(read_for: socket.assigns.current_human_id) |> read()}
  end

  @impl true
  def handle_event("dismiss_done", _params, socket), do: {:noreply, assign(socket, done: nil)}

  @impl true
  def handle_async(:positions, {:ok, markets}, socket) do
    before = Map.new(socket.assigns.positions.result || [])

    {kept, unread} =
      Enum.map_reduce(markets, [], fn
        {symbol, {:error, reason}} = failed, unread ->
          case {reason in @chain_unreadable, before[symbol]} do
            {true, {:ok, _} = last} -> {{symbol, last}, [symbol | unread]}
            _ -> {failed, unread}
          end

        read, unread ->
          {read, unread}
      end)

    {:noreply,
     socket
     |> assign(positions: AsyncResult.ok(socket.assigns.positions, kept), unread: unread)
     |> read_when_due(kept)}
  end

  def handle_async(:positions, {:exit, reason}, socket),
    do:
      {:noreply, assign(socket, positions: AsyncResult.failed(socket.assigns.positions, reason))}

  defp read(socket) do
    actor = %Human{human_account_id: socket.assigns.current_human_id}

    socket
    |> cancel_async(:positions)
    |> start_async(:positions, fn ->
      {:ok, %{markets: markets}} = Deployment.current()
      Enum.map(markets, &read_market(&1, actor))
    end)
  end

  defp mine?(nil, _press), do: true

  defp mine?(markets, press) do
    Enum.any?(markets, fn
      {_symbol, {:ok, p}} ->
        Enum.any?([press.wallet, press.seller, press.bidder], &Address.equal?(p.wallet, &1)) or
          press.listing_id in (Enum.map(p.sold, & &1.id) ++ Enum.map(p.holdings, & &1.listing_id)) or
          press.bid_id in Enum.map(p.bids, & &1.id)

      {_symbol, {:error, _}} ->
        true
    end)
  end

  defp changes(%{sold: sold, holdings: holdings, bids: bids}) do
    for(
      %{expiry: e} <- sold ++ Enum.map(holdings, & &1.listing),
      at <- [e, e + Terms.exercise_window()],
      do: at
    ) ++
      Enum.map(bids, & &1.expiry)
  end

  defp read_when_due(socket, markets) do
    if socket.assigns.due, do: Process.cancel_timer(socket.assigns.due)

    wait =
      markets
      |> Enum.flat_map(fn
        {_, {:ok, p}} -> List.wrap(Terms.next_wait(changes(p), p.now))
        {_, {:error, _}} -> []
      end)
      |> Enum.min(fn -> nil end)

    assign(socket,
      due: wait && Process.send_after(self(), :covered_calls_due, (wait + 5) * 1_000)
    )
  end

  defp read_market(market, actor) do
    case CoveredCalls.read_covered_call_positions(market.symbol, actor: actor) do
      {:ok, positions} -> {market.symbol, {:ok, positions}}
      {:error, error} -> {market.symbol, {:error, CoveredCalls.reason(error)}}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <section id={@id} class="portfolio__section" aria-labelledby={"#{@id}-title"}>
      <h2 id={"#{@id}-title"} class="portfolio__title">Covered calls</h2>
      <CoveredCallComponent.toast
        :if={@done}
        id={"#{@id}-done"}
        done={@done}
        dismiss="dismiss_done"
        target={@myself}
        portfolio={false}
      />
      <p :if={@positions.failed} class="portfolio__hint" role="alert">
        Your covered calls are unavailable right now.
      </p>
      <div :if={@positions.loading} class="market-list__scroll" aria-busy="true">
        <span class="loading-block"></span>
      </div>
      <.market
        :for={{symbol, read} <- @positions.result || []}
        id={@id}
        symbol={symbol}
        read={read}
        unread={symbol in @unread}
        myself={@myself}
        session_lease={@session_lease}
        current_human_id={@current_human_id}
      />
    </section>
    """
  end

  defp market(%{read: {:error, :wallet_required}} = assigns) do
    ~H"""
    <p class="portfolio__hint" role="alert">
      Your account has no wallet yet, so it has no {@symbol} covered calls.
    </p>
    """
  end

  defp market(%{read: {:error, _reason}} = assigns) do
    ~H"""
    <p class="portfolio__hint" role="alert">
      Your {@symbol} covered calls couldn't be read just now.
    </p>
    """
  end

  defp market(%{read: {:ok, positions}} = assigns) do
    holdings = Map.new(positions.holdings, &{&1.listing_id, &1})

    rows =
      (Enum.map(positions.sold, &{:sold, &1}) ++
         for(%{listing: l} <- positions.holdings, l.seller != positions.wallet, do: {:held, l}))
      |> Enum.map(fn {side, l} -> row(side, l, holdings[l.id], positions.unit, positions.now) end)
      |> Enum.concat(Enum.map(positions.bids, &bid_row(&1, positions.unit, positions.now)))
      |> Enum.sort_by(fn
        %{stage: :exercise, on: %{holding: h}, expiry: e} when is_integer(h) and h > 0 ->
          {0, e + Terms.exercise_window()}

        _ ->
          {1, 0}
      end)

    assigns =
      assign(assigns,
        rows: rows,
        market: positions.market,
        unit: positions.unit,
        now: positions.now,
        read_at: Calendar.strftime(positions.read_at, "%-d %b, %H:%M UTC")
      )

    ~H"""
    <p :if={@unread} class="portfolio__hint" role="alert">
      Your {@symbol} covered calls couldn't be read again just now; these are from {@read_at}.
    </p>
    <div :if={@rows != []} id={"#{@id}-#{@symbol}-identity"} class="covered-calls__identity">
      <CoveredCallComponent.stock id={"#{@id}-#{@symbol}-stock"} market={@market} />
      <p class="covered-calls__stock">
        Contract <P.address id={"#{@id}-#{@symbol}-contract"} address={@market.contract} />
      </p>
    </div>
    <div :if={@rows != []} class="market-list__scroll">
      <table class="market-list__table portfolio__table covered-calls__table">
        <caption class="visually-hidden">Your {@symbol} covered calls</caption>
        <thead>
          <tr>
            <th scope="col">Side</th><th scope="col">Strike</th><th scope="col">Exercise window</th><th scope="col">
              Status
            </th>
          </tr>
        </thead>
        <tbody :for={row <- @rows} id={"#{@id}-#{row.key}"}>
          <tr>
            <td data-label="Side">{row.side}</td>
            <td data-label="Strike">{F.usd(row.strike)}</td>
            <td :if={row.window == :ahead} data-label="Exercise window">
              <span class="covered-calls__window">
                <span>Opens
                <CoveredCallComponent.local_time
                  id={"#{@id}-#{row.key}-window-opens"}
                  at={row.expiry}
                /></span>
                <span>Closes
                <CoveredCallComponent.local_time
                  id={"#{@id}-#{row.key}-window-closes"}
                  at={row.expiry + Terms.exercise_window()}
                /></span>
              </span>
            </td>
            <td :if={row.window == :open} data-label="Exercise window">
              <span class="covered-calls__closes">
                <strong
                  id={"#{@id}-#{row.key}-closes"}
                  phx-hook="AutolaunchCountdown"
                  data-closes={row.expiry + Terms.exercise_window()}
                  data-now={@now}
                >
                  {F.closes_in(row.expiry + Terms.exercise_window() - @now)}
                </strong>
                <span><CoveredCallComponent.local_time
                  id={"#{@id}-#{row.key}-closes-at"}
                  at={row.expiry + Terms.exercise_window()}
                /></span>
              </span>
            </td>
            <td :if={row.window == :past} data-label="Exercise window">{F.window(row.expiry)}</td>
            <td data-label="Status">
              <P.status tone={row.status.tone}>{row.status.label}</P.status>
            </td>
          </tr>
          <tr :if={row.parts != []} class="portfolio__actions">
            <td colspan="4">
              <ul class="covered-calls__parts" aria-label="Parts">
                <li :for={part <- row.parts} id={"#{@id}-#{row.key}-#{part.name}"}>
                  <strong>{part.label}</strong>
                  <span>{figure(part.figure, @unit, @symbol)}</span>
                  <small :if={part[:note]}>{part.note}</small>
                  <.live_component
                    :if={part.step}
                    module={CoveredCallComponent}
                    id={"#{@id}-#{part.step}-#{row.id}"}
                    kind={part.step}
                    variant="secondary"
                    symbol={@symbol}
                    unit={@unit}
                    session_lease={@session_lease}
                    current_human_id={@current_human_id}
                    {row.on}
                  />
                </li>
              </ul>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <div :if={@rows == []} class="market-list__scroll market-list__empty">
      <h2>No calls</h2>
      <p>Calls you sell or buy on {@symbol} appear here.</p>
      <.link navigate={~p"/autolaunch/stock/covered-call"} class="rg-button rg-button--secondary">Trade calls</.link>
    </div>
    """
  end

  defp row(side, listing, holding, unit, now) do
    stage = Terms.stage(listing, now)

    %{
      key: "#{side}-#{listing.id}",
      id: listing.id,
      on: %{listing: listing, holding: holding && holding.held},
      side: if(side == :sold, do: "Seller", else: "Buyer"),
      strike: listing.strike_per_token,
      expiry: listing.expiry,
      stage: stage,
      window: window(listing.expiry, stage, now),
      status: status(side, stage),
      parts: parts(side, stage, listing, holding, unit)
    }
  end

  defp bid_row(bid, unit, now) do
    stage = Terms.bid_stage(bid, now)

    %{
      key: "bid-#{bid.id}",
      id: bid.id,
      on: %{bid: bid},
      side: "Bidder",
      strike: bid.strike_per_token,
      expiry: bid.expiry,
      stage: stage,
      window: window(bid.expiry, stage, now),
      status: Map.fetch!(@bid_statuses, stage),
      parts: bid_parts(bid, stage, unit)
    }
  end

  defp window(expiry, _stage, now) when now < expiry, do: :ahead
  defp window(_expiry, :exercise, _now), do: :open
  defp window(_expiry, _stage, _now), do: :past

  defp bid_parts(bid, stage, unit) do
    [
      bid.amount > 0 &&
        %{
          name: :sold,
          label: "Filled",
          figure: if(stage == :sold, do: bid.filled, else: {bid.filled, bid.amount}),
          step: if(stage == :open, do: :raise_bid)
        },
      stage == :open &&
        %{
          name: :escrow,
          label: "Unspent",
          figure: {:usd, Terms.escrow_left(bid, unit)},
          step: :cancel_bid
        },
      bid.refundable > 0 &&
        %{name: :refund, label: "Refund", figure: {:usd, bid.refundable}, step: :refund_bid}
    ]
    |> Enum.filter(& &1)
  end

  defp parts(side, stage, listing, holding, unit) do
    %{held: held, claimable: claimable} = holding || @no_holding

    facts = %{
      side: side,
      stage: stage,
      listing: listing,
      unit: unit,
      held: held,
      unsold:
        if(side == :sold and not listing.stock_returned, do: Terms.available(listing), else: 0),
      locked:
        if(side == :sold and stage != :closed and not listing.stock_returned,
          do: listing.filled - listing.exercised,
          else: 0
        ),
      to_collect: claimable
    }

    @parts |> Enum.map(&part(&1, facts)) |> Enum.reject(&is_nil/1)
  end

  defp part(:sold, %{side: :sold, listing: %{amount: a, filled: f}}) when a > 0,
    do: %{name: :sold, label: "Sold", figure: {f, a}, step: nil}

  defp part(:premium, %{side: :sold, listing: %{filled: f} = l, unit: u}) when f > 0 do
    p = Terms.usdc_for(f, l.premium_per_token, u)

    %{
      name: :premium,
      label: "Premium",
      figure: {:about_usd, p - Terms.fee(p)},
      note: "Paid to your wallet as buyers bought",
      step: nil
    }
  end

  defp part(:for_sale, %{unsold: u, stage: s}) when u > 0 and s not in @after_expiry,
    do: %{name: :for_sale, label: "For sale", figure: u, step: :cancel}

  defp part(:unsold, %{unsold: u, stage: :exercise}) when u > 0,
    do: %{name: :unsold, label: "Unsold", figure: u, step: :cancel}

  defp part(:locked, %{locked: l, listing: listing}) when l > 0,
    do: %{
      name: :locked,
      label: "Locked",
      figure: l,
      note: "Returns after #{F.window_closes(listing.expiry)} unless exercised",
      step: nil
    }

  defp part(:exercised, %{side: :sold, stage: s, listing: %{filled: f} = l})
       when s in @after_expiry and f > 0 do
    step = if s == :exercise or Terms.strike_due(l) > 0, do: :collect_strike
    %{name: :exercised, label: "Exercised", figure: {l.exercised, f}, step: step}
  end

  defp part(:held, %{held: h, stage: s}) when h > 0 and s != :closed,
    do: %{name: :held, label: "Held", figure: h, step: :exercise}

  defp part(:lapsed, %{held: h, stage: :closed}) when h > 0,
    do: %{name: :lapsed, label: "Lapsed", figure: h, step: nil}

  defp part(:to_collect, %{to_collect: c} = facts) when c > 0,
    do: %{name: :to_collect, label: "To collect", figure: c, note: returned(facts), step: :claim}

  defp part(_name, _facts), do: nil

  defp returned(%{
         side: :sold,
         stage: :closed,
         listing: %{stock_returned: false} = l,
         unsold: u,
         unit: unit
       }) do
    case [{u, "unsold"}, {l.filled - l.exercised, "not exercised"}]
         |> Enum.filter(fn {a, _} -> a > 0 end)
         |> Enum.map_join(", ", fn {a, w} -> "#{F.tokens(a, unit)} #{w}" end) do
      "" -> nil
      words -> words
    end
  end

  defp returned(_facts), do: nil

  defp figure({:usd, micro}, _u, _s), do: F.usd(micro)
  defp figure({:about_usd, micro}, _u, _s), do: "≈ " <> F.usd(micro)
  defp figure({part, whole}, u, s), do: "#{F.tokens(part, u)} of #{F.tokens(whole, u)} #{s}"
  defp figure(amount, u, s), do: "#{F.tokens(amount, u)} #{s}"

  defp status(:held, s) when s in [:open, :sold], do: %{label: "Held", tone: "info"}
  defp status(_side, :open), do: %{label: "Open", tone: "info"}
  defp status(_side, :sold), do: %{label: "Sold out", tone: "neutral"}
  defp status(_side, :stopped), do: %{label: "Stopped", tone: "neutral"}
  defp status(:held, :exercise), do: %{label: "Exercise", tone: "warning"}
  defp status(:sold, :exercise), do: %{label: "Window open", tone: "neutral"}
  defp status(_side, :closed), do: %{label: "Closed", tone: "neutral"}
end
