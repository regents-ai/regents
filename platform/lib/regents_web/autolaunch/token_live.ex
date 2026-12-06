defmodule RegentsWeb.Autolaunch.TokenLive do
  @moduledoc false

  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers
  import RegentsWeb.Autolaunch.Components.LaunchTrust
  import RegentsWeb.Autolaunch.Components.PriceChart
  import RegentsWeb.Autolaunch.Components.RevenueHistory
  import RegentsWeb.Autolaunch.Components.TokenFigures
  import RegentsWeb.Autolaunch.Components.TokenHeading
  import RegentsWeb.Autolaunch.Components.TokenTrade

  alias Regents.Autolaunch.{Lab, Pool, PoolFees, TreasurySecurity}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.Pool, as: RobinhoodPool
  alias Regents.Autolaunch.Trade.Catalog

  alias RegentsWeb.Autolaunch.Components.{
    ChainIcon,
    CreatorLabel,
    LaunchTrust,
    ShareLaunch,
    SiteButtons,
    TokenTrade
  }

  alias RegentsWeb.Autolaunch.{LabMarket, LiveListings, Paths, ShareCard, SwapComponent, UsdValue}

  def mount(%{"chain" => :robinhood, "auction_id" => auction_id}, _session, socket) do
    {:ok,
     socket
     |> assign(
       chain: :robinhood,
       open?: RobinhoodLab.configured?(),
       swap?: RobinhoodLab.swap_configured?(),
       staked?: false,
       claimed?: false,
       balances_read: 0,
       reading: auction_id |> LabMarket.reading() |> elem(0)
     )
     |> LabMarket.subscribe_market(auction_id)
     |> LabMarket.assign_robinhood_stale()}
  end

  def mount(%{"auction_id" => auction_id}, _session, socket) do
    {:ok,
     socket
     |> assign(
       chain: :base,
       open?: true,
       swap?: true,
       staked?: false,
       claimed?: false,
       balances_read: 0,
       robinhood_stale?: false,
       token_failed?: false
     )
     |> LabMarket.subscribe_market(auction_id)
     |> LiveListings.subscribe()}
  end

  def handle_params(%{"token" => token} = params, _uri, %{assigns: %{chain: :robinhood}} = socket) do
    socket =
      assign(socket, trade: TokenTrade.pick(params["trade"], tabs(socket)), token_address: token)

    {:noreply, load_page(socket)}
  end

  def handle_params(%{"token_id" => id} = params, _uri, socket) do
    socket = assign(socket, trade: TokenTrade.pick(params["trade"], tabs(socket)), record_id: id)
    {:noreply, load_page(socket)}
  end

  def handle_event("retry", _params, socket), do: {:noreply, load_page(socket)}

  def handle_event("trade", %{"tab" => tab}, socket),
    do: {:noreply, assign(socket, :trade, TokenTrade.pick(tab, tabs(socket)))}

  def handle_event("reload_pool", _params, socket) do
    if spend_page_read(socket) == :ok,
      do: {:noreply, load_pool(socket, false)},
      else: {:noreply, socket}
  end

  def handle_event("refresh_balances", _params, socket) do
    if spend_page_read(socket) == :ok,
      do: {:noreply, balances_read(socket)},
      else: {:noreply, socket}
  end

  def handle_info({:staked, staked?}, socket) do
    socket = assign(socket, :staked?, staked?)

    if socket.assigns.trade in tabs(socket),
      do: {:noreply, socket},
      else: {:noreply, assign(socket, :trade, :stake)}
  end

  def handle_info(:reload_pool, socket), do: {:noreply, load_pool(socket, false)}
  def handle_info(:refresh_balances, socket), do: {:noreply, balances_read(socket)}

  def handle_info({:claimed, from}, socket),
    do:
      {:noreply,
       socket |> assign(claimed?: true, trade: :stake) |> push_event("stake-light", %{from: from})}

  def handle_info(
        %{topic: "public:auction_market:" <> _id} = notice,
        %{assigns: %{chain: :robinhood}} = socket
      ),
      do:
        {:noreply,
         socket
         |> assign(:reading, LabMarket.newer(socket.assigns.reading, notice.payload))
         |> reload_rh_token()}

  def handle_info(%{topic: "public:auction_market:" <> _id}, socket),
    do: {:noreply, refresh_base(socket)}

  def handle_info({:shared_reading, {:chain_head, "robinhood"}}, socket),
    do: {:noreply, LabMarket.robinhood_stale(socket)}

  def handle_info({:autolaunch_listings_changed, auction_id}, socket) do
    if auction_id == page_auction_id(socket.assigns[:page]),
      do: {:noreply, LiveListings.schedule(socket)},
      else: {:noreply, socket}
  end

  def handle_info(:reread_listings, socket),
    do: {:noreply, socket |> LiveListings.taken() |> refresh_base()}

  def render(assigns) do
    assigns = prepare_render(assigns)

    ~H"""
    <article :if={@ready?} id={@dom_id} class="autolaunch-page token-page">
      <.link navigate={@list_path} class="market-back">← Tokens</.link>
      <header class="token-page__head">
        <.token_heading
          name={@view.name}
          symbol={@view.symbol}
          image={@view.image}
          currency={@unit}
          chain_id={@view.auction.chain_id}
          address={@view.auction.token_address}
          pool={if(@pool.ok?, do: @pool.result)}
          own_chart={own_chart(@pool, @chart_id)}
        >
          <:tags>
            <ChainIcon.chain_chip chain={@chain_label} label={@chain_label} />
            <Regent.Primitives.status>
              {LaunchTrust.launch_type(@view.auction)}
            </Regent.Primitives.status>
            <CreatorLabel.creator auction={@view.auction} connections={@view.connections} />
          </:tags>
          <:actions>
            <ShareLaunch.share_launch
              id="share-launch"
              auction={@view.auction}
              account_control={@account_control}
            />
          </:actions>
        </.token_heading>
        <p :if={@chain == :robinhood && RobinhoodLab.test_chain?()} class="token-page__note">
          Robinhood test network. Test assets have no real value.
        </p>
      </header>
      <p :if={@chain == :robinhood && @robinhood_stale?} class="autolaunch-live-market" role="status">
        Robinhood could not be read just now, so this token shows what was last read.
      </p>
      <p :if={@chain == :robinhood && @token_failed?} class="autolaunch-live-market" role="status">
        This token could not be read again just now, so it shows what was last read.
      </p>
      <div class="token-page__layout">
        <div class="token-page__overview">
          <.token_figures
            id="token-figures"
            price={@view.price}
            unit={@unit}
            rate={@usd_rate}
            pool={@pool}
          />
          <.pool_chart id={@chart_id} pool={@pool} color={@view.color} />
          <.market_stats
            id="token-market"
            auction={@view.auction}
            price={@view.price}
            market_cap={@view.market_cap}
            unit={@unit}
            rate={@usd_rate}
            pool={@pool}
          />
        </div>
        <SiteButtons.stage id="token-side" class="token-page__side" swirl>
          <.trade_widget id="trade" tab={@trade} swap={@swap?} staked={@staked?}>
            <:pane :if={@swap?} tab={:swap}>
              <.live_component
                module={RegentsWeb.Autolaunch.SwapComponent}
                id={"#{@comp_prefix}-trade-#{@comp_key}"}
                launch={%{chain: @chain, auction: @view.auction}}
                symbol={@view.symbol}
                image={if @chain == :base, do: @view.image}
                currency={@unit}
                authenticated={@account_control.kind == :signed_in}
                current_human_id={current_human_id(@access_context)}
                session_lease={@session_lease}
                balances_read={@balances_read}
              />
            </:pane>
            <:pane tab={:stake}>
              <.live_component
                :if={@pool.ok?}
                module={RegentsWeb.Autolaunch.StakeComponent}
                id={"#{@comp_prefix}-stake-#{@comp_key}"}
                part={:stake}
                fee_asset={if @claimed?, do: @pool.result.currency.symbol}
                mode={if @trade == :unstake, do: :unstake, else: :stake}
                launch={%{chain: @chain, auction: @view.auction}}
                pool={@pool.result}
                share_url={Paths.token_url(@view.auction)}
                share_image={ShareCard.token_image_url(@view.auction, DateTime.utc_now())}
                authenticated={@account_control.kind == :signed_in}
                current_human_id={current_human_id(@access_context)}
                session_lease={@session_lease}
                balances_read={@balances_read}
              />
              <.pool_status :if={!@pool.ok?} pool={@pool} />
            </:pane>
          </.trade_widget>
          <.quote_swap chain={@chain} auction={@view.auction} />
          <.claim_reading
            pool={@pool}
            auction={@view.auction}
            symbol={@view.symbol}
            currency={@unit}
            authenticated={@account_control.kind == :signed_in}
          />
          <.live_component
            :if={@pool.ok?}
            module={RegentsWeb.Autolaunch.StakeComponent}
            id={"#{@comp_prefix}-claim-#{@comp_key}"}
            part={:claim}
            launch={%{chain: @chain, auction: @view.auction}}
            pool={@pool.result}
            details={details(assigns)}
            authenticated={@account_control.kind == :signed_in}
            current_human_id={current_human_id(@access_context)}
            session_lease={@session_lease}
            balances_read={@balances_read}
          />
          <.live_component
            :if={
              @chain == :base && @pool.ok? && @pool.result.kind == :agent && !Lab.test_chain?() &&
                !Regents.Autolaunch.Prelaunch.read_only?()
            }
            module={RegentsWeb.Autolaunch.SubjectWalletComponent}
            id={"token-payment-#{@comp_key}"}
            auction_id={@view.auction.id}
            symbol={@view.symbol}
            authenticated={@account_control.kind == :signed_in}
            current_human_id={current_human_id(@access_context)}
            session_lease={@session_lease}
            client_key={@client_key}
          />
          <.live_component
            :if={@pool.ok? && (@chain == :robinhood || @pool.result.kind == :stocks)}
            module={RegentsWeb.Autolaunch.ConvertComponent}
            id={"#{@comp_prefix}-convert-#{@comp_key}"}
            launch={%{chain: @chain, auction: @view.auction}}
            pool={@pool.result}
            authenticated={@account_control.kind == :signed_in}
            current_human_id={current_human_id(@access_context)}
            session_lease={@session_lease}
          />
        </SiteButtons.stage>
        <div class="token-page__details">
          <.revenue_history :if={@chain == :base && @view.auction.kind == :agent} revenue={@revenue} />
          <.token_facts auction={@view.auction} connections={@view.connections} pool={@pool} />
        </div>
      </div>
    </article>
    <.states
      chain={@chain}
      dom_id={@dom_id}
      open?={@open?}
      page_status={@page_status}
      token={@view && @view.record}
      token_failed?={@token_failed?}
      token_address={@token_address_val}
    />
    """
  end

  attr :auction, :map, required: true
  attr :chain, :atom, default: :base

  def quote_swap(assigns) do
    stable = if assigns.chain == :robinhood, do: "USDG", else: "USDC"

    assigns =
      assign(assigns, currency: quote_currency(assigns.chain, assigns.auction), stable: stable)

    ~H"""
    <.link
      :if={@currency}
      class="token-page__quote-swap"
      navigate={~p"/autolaunch/trade?#{[chain: @chain, sell: @stable, buy: @currency]}"}
    >Need {@currency}? Swap {@stable} → {@currency}</.link>
    """
  end

  def quote_currency(chain, %{chain_id: chain_id, quote_token_symbol: symbol} = auction) do
    with true <- chain in Catalog.active_chains(),
         {:ok, %{chain_id: ^chain_id, symbol: currency, address: address}} <-
           Catalog.find_asset(chain, symbol),
         true <- currency != RegentsWeb.Autolaunch.StockLive.stable(chain),
         true <- matching_quote?(Map.get(auction, :quote_token_address), address) do
      currency
    else
      _unavailable -> nil
    end
  end

  defp matching_quote?(nil, _address), do: true

  defp matching_quote?(stored, address) when is_binary(stored),
    do: String.downcase(stored) == address

  defp matching_quote?(_stored, _address), do: false

  defp prepare_render(%{chain: :robinhood} = assigns) do
    token = assigns[:token]

    view =
      token &&
        %{
          record: token,
          auction: token.auction,
          name: token.name,
          symbol: token.symbol,
          image: token.auction.image,
          color: token.auction.image_color,
          price: token.price_quote,
          market_cap: token.market_cap,
          connections: assigns[:creator_connections]
        }

    assign(assigns,
      ready?: assigns.open? && not is_nil(token),
      dom_id: "autolaunch-robinhood-token",
      chart_id: "robinhood-token-price-chart",
      chain_label: "Robinhood",
      comp_prefix: "robinhood",
      comp_key: token && token.auction.auction_address,
      unit: token && token.auction.quote_token_symbol,
      view: view,
      page_status: nil,
      token_address_val: assigns[:token_address]
    )
  end

  defp prepare_render(assigns) do
    rec = page_record(assigns.page)
    pres = rec && Regents.Autolaunch.Token.presentation(rec)
    status = page_status(assigns.page, :error)

    view =
      rec &&
        %{
          record: rec,
          auction: rec.auction,
          name: pres.name,
          symbol: pres.symbol,
          image: pres.image,
          color: pres.image_color,
          price: rec.price_quote,
          market_cap: rec.market_cap,
          connections: page_connections(assigns.page)
        }

    assign(assigns,
      ready?: status == :ready && not is_nil(rec),
      dom_id: "autolaunch-token-detail",
      chart_id: "token-price-chart",
      chain_label: "Base",
      comp_prefix: "token",
      comp_key: rec && rec.id,
      unit: rec && SwapComponent.entry_symbol(rec.auction),
      view: view,
      page_status: status,
      token_address_val: nil
    )
  end

  defp own_chart(%{ok?: true, result: %{prices: %{points: [_, _ | _]}}}, id), do: id
  defp own_chart(_pool, _id), do: nil

  defp tabs(%{assigns: %{chain: :robinhood, swap?: swap?, staked?: staked?}}),
    do: TokenTrade.tabs(swap?, staked?)

  defp tabs(%{assigns: %{staked?: staked?}}), do: TokenTrade.tabs(true, staked?)

  defp details(%{chain: :robinhood, view: v, pool: pool, fee_totals: fees, reading: reading}) do
    %{
      name: v.name,
      symbol: v.symbol,
      url: Paths.token_url(v.auction),
      auction: v.auction,
      pool: pool.result,
      fees: fees.result,
      supply: v.auction.token_supply,
      price: v.price,
      treasury: nil,
      raised: reading && reading.market.currency_raised
    }
  end

  defp details(%{view: v, pool: pool, fee_totals: fees}) do
    treasury =
      if v.auction.kind == :agent,
        do:
          if(Lab.test_chain?(),
            do: :unverified,
            else: TreasurySecurity.public_view(report(v.record))
          )

    %{
      name: v.name,
      symbol: v.symbol,
      url: Paths.token_url(v.auction),
      auction: v.auction,
      pool: pool.result,
      fees: fees.result,
      supply: v.auction.token_supply,
      price: v.price,
      treasury: treasury
    }
  end

  defp states(%{chain: :robinhood} = assigns) do
    ~H"""
    <section
      :if={!@open? || (!@token && !@token_failed?)}
      id={@dom_id}
      class="autolaunch-page autolaunch-empty"
    >
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Token not found</h1>
      </Regent.Structure.section_bar>
      <p :if={!@open?}>Robinhood tokens are not open on this site yet.</p>
      <p :if={@open?}>No graduated Robinhood token exists at {@token_address}.</p>
      <.link navigate="/autolaunch/tokens">Return to Tokens</.link>
    </section>
    <section
      :if={@open? && !@token && @token_failed?}
      id={@dom_id}
      class="autolaunch-page autolaunch-empty"
      role="alert"
    >
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Token unavailable</h1>
      </Regent.Structure.section_bar>
      <p>This token could not be loaded right now.</p>
      <Regent.Primitives.button phx-click="retry" variant="secondary">Retry</Regent.Primitives.button>
      <.link navigate="/autolaunch/tokens">Return to Tokens</.link>
    </section>
    """
  end

  defp states(assigns) do
    ~H"""
    <div :if={@page_status == :loading} class="token-page__reading">
      <RegentsWeb.Autolaunch.Components.Loading.placeholder label="Reading the token" />
    </div>
    <section :if={@page_status == :empty} id={@dom_id} class="autolaunch-page autolaunch-empty">
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Token not found</h1>
      </Regent.Structure.section_bar>
      <p>This token is no longer listed.</p>
      <.link navigate="/autolaunch/tokens" class="rg-button rg-button--primary">
        <span class="rg-button__label">Return to Tokens</span>
      </.link>
    </section>
    <section
      :if={@page_status == :error}
      id={@dom_id}
      class="autolaunch-page autolaunch-empty"
      role="alert"
    >
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Token unavailable</h1>
      </Regent.Structure.section_bar>
      <p>This token could not be loaded right now.</p>
      <Regent.Primitives.button phx-click="retry" variant="secondary">Retry</Regent.Primitives.button>
      <.link navigate="/autolaunch/tokens">Return to Tokens</.link>
    </section>
    """
  end

  defp load_page(%{assigns: %{chain: :robinhood, open?: false}} = socket),
    do: assign(socket, token: nil, token_failed?: false)

  defp load_page(%{assigns: %{chain: :robinhood}} = socket) do
    socket = socket |> assign(:token, nil) |> reload_rh_token()
    token = socket.assigns.token

    socket
    |> assign(
      :creator_connections,
      token && connections_for(token, creator_connections_for([token]))
    )
    |> assign_async(
      :usd_rate,
      fn ->
        {:ok, %{usd_rate: token && UsdValue.auction_rate(UsdValue.rates(), token.auction)}}
      end,
      reset: true
    )
    |> load_pool(true)
  end

  defp load_page(socket) do
    id = socket.assigns.record_id

    socket
    |> load_base_record(id)
    |> assign_async(:usd_rate, fn -> usd_rate(id) end, reset: true)
    |> load_revenue()
    |> load_pool(true)
  end

  defp load_base_record(%{assigns: %{page: _prev}} = socket, id),
    do: assign_async(socket, :page, fn -> load_token_page(id) end, reset: true)

  defp load_base_record(socket, id),
    do: LiveListings.assign_initial(socket, :page, fn -> load_token_page(id) end)

  defp reload_rh_token(%{assigns: %{open?: false}} = socket), do: socket

  defp reload_rh_token(socket) do
    case Regents.Autolaunch.get_robinhood_token(socket.assigns.token_address,
           actor: nil,
           load: [:market_cap]
         ) do
      {:ok, token} -> assign(socket, token: token, token_failed?: false)
      {:error, _} -> assign(socket, :token_failed?, true)
    end
  end

  defp load_revenue(socket) do
    id = socket.assigns.record_id

    assign_async(socket, :revenue, fn ->
      with {:ok, rows} <- Regents.Autolaunch.token_revenue(id, actor: nil),
           do: {:ok, %{revenue: rows}}
    end)
  end

  defp usd_rate(id) do
    case load_token_page(id) do
      {:ok, %{page: %{record: %{auction: auction}}}} when is_map(auction) ->
        {:ok, %{usd_rate: UsdValue.auction_rate(UsdValue.rates(), auction)}}

      {:ok, _} ->
        {:ok, %{usd_rate: nil}}

      error ->
        error
    end
  end

  defp refresh_base(socket) do
    id = socket.assigns.record_id

    socket
    |> assign_async(:page, fn -> load_token_page(id) end, reset: false)
    |> load_revenue()
    |> load_pool(false)
  end

  defp page_auction_id(%{ok?: true, result: %{record: %{auction: %{id: id}}}}), do: id
  defp page_auction_id(_page), do: nil
  defp balances_read(socket), do: socket |> update(:balances_read, &(&1 + 1)) |> load_pool(false)

  defp load_pool(%{assigns: %{chain: :robinhood, token: nil}} = socket, _reset?),
    do:
      assign(socket,
        pool: %Phoenix.LiveView.AsyncResult{},
        fee_totals: %Phoenix.LiveView.AsyncResult{}
      )

  defp load_pool(%{assigns: %{chain: :robinhood, token: token}} = socket, reset?) do
    assign_async(
      socket,
      [:pool, :fee_totals],
      fn ->
        with {:ok, facts} <- RobinhoodPool.read(token.auction),
             do: {:ok, %{pool: facts, fee_totals: PoolFees.totals(facts, token)}}
      end,
      reset: reset?
    )
  end

  defp load_pool(socket, reset?) do
    if Lab.configured?() do
      id = socket.assigns.record_id
      assign_async(socket, [:pool, :fee_totals], fn -> read_base_pool(id) end, reset: reset?)
    else
      assign(socket,
        pool: %Phoenix.LiveView.AsyncResult{},
        fee_totals: %Phoenix.LiveView.AsyncResult{}
      )
    end
  end

  defp read_base_pool(id) do
    with {:ok, %{page: %{record: %{auction: auction} = token}}} when is_map(auction) <-
           load_token_page(id),
         {:ok, facts} <- Pool.read(auction) do
      {:ok, %{pool: facts, fee_totals: PoolFees.totals(facts, token)}}
    else
      {:ok, _} -> {:error, :not_graduated}
      {:error, reason} -> {:error, reason}
    end
  end
end
