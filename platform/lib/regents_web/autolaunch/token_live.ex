defmodule RegentsWeb.Autolaunch.TokenLive do
  @moduledoc false
  use RegentsWeb, :live_view
  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers
  import RegentsWeb.Autolaunch.Components.LaunchTrust
  import RegentsWeb.Autolaunch.Components.PriceChart
  import RegentsWeb.Autolaunch.Components.TokenTrade
  alias Regents.Autolaunch.{Lab, Pool, TreasurySecurity}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.Pool, as: RobinhoodPool
  alias Regents.Autolaunch.Trade.Catalog

  alias RegentsWeb.Autolaunch.Components.{BidPlaced, LaunchTrust, MarketCard, ShareDialog}
  alias RegentsWeb.Autolaunch.Components.TokenTrade

  alias RegentsWeb.Autolaunch.{LabMarket, LiveListings, Paths, ShareCard, SwapComponent, UsdValue}

  def mount(%{"chain" => :robinhood, "auction_id" => id}, _, socket) do
    {:ok,
     socket
     |> assign(
       chain: :robinhood,
       open?: RobinhoodLab.configured?(),
       swap?: RobinhoodLab.swap_configured?(),
       staked?: false,
       claimed?: false,
       balances_read: 0,
       reading: id |> LabMarket.reading() |> elem(0)
     )
     |> LabMarket.subscribe_market(id)
     |> LabMarket.assign_robinhood_stale()}
  end

  def mount(%{"auction_id" => id}, _, socket) do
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
     |> LabMarket.subscribe_market(id)
     |> LiveListings.subscribe()}
  end

  def handle_params(%{"token" => token} = params, _, %{assigns: %{chain: :robinhood}} = s),
    do:
      {:noreply,
       s
       |> assign(trade: TokenTrade.pick(params["trade"], tabs(s)), token_address: token)
       |> load_page()}

  def handle_params(%{"token_id" => id} = params, _, s),
    do:
      {:noreply,
       s |> assign(trade: TokenTrade.pick(params["trade"], tabs(s)), record_id: id) |> load_page()}

  def handle_event("retry", _, s), do: {:noreply, load_page(s)}

  def handle_event("trade", %{"tab" => tab}, s),
    do: {:noreply, assign(s, :trade, TokenTrade.pick(tab, tabs(s)))}

  def handle_event("reload_pool", _, s),
    do: {:noreply, if(spend_page_read(s) == :ok, do: load_pool(s, false), else: s)}

  def handle_event("refresh_balances", _, s),
    do: {:noreply, if(spend_page_read(s) == :ok, do: balances_read(s), else: s)}

  def handle_info({:staked, staked?}, s) do
    s = assign(s, :staked?, staked?)
    {:noreply, if(s.assigns.trade in tabs(s), do: s, else: assign(s, :trade, :stake))}
  end

  def handle_info(:reload_pool, s), do: {:noreply, load_pool(s, false)}
  def handle_info(:refresh_balances, s), do: {:noreply, balances_read(s)}

  def handle_info({:claimed, from}, s),
    do:
      {:noreply,
       s |> assign(claimed?: true, trade: :stake) |> push_event("stake-light", %{from: from})}

  def handle_info(
        %{topic: "public:auction_market:" <> _} = n,
        %{assigns: %{chain: :robinhood}} = s
      ),
      do:
        {:noreply,
         s |> assign(:reading, LabMarket.newer(s.assigns.reading, n.payload)) |> reload_rh_token()}

  def handle_info(%{topic: "public:auction_market:" <> _}, s), do: {:noreply, refresh_base(s)}

  def handle_info({:shared_reading, {:chain_head, "robinhood"}}, s),
    do: {:noreply, LabMarket.robinhood_stale(s)}

  def handle_info({:autolaunch_listings_changed, id}, s),
    do:
      {:noreply,
       if(id == page_auction_id(s.assigns[:page]), do: LiveListings.schedule(s), else: s)}

  def handle_info(:reread_listings, s),
    do: {:noreply, s |> LiveListings.taken() |> refresh_base()}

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
            <.chain_chip chain={@chain_label} label={@chain_label} />
            <Regent.Primitives.status>
              {LaunchTrust.launch_type(@view.auction)}
            </Regent.Primitives.status>
            <MarketCard.creator auction={@view.auction} connections={@view.connections} />
          </:tags>
          <:actions>
            <ShareDialog.share_launch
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
        <.site_stage id="token-side" class="token-page__side" swirl>
          <.trade_widget id="trade" tab={@trade} swap={@swap?} staked={@staked?}>
            <:pane :if={@swap?} tab={:swap}>
              <.live_component
                module={SwapComponent}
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
        </.site_stage>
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
    assigns =
      assign(assigns,
        currency: quote_currency(assigns.chain, assigns.auction),
        stable: if(assigns.chain == :robinhood, do: "USDG", else: "USDC")
      )

    ~H"""
    <.link
      :if={@currency}
      class="token-page__quote-swap"
      navigate={~p"/autolaunch/trade?#{[chain: @chain, sell: @stable, buy: @currency]}"}
    >Need {@currency}? Swap {@stable} → {@currency}</.link>
    """
  end

  def quote_currency(chain, %{chain_id: cid, quote_token_symbol: sym} = a) do
    with true <- chain in Catalog.active_chains(),
         {:ok, %{chain_id: ^cid, symbol: cur, address: addr}} <- Catalog.find_asset(chain, sym),
         true <- cur != RegentsWeb.Autolaunch.StockLive.stable(chain),
         true <- matching_quote?(Map.get(a, :quote_token_address), addr),
         do: cur,
         else: (_ -> nil)
  end

  defp matching_quote?(nil, _), do: true
  defp matching_quote?(s, a) when is_binary(s), do: String.downcase(s) == a
  defp matching_quote?(_, _), do: false

  defp prepare_render(%{chain: :robinhood} = a) do
    t = a[:token]

    view =
      t &&
        %{
          record: t,
          auction: t.auction,
          name: t.name,
          symbol: t.symbol,
          image: t.auction.image,
          color: t.auction.image_color,
          price: t.price_quote,
          market_cap: t.market_cap,
          connections: a[:creator_connections]
        }

    assign(a,
      ready?: a.open? && not is_nil(t),
      dom_id: "autolaunch-robinhood-token",
      chart_id: "robinhood-token-price-chart",
      chain_label: "Robinhood",
      comp_prefix: "robinhood",
      comp_key: t && t.auction.auction_address,
      unit: t && t.auction.quote_token_symbol,
      view: view,
      page_status: nil,
      token_address_val: a[:token_address]
    )
  end

  defp prepare_render(a) do
    rec = page_record(a.page)
    pres = rec && Regents.Autolaunch.Token.presentation(rec)
    status = page_status(a.page, :error)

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
          connections: page_connections(a.page)
        }

    assign(a,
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
  defp own_chart(_, _), do: nil
  defp tabs(%{assigns: %{chain: :robinhood, swap?: sw, staked?: st}}), do: TokenTrade.tabs(sw, st)
  defp tabs(%{assigns: %{staked?: st}}), do: TokenTrade.tabs(true, st)

  defp details(%{chain: chain, view: v, pool: pool, fee_totals: fees} = a) do
    base = %{
      name: v.name,
      symbol: v.symbol,
      url: Paths.token_url(v.auction),
      auction: v.auction,
      pool: pool.result,
      fees: fees.result,
      supply: v.auction.token_supply,
      price: v.price
    }

    if chain == :robinhood do
      Map.merge(base, %{treasury: nil, raised: a.reading && a.reading.market.currency_raised})
    else
      Map.put(base, :treasury, agent_treasury(v))
    end
  end

  defp agent_treasury(%{auction: %{kind: :agent}, record: rec}),
    do: if(Lab.test_chain?(), do: :unverified, else: TreasurySecurity.public_view(report(rec)))

  defp agent_treasury(_), do: nil

  defp states(assigns) do
    rh? = assigns.chain == :robinhood

    not_found? =
      if rh?,
        do: !assigns.open? || (!assigns.token && !assigns.token_failed?),
        else: assigns.page_status == :empty

    error? =
      if rh?,
        do: assigns.open? && !assigns.token && assigns.token_failed?,
        else: assigns.page_status == :error

    assigns = assign(assigns, rh?: rh?, not_found?: not_found?, error?: error?)

    ~H"""
    <div :if={!@rh? && @page_status == :loading} class="token-page__reading">
      <.placeholder label="Reading the token" />
    </div>
    <section :if={@not_found?} id={@dom_id} class="autolaunch-page autolaunch-empty">
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Token not found</h1>
      </Regent.Structure.section_bar>
      <p :if={@rh? && !@open?}>Robinhood tokens are not open on this site yet.</p>
      <p :if={@rh? && @open?}>No graduated Robinhood token exists at {@token_address}.</p>
      <p :if={!@rh?}>This token is no longer listed.</p>
      <.link navigate="/autolaunch/tokens" class={if !@rh?, do: "rg-button rg-button--primary"}>
        <span :if={!@rh?} class="rg-button__label">Return to Tokens</span>
        <span :if={@rh?}>Return to Tokens</span>
      </.link>
    </section>
    <section :if={@error?} id={@dom_id} class="autolaunch-page autolaunch-empty" role="alert">
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">Token unavailable</h1>
      </Regent.Structure.section_bar>
      <p>This token could not be loaded right now.</p>
      <Regent.Primitives.button phx-click="retry" variant="secondary">Retry</Regent.Primitives.button>
      <.link navigate="/autolaunch/tokens">Return to Tokens</.link>
    </section>
    """
  end

  defp load_page(%{assigns: %{chain: :robinhood, open?: false}} = s),
    do: assign(s, token: nil, token_failed?: false)

  defp load_page(%{assigns: %{chain: :robinhood}} = s) do
    s = s |> assign(:token, nil) |> reload_rh_token()
    t = s.assigns.token

    s
    |> assign(:creator_connections, t && connections_for(t, creator_connections_for([t])))
    |> assign_async(
      :usd_rate,
      fn -> {:ok, %{usd_rate: t && UsdValue.auction_rate(UsdValue.rates(), t.auction)}} end,
      reset: true
    )
    |> load_pool(true)
  end

  defp load_page(s) do
    id = s.assigns.record_id

    s
    |> load_base_record(id)
    |> assign_async(:usd_rate, fn -> usd_rate(id) end, reset: true)
    |> load_revenue()
    |> load_pool(true)
  end

  defp load_base_record(%{assigns: %{page: _}} = s, id),
    do: assign_async(s, :page, fn -> load_token_page(id) end, reset: true)

  defp load_base_record(s, id),
    do: LiveListings.assign_initial(s, :page, fn -> load_token_page(id) end)

  defp reload_rh_token(%{assigns: %{open?: false}} = s), do: s

  defp reload_rh_token(s) do
    case Regents.Autolaunch.get_robinhood_token(s.assigns.token_address,
           actor: nil,
           load: [:market_cap]
         ) do
      {:ok, t} -> assign(s, token: t, token_failed?: false)
      {:error, _} -> assign(s, :token_failed?, true)
    end
  end

  defp load_revenue(s) do
    id = s.assigns.record_id

    assign_async(s, :revenue, fn ->
      with {:ok, rows} <- Regents.Autolaunch.token_revenue(id, actor: nil),
           do: {:ok, %{revenue: rows}}
    end)
  end

  defp usd_rate(id) do
    case load_token_page(id) do
      {:ok, %{page: %{record: %{auction: a}}}} when is_map(a) ->
        {:ok, %{usd_rate: UsdValue.auction_rate(UsdValue.rates(), a)}}

      {:ok, _} ->
        {:ok, %{usd_rate: nil}}

      error ->
        error
    end
  end

  defp refresh_base(s) do
    id = s.assigns.record_id

    s
    |> assign_async(:page, fn -> load_token_page(id) end, reset: false)
    |> load_revenue()
    |> load_pool(false)
  end

  defp page_auction_id(%{ok?: true, result: %{record: %{auction: %{id: id}}}}), do: id
  defp page_auction_id(_), do: nil
  defp balances_read(s), do: s |> update(:balances_read, &(&1 + 1)) |> load_pool(false)

  defp empty_pool(s),
    do:
      assign(s,
        pool: %Phoenix.LiveView.AsyncResult{},
        fee_totals: %Phoenix.LiveView.AsyncResult{}
      )

  defp load_pool(%{assigns: %{chain: :robinhood, token: nil}} = s, _), do: empty_pool(s)

  defp load_pool(%{assigns: %{chain: :robinhood, token: t}} = s, reset?) do
    assign_async(
      s,
      [:pool, :fee_totals],
      fn ->
        with {:ok, f} <- RobinhoodPool.read(t.auction),
             do: {:ok, %{pool: f, fee_totals: Pool.fee_totals(f, t)}}
      end,
      reset: reset?
    )
  end

  defp load_pool(s, reset?) do
    if Lab.configured?() do
      id = s.assigns.record_id
      assign_async(s, [:pool, :fee_totals], fn -> read_base_pool(id) end, reset: reset?)
    else
      empty_pool(s)
    end
  end

  defp read_base_pool(id) do
    with {:ok, %{page: %{record: %{auction: a} = t}}} when is_map(a) <- load_token_page(id),
         {:ok, f} <- Pool.read(a) do
      {:ok, %{pool: f, fee_totals: Pool.fee_totals(f, t)}}
    else
      {:ok, _} -> {:error, :not_graduated}
      {:error, r} -> {:error, r}
    end
  end

  defp revenue_history(assigns) do
    ~H"""
    <section class="revenue-history" aria-labelledby="revenue-history-title">
      <h2 id="revenue-history-title">Revenue history</h2>
      <p :if={@revenue.loading} class="revenue-history__note" role="status">Reading revenue…</p>
      <p :if={@revenue.failed} class="revenue-history__note" role="status">
        Revenue can't be shown right now.
      </p>
      <p :if={@revenue.ok? && @revenue.result == []} class="revenue-history__note">
        No revenue has reached this token's stakers yet.
      </p>
      <ol
        :if={@revenue.ok? && @revenue.result != []}
        id="revenue-history-rows"
        class="revenue-history__rows"
        phx-hook="MotionCascade"
        data-variant={RegentsWeb.Motion.standard("grid")}
      >
        <li :for={row <- @revenue.result}>
          <strong>{RegentFormat.amount(row.amount)} <span>{row.asset_symbol}</span></strong>
          <time datetime={DateTime.to_iso8601(row.occurred_at)}>{Calendar.strftime(
            row.occurred_at,
            "%-d %b %Y"
          )}</time>
          <a
            href={BidPlaced.transaction_url(:base, row.transaction_hash)}
            target="_blank"
            rel="noopener noreferrer"
          >
            Transaction <span aria-hidden="true">↗</span>
          </a>
        </li>
      </ol>
    </section>
    """
  end
end

defmodule RegentsWeb.Autolaunch.RobinhoodTokenLive do
  @moduledoc false
  def quote_swap(assigns),
    do: RegentsWeb.Autolaunch.TokenLive.quote_swap(Map.put(assigns, :chain, :robinhood))
end
