defmodule RegentsWeb.Autolaunch.HomeLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.MarketCard,
    only: [auction_status: 1, backed_card: 1]

  import RegentsWeb.Components.ValueCards
  alias Regents.Autolaunch.Lab
  alias RegentsWeb.Autolaunch.{BreakUiFixtures, LiveListings, Paths, PublicDocuments}
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, HomeProducts}
  alias RegentsWeb.Components.Tour

  @page_size 24

  @tour [
    %{
      target: "#autolaunch-card-trade",
      title: "Trade",
      text: "Compare Uniswap V3 and Aerodrome routes on Base in one quote, signed by your wallet."
    },
    %{
      target: "#autolaunch-card-earn",
      title: "Earn",
      text: "Compare live Aave V3, Morpho, Compound III, and Spark lending yields on Base."
    },
    %{
      target: "#autolaunch-card-wallet",
      title: "Wallet X-Ray",
      text: "Paste any 0x or .eth address to inspect balances, Aave health, and token approvals."
    },
    %{
      target: "#autolaunch-mcp-bar",
      title: "Agents",
      text:
        "Plug Claude or any MCP client into zero-auth Base reads, or pull the live Radar JSON."
    },
    %{
      target: "#home-launches",
      title: "Launchpad",
      text:
        "Browse fair-price Memestock and Revstake auctions or graduated tokens on Base and Robinhood Chain."
    }
  ]

  @earn_leader_refresh_ms :timer.minutes(1)

  def mount(params, session, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params)

    if BreakUiFixtures.active?(break_mode) do
      {:ok,
       socket
       |> assign(PublicDocuments.page("/autolaunch/app"))
       |> assign(
         structured_data: PublicDocuments.structured_data(),
         client_tag: Map.fetch!(session, "client_tag"),
         local_lab: Lab.test_chain?(),
         values: HomeProducts.principles(),
         coming_limit: @page_size,
         backed_limit: @page_size,
         break_ui_mode: break_mode
       )
       |> assign(BreakUiFixtures.home(break_mode))}
    else
      socket =
        socket
        |> LiveListings.subscribe()
        |> assign(PublicDocuments.page("/autolaunch/app"))
        |> assign(
          structured_data: PublicDocuments.structured_data(),
          client_tag: Map.fetch!(session, "client_tag"),
          local_lab: Lab.test_chain?(),
          backed: :unknown,
          coming: :unknown,
          coming_limit: @page_size,
          backed_limit: @page_size,
          earn_leader: nil,
          spread_leader: HomeProducts.cached_spread_leader(),
          values: HomeProducts.principles(),
          break_ui_mode: :demo
        )
        |> start_async(:earn_leader, &HomeProducts.cached_earn_leader/0)

      socket =
        if LiveListings.admit(socket) == :ok do
          assign(socket, backed: row(read_backed()), coming: row(read_coming()))
        else
          socket
        end

      {:ok, socket}
    end
  end

  def handle_params(params, _uri, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params, socket.assigns)

    if BreakUiFixtures.active?(break_mode) do
      {:noreply,
       socket
       |> assign(
         break_ui_mode: break_mode,
         coming_limit: @page_size,
         backed_limit: @page_size
       )
       |> assign(BreakUiFixtures.home(break_mode))}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:autolaunch_listings_changed, _id}, socket),
    do: {:noreply, RegentsWeb.TabBadge.notify(socket, reason: "auction_listing_changed")}

  def handle_info(:expire_earn_leader, socket) do
    if BreakUiFixtures.active?(socket.assigns[:break_ui_mode]) do
      {:noreply, socket}
    else
      {:noreply,
       socket
       |> assign(:earn_leader, nil)
       |> start_async(:earn_leader, &HomeProducts.cached_earn_leader/0)}
    end
  end

  def handle_info(_, socket), do: {:noreply, socket}

  def handle_event("show_more_coming", _, socket) do
    limit = Map.get(socket.assigns, :coming_limit, @page_size)
    {:noreply, assign(socket, :coming_limit, limit + @page_size)}
  end

  def handle_event("show_more_backed", _, socket) do
    limit = Map.get(socket.assigns, :backed_limit, @page_size)
    {:noreply, assign(socket, :backed_limit, limit + @page_size)}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  def handle_async(:earn_leader, {:ok, %{expires_at: d} = leader}, s) when is_integer(d) do
    if d > System.monotonic_time(:millisecond) do
      Process.send_after(self(), :expire_earn_leader, d, abs: true)
      {:noreply, assign(s, :earn_leader, leader)}
    else
      {:noreply, assign(s, :earn_leader, nil)}
    end
  end

  def handle_async(:earn_leader, {:ok, %{expires_at: nil} = leader}, s) do
    Process.send_after(self(), :expire_earn_leader, @earn_leader_refresh_ms)
    {:noreply, assign(s, :earn_leader, leader)}
  end

  def handle_async(:earn_leader, _, s), do: {:noreply, assign(s, :earn_leader, nil)}

  def render(assigns) do
    assigns =
      assign(assigns,
        earn_leader: assigns[:earn_leader],
        spread_leader: assigns[:spread_leader],
        local_lab: assigns[:local_lab] || false,
        backed: Map.get(assigns, :backed, :unknown),
        coming: Map.get(assigns, :coming, :unknown),
        coming_limit: Map.get(assigns, :coming_limit, @page_size),
        backed_limit: Map.get(assigns, :backed_limit, @page_size),
        values: assigns[:values] || HomeProducts.principles(),
        tour: assigns[:tour] || @tour
      )

    ~H"""
    <div class="home-page home-explore-page" id="home-explore">
      <section class="home-hero" aria-labelledby="autolaunch-explore-title">
        <header class="home-intro">
          <div class="home-intro__copy">
            <p class="home-intro__kicker">
              Autolaunch · Base DeFi &amp; AiFi<span :if={@local_lab}> · {Lab.label()} test assets</span>
            </p>
            <h1 id="autolaunch-explore-title">Base swaps, lending yield, and wallet X-Ray</h1>
            <p class="home-intro__lede">
              Compare live Base DEX routes and lending yields, inspect any Base wallet without signing in, or plug AI agents straight into zero-auth MCP — your wallet signs every transaction.
            </p>
          </div>
          <div class="home-intro__actions">
            <.link
              :if={Regents.Autolaunch.Trade.Catalog.enabled?()}
              navigate="/autolaunch/trade"
              class="rg-button"
            >Trade on Base</.link>
            <a href="/autolaunch/stocks" class="rg-button rg-button--secondary">Stocks</a>
            <.link
              :if={Regents.Autolaunch.CoveredCalls.Deployment.enabled?()}
              navigate="/autolaunch/stock/covered-call"
              class="rg-button rg-button--secondary"
            >Covered calls</.link>
            <.link
              :if={Regents.Autolaunch.Exposure.Deployment.enabled?()}
              navigate="/autolaunch/stock/isolated-afters"
              class="rg-button rg-button--secondary"
            >After-hours</.link>
            <Tour.start_button for="autolaunch-tour" />
          </div>
        </header>
        <HomeProducts.command_strip earn_leader={@earn_leader} spread_leader={@spread_leader} />
      </section>
      <section id="home-launches" class="home-launches-quiet" aria-label="Live launches">
        <div>
          <h2>Live launches</h2>
          <p>
            Fair-price Memestock and Revstake auctions on Base and Robinhood Chain, plus graduated tokens.
          </p>
        </div>
        <div class="home-intro__actions">
          <.launch_button />
          <.link navigate="/autolaunch/auctions" class="rg-button rg-button--secondary">Auctions</.link>
          <.link navigate="/autolaunch/tokens" class="rg-button rg-button--secondary">Launched tokens</.link>
        </div>
      </section>
      <.coming_next coming={@coming} limit={@coming_limit} />
      <.bid_volume backed={@backed} limit={@backed_limit} />
      <section class="home-values" aria-labelledby="home-values-title">
        <h2 id="home-values-title">Principles</h2>
        <.value_cards id="cards-row" label="Principles" cards={@values} />
      </section>
      <Tour.tour id="autolaunch-tour" name="autolaunch-home" steps={@tour} />
    </div>
    """
  end

  defp read_backed do
    with {:ok, auctions} <- Regents.Autolaunch.HomeMarket.auctions(%{sort: "volume"}, 6),
         do:
           {:ok,
            Enum.filter(
              auctions,
              &(match?(%Decimal{}, &1.bid_volume_usd) and Decimal.gt?(&1.bid_volume_usd, 0))
            )}
  end

  defp read_coming do
    with {:ok, live} <-
           Regents.Autolaunch.HomeMarket.auctions(%{state: "active", sort: "ending"}, 3),
         {:ok, opening} <- Regents.Autolaunch.HomeMarket.auctions(%{state: "created"}, 3),
         do: {:ok, Enum.take(live ++ opening, 3)}
  end

  defp row({:ok, auctions}), do: auctions
  defp row({:error, _}), do: :unknown

  defp launch_button(assigns) do
    ~H"""
    <.link
      :if={!Regents.read_only?() and !Regents.Autolaunch.Prelaunch.read_only?()}
      navigate="/autolaunch/create"
      class="rg-button rg-button--primary home-launch"
    >Launch yours</.link>
    <span :if={Regents.read_only?() or Regents.Autolaunch.Prelaunch.read_only?()} class="home-launch">
      <Regent.Primitives.button variant="secondary" disabled class="create-button">Launch yours</Regent.Primitives.button>
      <small>Opens soon</small>
    </span>
    """
  end

  defp coming_next(%{coming: :unknown} = assigns), do: ~H""

  defp coming_next(assigns) do
    limit = Map.get(assigns, :limit, @page_size)
    total = length(assigns.coming)
    visible = Enum.take(assigns.coming, limit)

    assigns =
      assign(assigns,
        visible_coming: visible,
        total_coming: total,
        shown_coming: length(visible)
      )

    ~H"""
    <section class="home-next" aria-labelledby="home-next-title">
      <h2 id="home-next-title">Coming next</h2>
      <ol :if={@visible_coming != []} id="home-next-auctions" class="home-next__row">
        <li :for={{a, idx} <- Enum.with_index(@visible_coming)} id={"home-next-card-#{a.id}"}>
          <.link
            navigate={Paths.auction(a)}
            class="home-next__card"
            data-card-tone={rem(idx, 6) + 1}
            data-card-interactive
          >
            <strong title={a.title}>{a.title}</strong>
            <small title={a.token_symbol}>{a.token_symbol}</small>
            <.auction_status id={"home-next-#{a.id}"} auction={a} />
          </.link>
        </li>
      </ol>
      <div :if={@total_coming > @shown_coming} class="market-list__more">
        <p class="home-next__sub">
          Showing 1–{AutolaunchHelpers.grouped_int(@shown_coming)} of {AutolaunchHelpers.grouped_int(
            @total_coming
          )} upcoming {AutolaunchHelpers.pluralize(@total_coming, "launch", "launches")}.
        </p>
        <Regent.Primitives.button type="button" variant="secondary" phx-click="show_more_coming">
          Show more
        </Regent.Primitives.button>
      </div>
      <div :if={@coming == []} class="home-next__empty">
        <Regent.Icons.icon name="clock" class="home-next__mark" />
        <div class="home-next__copy">
          <p><strong>No auction is taking bids right now</strong></p>
          <p class="home-next__sub">
            Browse graduated tokens, explore onchain stocks, or launch a new fair-price auction.
          </p>
          <div class="home-next__links">
            <.link navigate="/autolaunch/tokens">Browse live tokens</.link>
            <a href="/autolaunch/stocks">Explore stocks</a>
            <.link
              :if={!Regents.read_only?() and !Regents.Autolaunch.Prelaunch.read_only?()}
              navigate="/autolaunch/create"
            >Launch yours</.link>
          </div>
        </div>
      </div>
    </section>
    """
  end

  defp bid_volume(%{backed: [_ | _]} = assigns) do
    limit = Map.get(assigns, :limit, @page_size)
    total = length(assigns.backed)
    visible = Enum.take(assigns.backed, limit)

    assigns =
      assign(assigns,
        visible_backed: visible,
        total_backed: total,
        shown_backed: length(visible)
      )

    ~H"""
    <section class="home-backed" aria-labelledby="home-backed-title">
      <h2 id="home-backed-title">Bid volume</h2>
      <ol id="home-backed-row" class="home-backed__row">
        <li :for={{a, r} <- Enum.with_index(@visible_backed, 1)}>
          <.backed_card auction={a} rank={r} />
        </li>
      </ol>
      <div :if={@total_backed > @shown_backed} class="market-list__more">
        <p class="home-next__sub">
          Showing 1–{AutolaunchHelpers.grouped_int(@shown_backed)} of {AutolaunchHelpers.grouped_int(
            @total_backed
          )} {AutolaunchHelpers.pluralize(@total_backed, "launch", "launches")}.
        </p>
        <Regent.Primitives.button type="button" variant="secondary" phx-click="show_more_backed">
          Show more
        </Regent.Primitives.button>
      </div>
    </section>
    """
  end

  defp bid_volume(assigns), do: ~H""
end
