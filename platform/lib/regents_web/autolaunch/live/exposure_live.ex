defmodule RegentsWeb.Autolaunch.ExposureLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [
      current_human_id: 1,
      grouped_int: 1,
      pluralize: 3,
      safe_short_address: 1,
      valid_datetime: 1
    ]

  import RegentsWeb.Autolaunch.Components.PriceChart, only: [price_chart: 1]
  alias Phoenix.LiveView.{AsyncResult, JS}
  alias Regent.Primitives, as: P
  alias RegentChain.Address
  alias Regents.Autolaunch.Exposure
  alias Regents.Autolaunch.Exposure.{Chain, Deployment}
  alias RegentsWeb.Autolaunch.{BreakUiFixtures, ExposureComponent, ShareCard}
  alias RegentsWeb.Autolaunch.Components.SwapForm
  alias RegentsWeb.Autolaunch.ExposureFormat, as: F
  alias RegentsWeb.NotFoundError

  @max_inline_series 8
  @prints_page_size 25

  @legs %{"after-hours" => :overnight, "market-hours" => :session}
  @tabs %{"buy" => :buy, "sell" => :sell, "split" => :mint, "redeem" => :redeem}
  @tab_list [
    {:buy, "buy", "Buy"},
    {:sell, "sell", "Sell"},
    {:mint, "split", "Split"},
    {:redeem, "redeem", "Redeem"}
  ]
  @leg_list [
    {:overnight, "after-hours", "After-hours"},
    {:session, "market-hours", "Market-hours"}
  ]
  @stages %{pending: "Upcoming", active: "Live", ended: "Ended"}
  @end_reasons %{
    maturity: "term complete",
    overnight_depleted: "After-hours reached zero",
    session_depleted: "Market-hours reached zero",
    missing_print: "a price was not recorded in time"
  }

  def mount(params, _session, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params)

    if BreakUiFixtures.active?(break_mode) do
      {:ok,
       socket
       |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/stock/isolated-afters"))
       |> assign(
         share: nil,
         next_read: nil,
         done: nil,
         tab: nil,
         leg: nil,
         prints_limit: @prints_page_size,
         break_ui_mode: break_mode
       )
       |> assign(BreakUiFixtures.exposure(break_mode))}
    else
      mount_live_exposure(params, socket)
    end
  end

  defp mount_live_exposure(params, socket) do
    with true <- Deployment.enabled?(),
         {:ok, config} <- Deployment.current() do
      address = shown(params, config.series)
      share = if address && !connected?(socket), do: ShareCard.market_meta(:exposure, address)

      {:ok,
       socket
       |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/stock/isolated-afters"))
       |> assign(
         share: share,
         catalog: %{},
         next_read: nil,
         done: nil,
         all: config.series,
         address: nil,
         reading: AsyncResult.loading(),
         tab: nil,
         leg: nil,
         prints_limit: @prints_page_size,
         break_ui_mode: :demo
       )}
    else
      _ -> raise NotFoundError
    end
  end

  def handle_params(params, _uri, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params, socket.assigns)

    socket =
      assign(socket, tab: Map.get(@tabs, params["tab"]), leg: Map.get(@legs, params["leg"]))

    if BreakUiFixtures.active?(break_mode) do
      socket =
        if break_mode != socket.assigns[:break_ui_mode],
          do:
            socket
            |> assign(break_ui_mode: break_mode, prints_limit: @prints_page_size)
            |> assign(BreakUiFixtures.exposure(break_mode)),
          else: socket

      {:noreply, socket}
    else
      address = shown(params, socket.assigns.all)

      if address == socket.assigns.address,
        do: {:noreply, socket},
        else: {:noreply, follow(socket, address)}
    end
  end

  defp shown(%{"series" => addr}, all), do: Enum.find(all, &Address.equal?(&1, addr))
  defp shown(_, all), do: List.last(all)

  defp follow(socket, address) do
    if connected?(socket) do
      if socket.assigns.address,
        do: Phoenix.PubSub.unsubscribe(Regents.PubSub, "exposure:" <> socket.assigns.address)

      if address, do: Phoenix.PubSub.subscribe(Regents.PubSub, "exposure:" <> address)
    end

    socket
    |> cancel_due_read()
    |> assign(address: address, reading: AsyncResult.loading(), prints_limit: @prints_page_size)
    |> read_series()
  end

  def handle_event("refresh", _, socket) do
    if BreakUiFixtures.active?(socket.assigns[:break_ui_mode]),
      do: {:noreply, socket},
      else: {:noreply, read_series(socket)}
  end

  def handle_event("dismiss_done", _, socket), do: {:noreply, assign(socket, done: nil)}

  def handle_event("show_more_prints", _, socket) do
    limit = Map.get(socket.assigns, :prints_limit, @prints_page_size)
    {:noreply, assign(socket, :prints_limit, limit + @prints_page_size)}
  end

  def handle_event("tab", %{"tab" => tab}, %{assigns: %{address: addr}} = socket)
      when is_binary(addr) and is_map_key(@tabs, tab) do
    %{reading: r, leg: leg, all: all} = socket.assigns
    {:noreply, push_patch(socket, to: tab_path(r.result, Map.fetch!(@tabs, tab), leg, all))}
  end

  def handle_event(
        "leg",
        %{"leg" => leg},
        %{assigns: %{address: addr, reading: r, tab: tab, all: all}} = socket
      )
      when is_binary(addr) and is_map_key(@legs, leg),
      do:
        {:noreply,
         push_patch(socket, to: tab_path(r.result, tab || default_tab(r.result), @legs[leg], all))}

  def handle_info({:exposure_changed, addr}, socket) do
    Phoenix.PubSub.broadcast(Regents.PubSub, "exposure:" <> addr, :read_again)
    {:noreply, socket}
  end

  def handle_info(:read_again, socket), do: {:noreply, read_series(socket)}
  def handle_info({:exposure_done, done}, socket), do: {:noreply, assign(socket, done: done)}

  def handle_info({:timeout, ref, :read_when_due}, %{assigns: %{next_read: {ref, _}}} = socket),
    do: {:noreply, socket |> assign(next_read: nil) |> read_series()}

  def handle_info({:timeout, _, :read_when_due}, socket), do: {:noreply, socket}

  def handle_async(:series, {:ok, {addr, {:ok, s}}}, %{assigns: %{address: addr}} = socket),
    do:
      {:noreply,
       socket |> assign(reading: AsyncResult.ok(socket.assigns.reading, s)) |> read_when_due(s)}

  def handle_async(:series, {:ok, {addr, {:error, err}}}, %{assigns: %{address: addr}} = socket),
    do:
      {:noreply,
       assign(socket, reading: AsyncResult.failed(socket.assigns.reading, Exposure.reason(err)))}

  def handle_async(:series, {:ok, _}, socket), do: {:noreply, socket}

  def handle_async(:series, {:exit, _}, %{assigns: %{address: nil}} = socket),
    do: {:noreply, socket}

  def handle_async(:series, {:exit, reason}, socket),
    do: {:noreply, assign(socket, reading: AsyncResult.failed(socket.assigns.reading, reason))}

  def handle_async(:catalog, {:ok, {:ok, all}}, socket),
    do: {:noreply, assign(socket, catalog: Map.new(all, &{&1.address, name(&1)}))}

  def handle_async(:catalog, _, socket), do: {:noreply, socket}
  defp read_series(%{assigns: %{address: nil}} = s), do: s

  defp read_series(socket) do
    addr = socket.assigns.address
    socket = start_async(socket, :series, fn -> {addr, Exposure.exposure_series(addr)} end)

    if match?([_, _ | _], socket.assigns.all) and connected?(socket),
      do: start_async(socket, :catalog, fn -> Exposure.exposure_series_list() end),
      else: socket
  end

  defp read_when_due(socket, %{now: now, read_at: read_at} = s) do
    next = s |> due() |> Enum.filter(&(&1 > now)) |> Enum.min(fn -> nil end)

    case {next, socket.assigns.next_read} do
      {nil, _} ->
        cancel_due_read(socket)

      {at, {_, at}} ->
        socket

      {at, _} ->
        wait =
          max(
            1_000,
            DateTime.to_unix(read_at, :millisecond) + (at - now) * 1_000 + 2_000 -
              System.os_time(:millisecond)
          )

        socket
        |> cancel_due_read()
        |> assign(next_read: {:erlang.start_timer(wait, self(), :read_when_due), at})
    end
  end

  defp cancel_due_read(%{assigns: %{next_read: {ref, _}}} = s) do
    Process.cancel_timer(ref)
    assign(s, next_read: nil)
  end

  defp cancel_due_read(s), do: s
  defp due(%{status: :ended}), do: []
  defp due(%{next: %{recordable_at: r, deadline: d}, boundaries: bs}), do: [r, d + 1 | bs]

  def render(assigns) do
    series = assigns.reading.result
    ordered_series = Enum.reverse(assigns.all)
    {inline_series, overflow_series} = split_series_pills(ordered_series, assigns.address)
    prints_limit = Map.get(assigns, :prints_limit, @prints_page_size)

    assigns =
      assign(assigns,
        series: series,
        inline_series: inline_series,
        overflow_series: overflow_series,
        prints_limit: prints_limit,
        exp_comp: %{
          module: ExposureComponent,
          series: series,
          session_lease: assigns.session_lease,
          current_human_id: current_human_id(assigns.access_context)
        },
        active: assigns.tab || default_tab(series),
        leg: assigns.leg || default_leg(series),
        tab_list: @tab_list,
        leg_list: @leg_list
      )

    ~H"""
    <article class="exposure">
      <SwapForm.toast :if={@done} id="exposure-done" done={@done} portfolio />
      <header class="exposure__header">
        <div class="exposure__intro">
          <h1>Isolated Exposure to After-hours Stocks</h1>
          <p>
            Split a stock token into two for a fixed term. After-hours carries the stock's moves
            while the market is closed, from each close to the next open. Market-hours carries its
            moves while the market is open. While the series runs, one of each redeems for one
            stock token, within the issuer's controls described in the terms.
          </p>
          <p id="exposure-eligibility" class="exposure__muted">
            Available to eligible people outside the US.
          </p>
          <p id="exposure-version" class="exposure__muted">
            Version 1 was an experiment, and it worked. On Base, Amazon stock tokens were split
            into After-hours and Market-hours tokens, priced from Chainlink at the market close,
            and each was paired with USDC in its own Aerodrome pool. No further series will open
            on version 1. Version 2 of the contract is being built.
          </p>
        </div>
        <RegentsWeb.Autolaunch.Components.ShareDialog.share_market
          :if={@address}
          id="exposure-share"
          kind={:exposure}
          subject={@address}
          account_control={@account_control}
        />
        <P.last_read
          :if={@address}
          id="exposure-read"
          at={@series && valid_datetime(@series.read_at)}
          phx-click="refresh"
          label="Read the series again"
        />
      </header>
      <p :if={!@address} id="exposure-series-unavailable" class="exposure__muted" role="status">
        This series is unavailable.
        <.link :if={@all != []} patch={~p"/autolaunch/stock/isolated-afters"}>Open the latest series</.link>
      </p>
      <p :if={@address && @reading.failed} class="exposure__muted" role="alert">
        The series couldn't be read just now. Try again in a moment.
      </p>
      <div :if={@address && !@series && !@reading.failed} class="exposure__loading" aria-busy="true">
        <span class="loading-block"></span>
      </div>

      <%= if @series do %>
        <section
          id="exposure-act"
          class="exposure__section"
          aria-label="Trade"
          phx-hook="MotionTabs"
          data-active={@active}
          data-variant={RegentsWeb.Motion.standard("tabs")}
        >
          <div class="token-trade__tabs" role="tablist" aria-label="Trade">
            <RegentsWeb.Autolaunch.Components.AutolaunchHelpers.tab_ink
              id="exposure-act-ink"
              class="token-trade__ink"
            />
            <button
              :for={{t, v, l} <- @tab_list}
              type="button"
              role="tab"
              id={"exposure-act-tab-#{t}"}
              data-tab={t}
              aria-selected={to_string(t == @active)}
              aria-controls="exposure-act-panel"
              phx-click="tab"
              phx-value-tab={v}
            >{l}</button>
          </div>
          <div id="exposure-act-panel" role="tabpanel" aria-labelledby={"exposure-act-tab-#{@active}"}>
            <div :if={@active in [:buy, :sell]} class="exposure__panel">
              <div class="exposure__legs-pick" role="group" aria-label="Token">
                <button
                  :for={{lg, v, l} <- @leg_list}
                  type="button"
                  id={"exposure-leg-#{v}"}
                  class="exposure__pick"
                  aria-pressed={to_string(lg == @leg)}
                  phx-click="leg"
                  phx-value-leg={v}
                >{l}</button>
              </div>
              <p class="exposure__muted">{trade_note(@active, @leg, @series)}</p>
              <p :if={!liquid?(@series, @leg)} id="exposure-no-liquidity" class="exposure__opens">
                Trading opens when liquidity is added.
              </p>
              <.live_component
                {@exp_comp}
                id={"exposure-#{@active}-#{@leg}-#{@series.address}"}
                kind={@active}
                leg={@leg}
              />
            </div>
            <div :if={@active == :mint} class="exposure__panel">
              <p class="exposure__muted">
                Deposit {@series.stock.symbol} and receive the same amount of each token. Keep both for the stock's whole move, or sell the one you don't want once it trades.
              </p>
              <p :if={@series.status == :pending} id="exposure-opens" class="exposure__opens">
                <% open_at = F.moment(@series.next.recordable_at) %> Splitting opens after the first price is recorded and applied{if open_at !=
                                                                                                                                        "—",
                                                                                                                                      do:
                                                                                                                                        ", no earlier than #{open_at} New York"}.
              </p>
              <.live_component {@exp_comp} id={"exposure-mint-#{@series.address}"} kind={:mint} />
            </div>
            <div :if={@active == :redeem} class="exposure__panel">
              <p class="exposure__muted">{redeem_note(@series)}</p>
              <.live_component {@exp_comp} id={"exposure-redeem-#{@series.address}"} kind={:redeem} />
            </div>
          </div>
        </section>
        <section class="exposure__section" aria-labelledby="exposure-tokens-title">
          <h2 id="exposure-tokens-title" class="exposure__title">Tokens</h2>
          <p :if={@series.settled == 0} id="exposure-pending" class="exposure__pending">
            {if @series.status == :ended,
              do: "This series ended before its first price, so no tokens were made.",
              else: "Allocations are set when the first closing price is applied."}
          </p>
          <div
            id="exposure-legs"
            class="exposure__legs"
          >
            <.leg :for={l <- leg_specs(@series)} {l} series={@series} />
          </div>
          <P.disclosure
            id="exposure-example"
            class="exposure__disclosure"
            summary="Example"
            phx-mounted={JS.ignore_attributes(["open"])}
          >
            <div class="exposure__example">
              <p>
                Illustrative only. If the stock closes at $100, each token's ledger starts at $50. If the next open is $110, After-hours becomes $60 and Market-hours stays $50: a 20% gain for After-hours from a 10% move in the stock.
              </p>
              <p>
                That multiple changes as prices move, and a price that takes either ledger to zero ends the series early, with the other token receiving all the stock.
              </p>
            </div>
          </P.disclosure>
        </section>
      <% end %>

      <nav
        :if={match?([_, _ | _], @all)}
        id="exposure-series"
        class="exposure__picker"
        aria-label="Series"
      >
        <.link
          :for={a <- @inline_series}
          id={"exposure-series-#{a}"}
          patch={~p"/autolaunch/stock/isolated-afters?#{[series: a]}"}
          class="exposure__pick"
          title={@catalog[a] || a}
          aria-current={a == @address && "page"}
        >
          {@catalog[a] || safe_short_address(a)}
        </.link>
        <details
          :if={@overflow_series != []}
          id="exposure-all-series"
          class="exposure__more-series"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <summary class="exposure__pick">
            All series ({grouped_int(length(@all))})
          </summary>
          <div class="exposure__more-series-list">
            <.link
              :for={a <- @overflow_series}
              id={"exposure-series-#{a}"}
              patch={~p"/autolaunch/stock/isolated-afters?#{[series: a]}"}
              class="exposure__pick"
              title={@catalog[a] || a}
              aria-current={a == @address && "page"}
            >
              {@catalog[a] || safe_short_address(a)}
            </.link>
          </div>
        </details>
      </nav>

      <%= if @series do %>
        <section class="exposure__summary" aria-label="Series">
          <dl class="exposure__facts">
            <div :for={{dt, dd, id} <- series_facts(@series)}>
              <dt>{dt}</dt><dd id={id}>{dd}</dd>
            </div>
          </dl>
        </section>
        <section class="exposure__section" aria-labelledby="exposure-prices-title">
          <h2 id="exposure-prices-title" class="exposure__title">Prices</h2>
          <.price_chart
            id="exposure-chart"
            label={"#{@series.stock.symbol} at each price"}
            history={history(@series)}
            unit="USD"
            count_label="Prices"
          />
          <div class="market-list__scroll">
            <table class="market-list__table exposure__table">
              <caption class="visually-hidden">Prices this series has applied</caption>
              <thead>
                <tr>
                  <th scope="col">Time (New York)</th><th scope="col">{@series.stock.symbol}</th><th scope="col">
                    After-hours
                  </th><th scope="col">Market-hours</th>
                </tr>
              </thead>
              <tbody>
                <% total_prints = length(@series.prints) %>
                <% visible_prints = Enum.take(@series.prints, -@prints_limit) %>
                <tr :for={p <- visible_prints} id={"exposure-print-#{p.index}"}>
                  <td data-label="Time">{if p.open?, do: "Open", else: "Close"}, {F.moment(p.at)}</td>
                  <td data-label={@series.stock.symbol}>{F.usd(p.price)}</td>
                  <td data-label="After-hours">{F.usd(p.night)}</td>
                  <td data-label="Market-hours">{F.usd(p.day)}</td>
                </tr>
                <tr :if={@series.next} class="exposure__next">
                  <td data-label="Time">
                    {if @series.next.open?, do: "Open", else: "Close"}, {F.moment(@series.next.at)}
                  </td>
                  <td colspan="3">Next price</td>
                </tr>
              </tbody>
            </table>
            <div :if={total_prints > length(visible_prints)} class="market-list__more">
              <p class="exposure__muted">
                Showing latest {grouped_int(length(visible_prints))} of {grouped_int(total_prints)} {pluralize(
                  total_prints,
                  "print",
                  "prints"
                )}.
              </p>
              <P.button type="button" variant="secondary" phx-click="show_more_prints">
                Show earlier prints
              </P.button>
            </div>
          </div>
        </section>
        <section class="exposure__section" aria-labelledby="exposure-terms-title">
          <h2 id="exposure-terms-title" class="exposure__title">Terms</h2>
          <ul class="exposure__terms">
            <li>
              Prices are the Coinbase {String.replace_suffix(@series.stock.symbol, "c", "")} Chainlink feed on Base at 9:30am and 4:00pm New York time, not the exchange's official open and close.
            </li>
            <li>
              If a price takes either token's value to zero or below, the series ends and the other token receives all the {@series.stock.symbol}.
            </li>
            <li>
              Before the end, one of each redeems for one {@series.stock.symbol}. At the end, each token redeems for its own final share.
            </li>
            <li>
              Coinbase controls {@series.stock.symbol}. It can pause it, block an account, or take {@series.stock.symbol} from the series, which reduces every redemption by the same share.
            </li>
          </ul>
          <p class="exposure__muted">
            <.link href={~p"/autolaunch/stock/isolated-afters/terms/#{@series.terms_hash}"}>Full terms</.link>
            · fingerprint on Base <code class="exposure__hash">{short_hash(@series.terms_hash)}</code>
          </p>
        </section>
        <P.disclosure
          id="exposure-details"
          class="exposure__disclosure"
          summary="Series details"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <div class="exposure__details">
            <dl class="exposure__addresses">
              <div :for={{id, label, addr} <- addresses(@series)}>
                <dt>{label}</dt><dd>
                  <P.address
                    id={"exposure-address-#{id}"}
                    address={addr}
                    label={safe_short_address(addr)}
                    title={addr}
                  />
                </dd>
              </div>
            </dl>
            <div :if={@series.next} class="exposure__panel">
              <p class="exposure__muted">
                Each price is recorded from the feed an hour after its time, then applied to the
                series. Anyone can do either, and the first press counts. If a price can't be
                recorded within {days(@series.max_report_delay)}, anyone can end the series at the
                last recorded values.
              </p>
              <.live_component
                :for={k <- [:update, :end]}
                {@exp_comp}
                id={"exposure-#{k}-#{@series.address}"}
                kind={k}
              />
            </div>
          </div>
        </P.disclosure>
      <% end %>
    </article>
    """
  end

  defp addresses(s),
    do: [
      {"series", "Series", s.address},
      {"stock", s.stock.symbol, s.stock.address},
      {"overnight", s.overnight.symbol, s.overnight.address},
      {"session", s.session.symbol, s.session.address},
      {"oracle", "Price recorder", s.oracle}
    ]

  defp leg_specs(s) do
    run = running(s)

    for {id, title, win, tok, led, lg, pool} <- [
          {"exposure-overnight", "After-hours", "close to open", s.overnight, s.night, :overnight,
           s.pools.overnight},
          {"exposure-session", "Market-hours", "open to close", s.session, s.day, :session,
           s.pools.session}
        ] do
      %{
        id: id,
        title: title,
        window: win,
        token: tok,
        ledger: led,
        leg: lg,
        running: run == lg,
        pool: pool
      }
    end
  end

  defp series_facts(s) do
    base = [
      {"Stock", s.stock.symbol, nil},
      {"Term", term(s), nil},
      {"Status", status(s), nil},
      {"Deposited",
       "#{F.tokens(s.accounted, s.stock.decimals)} of #{F.tokens(s.deposit_cap, s.stock.decimals)} #{s.stock.symbol}",
       nil},
      {"#{s.stock.symbol} price", if(s.settled > 0, do: F.usd(s.price), else: "Not set yet"), nil}
    ]

    if s.next, do: base ++ [{"Next price", next_price(s), "exposure-next"}], else: base
  end

  defp leg(assigns) do
    ended? = assigns.series.status == :ended

    assigns =
      assign(assigns,
        rows: [
          {"Ledger value", F.usd(assigns.ledger),
           "per token, at the #{if ended?, do: "final", else: "last"} price"},
          {"Stock claim", claim(assigns.series, assigns.leg),
           "per token, #{if ended?, do: "final", else: "provisional"}"},
          {"Leverage", leverage(assigns.series, assigns.ledger), nil}
        ]
      )

    ~H"""
    <section id={@id} class="exposure__leg" aria-labelledby={"#{@id}-title"}>
      <header class="exposure__leg-head">
        <h3 id={"#{@id}-title"}>{@title}</h3>
        <span class="exposure__muted">{@window}</span>
        <span
          id={"#{@id}-light"}
          class="exposure__light"
          data-running={to_string(@running)}
          role="img"
          aria-label={if @running, do: "Running", else: "Paused"}
          title={if @running, do: "Running", else: "Paused"}
        >
          <span class="exposure__lamp exposure__lamp--stop"></span>
          <span class="exposure__lamp exposure__lamp--go"></span>
        </span>
      </header>
      <p class="exposure__muted">{@token.symbol}</p>
      <dl
        :if={@series.settled > 0}
        id={"#{@id}-facts"}
        class="exposure__leg-facts"
        phx-hook="MotionCount"
        data-variant={RegentsWeb.Motion.standard("count")}
      >
        <div :for={{dt, val, note} <- @rows}>
          <dt>{dt}</dt><dd>{val}<small :if={note}>{note}</small></dd>
        </div>
      </dl>
      <p class="exposure__trade-line">
        <span>{if match?(%{usdc_per_token: u} when is_integer(u), @pool),
          do: "Pool price #{F.usdc(@pool.usdc_per_token)}",
          else: "Trading opens when liquidity is added."}</span>
        <.link
          :if={@pool && @pool.usdc_per_token}
          href={"https://aerodrome.finance/swap?from=eth&to=#{@token.address}"}
          class="rg-button rg-button--secondary exposure__trade"
          target="_blank"
          rel="noopener"
        >Trade</.link>
      </p>
    </section>
    """
  end

  defp running(%{status: :ended}), do: nil

  defp running(%{boundaries: bs, now: now}) do
    case Enum.count(bs, &(&1 <= now)) do
      0 -> nil
      n when n == length(bs) -> nil
      n when rem(n, 2) == 1 -> :overnight
      _ -> :session
    end
  end

  defp history(%{prints: prints}) do
    prices = Enum.map(prints, fn p -> p.price / 1.0e18 end)

    %{
      points: Enum.with_index(prices, &[&2, &1]),
      times: nil,
      low: Enum.min(prices, fn -> 0.0 end),
      high: Enum.max(prices, fn -> 0.0 end),
      trades: length(prices)
    }
  end

  defp claim(%{status: :ended, stock: s} = series, leg) do
    u = Integer.pow(10, s.decimals)
    paid = if leg == :overnight, do: Chain.paid(series, u, 0), else: Chain.paid(series, 0, u)
    "#{F.tokens(paid, s.decimals)} #{s.symbol}"
  end

  defp claim(%{stock: s, price: price}, _leg) when not is_integer(price) or price <= 0 do
    "— #{s.symbol}"
  end

  defp claim(%{stock: s, price: price} = series, leg) do
    ledger = if leg == :overnight, do: series.night, else: series.day
    "#{F.tokens(div(ledger * Integer.pow(10, s.decimals), price), s.decimals)} #{s.symbol}"
  end

  defp leverage(%{status: :ended}, 0), do: "Nothing left"
  defp leverage(%{status: :ended, stock: s}, _), do: "Moves with #{s.symbol}"
  defp leverage(s, ledger), do: "#{F.times(s.price, ledger)} #{s.stock.symbol}'s move"

  defp next_price(%{next: n, now: now}) do
    p = "#{if n.open?, do: "Open", else: "Close"}, #{F.moment(n.at)}"
    rec_time = F.time(n.recordable_at)

    cond do
      now < n.recordable_at and rec_time != "—" -> "#{p}, recordable from #{rec_time} New York"
      now < n.recordable_at -> "#{p}, recordable soon"
      now <= n.deadline -> "#{p}, due to be recorded and applied"
      true -> "#{p}, missed: the series can be ended"
    end
  end

  defp days(s) do
    d = div(s, 86_400)
    if d == 1, do: "a day", else: "#{grouped_int(d)} days"
  end

  defp short_hash("0x" <> h) when byte_size(h) > 14,
    do: "0x" <> String.slice(h, 0, 8) <> "…" <> String.slice(h, -6, 6)

  defp short_hash("0x" <> _ = h), do: h

  defp short_hash(h) when is_binary(h) and byte_size(h) > 14,
    do: String.slice(h, 0, 8) <> "…" <> String.slice(h, -6, 6)

  defp short_hash(h) when is_binary(h) and h != "", do: h
  defp short_hash(_), do: "—"

  defp name(%{stock: s, boundaries: [first | _] = bs, status: st}),
    do: "#{s.symbol} · #{F.days(first, List.last(bs))} · #{Map.get(@stages, st, "Series")}"

  defp term(%{boundaries: [first | _] = bs}) do
    {a, b} = {F.moment(first), F.moment(List.last(bs))}
    if a == "—" and b == "—", do: "—", else: "#{a} to #{b}"
  end

  def format_status(series), do: status(series)

  defp status(%{status: :pending, next: n}) do
    m = F.moment(n.at)
    if m == "—", do: "Upcoming", else: "Opens after the close on #{m}"
  end

  defp status(%{status: :active, settled: s, boundaries: bs}) do
    total = length(bs)
    unit = if total == 1, do: "price", else: "prices"
    "Live, #{grouped_int(s)} of #{grouped_int(total)} #{unit} applied"
  end

  defp status(%{status: :ended, end_reason: r}) do
    case Map.get(@end_reasons, r) do
      nil -> "Ended"
      label -> "Ended: " <> label
    end
  end

  defp status(%{status: st}), do: Map.get(@stages, st, "Ended")

  defp split_series_pills(series, _active) when length(series) <= @max_inline_series,
    do: {series, []}

  defp split_series_pills(series, active) do
    inline =
      if is_binary(active) and active in series do
        head = Enum.take(series, @max_inline_series)
        if active in head, do: head, else: Enum.take(series, @max_inline_series - 1) ++ [active]
      else
        Enum.take(series, @max_inline_series)
      end

    {inline, Enum.reject(series, &(&1 in inline))}
  end

  defp redeem_note(%{status: :ended, stock: s}),
    do:
      "The series has ended. Each token redeems for its final share of #{s.symbol}, and what that is worth in dollars moves with #{s.symbol}."

  defp redeem_note(%{stock: s}),
    do:
      "Redeem one of each token for one #{s.symbol}, at any time. After the end, each token redeems on its own for its final share of #{s.symbol}."

  defp default_tab(s),
    do: if(s && (liquid?(s, :overnight) or liquid?(s, :session)), do: :buy, else: :mint)

  defp default_leg(nil), do: :overnight

  defp default_leg(s),
    do: if(!liquid?(s, :overnight) and liquid?(s, :session), do: :session, else: :overnight)

  defp liquid?(%{pools: p}, leg), do: match?(%{usdc_per_token: u} when is_integer(u), p[leg])

  defp trade_note(:buy, :overnight, s),
    do:
      "Pay USDC for After-hours, to hold only #{s.stock.symbol}'s moves while the market is closed."

  defp trade_note(:buy, :session, s),
    do:
      "Pay USDC for Market-hours, to hold only #{s.stock.symbol}'s moves while the market is open."

  defp trade_note(:sell, _, _),
    do:
      "Sell the token for USDC at its pool's price. After the end you can also redeem it for its share of the stock."

  defp tab_path(s, tab, leg, all) do
    val = Enum.find_value(@tabs, fn {v, a} -> a == tab && v end)

    query =
      Enum.reject(
        [
          series: if(s.address != List.last(all), do: s.address),
          tab: val,
          leg:
            if(tab in [:buy, :sell],
              do: %{overnight: "after-hours", session: "market-hours"}[leg]
            )
        ],
        &is_nil(elem(&1, 1))
      )

    ~p"/autolaunch/stock/isolated-afters?#{query}"
  end
end
