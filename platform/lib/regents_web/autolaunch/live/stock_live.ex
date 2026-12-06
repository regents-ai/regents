defmodule RegentsWeb.Autolaunch.StockLive do
  @moduledoc """
  One stock from the stock listing at `/stocks/<symbol>`: where it
  stands for launches, its token with its issuer, chain and address
  (`RegentsWeb.Autolaunch.Components.StockIdentity`), its Chainlink feed, its company and
  market links, and its dated pool research, each pool with its venue,
  address and observed liquidity. A symbol the catalog does not hold is the
  site's 404. The directory supplies the selected trading pair for `/autolaunch/trade`
  and the admitted launch currency for `/autolaunch/create`.
  """
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.StockIdentity, only: [stock_identity: 1]
  import RegentsWeb.Autolaunch.Components.StockSelect, only: [stock_logo: 1]

  alias Regents.Autolaunch.Stocks.{Directory, UpcomingCatalog}
  alias Regents.Autolaunch.Trade.Catalog
  alias RegentsWeb.Autolaunch.{PublicDocuments, UsdValue}
  alias RegentsWeb.NotFoundError

  def mount(%{"symbol" => symbol} = params, _session, socket) do
    case Directory.show(symbol) do
      {:error, :stock_not_found} ->
        raise NotFoundError

      {:ok, stock} ->
        {:ok,
         socket
         |> subscribe_spreads()
         |> assign_spreads()
         |> assign(PublicDocuments.stock_page(stock))
         |> assign(
           stock: stock,
           chain: String.to_existing_atom(stock.chain),
           directory_query: UpcomingCatalog.filters(params)
         )}
    end
  end

  def handle_info(:stock_spreads_updated, socket), do: {:noreply, assign_spreads(socket)}

  def handle_info(_notification, socket), do: {:noreply, socket}

  def render(assigns) do
    ~H"""
    <article class="fact-page upcoming-details">
      <header class="autolaunch-heading">
        <.link navigate={~p"/autolaunch/stocks?#{@directory_query}"} class="market-back">← Onchain Stocks</.link>
        <div class="upcoming-details__heading">
          <.stock_logo stock={%{symbol: @stock.symbol}} />
          <div>
            <h1>
              {@stock.symbol} <span>· {Catalog.chain_name(@chain)}</span>
            </h1>
            <p>{@stock.name}</p>
          </div>
        </div>
      </header>
      <p :if={@stock.status} class="upcoming-details__status">{@stock.status}</p>
      <p :if={@stock.blocker} class="upcoming-details__note">{@stock.blocker}</p>
      <nav class="upcoming-details__action" aria-label="Stock actions">
        <.link
          :if={@stock.tradeable_now}
          navigate={
            ~p"/autolaunch/trade?#{[chain: @chain, sell: stable(@chain), buy: @stock.symbol]}"
          }
          class="rg-button rg-button--primary"
        >
          Trade {@stock.symbol}
        </.link>
        <.link
          :if={badge = @stock.trade_url && @spreads[@stock.symbol]}
          navigate={badge[:url] || @stock.trade_url}
          class="stock-spread"
          title={badge.title}
        >{badge.label}</.link>
        <.link
          :if={@stock.launch_url}
          id="stock-create-memestock"
          navigate={@stock.launch_url}
          class="rg-button"
        >
          Launch paired memestock
        </.link>
        <.link
          :if={@stock.covered_calls_available}
          id="stock-covered-calls"
          navigate={~p"/autolaunch/stock/covered-call"}
          class="rg-button"
        >
          Write covered call
        </.link>
        <.link :if={@stock.sibling} navigate={@stock.sibling.url} class="standalone-link">
          View {@stock.sibling.symbol} on {String.capitalize(@stock.sibling.chain)}
        </.link>
      </nav>
      <dl class="upcoming-details__facts">
        <dt>Token</dt>
        <dd>
          <.stock_identity
            :if={@stock.token_address}
            id="stock-token"
            chain={@chain}
            address={@stock.token_address}
          />
          <span :if={!@stock.token_address}>Not verified</span>
        </dd>
        <.address
          label="Chainlink feed address"
          value={@stock.feed_address}
          id="feed"
          chain={@chain}
        />
        <dt>Feed verification</dt><dd>{feed_note(@stock)}</dd>
        <dt>Company URL</dt>
        <dd>
          <.external
            :if={@stock.company_url}
            href={@stock.company_url}
            label={@stock.company_url}
          /><span :if={!@stock.company_url}>Not available</span>
        </dd>
        <dt>Real-world stock</dt>
        <dd>
          <.external :if={@stock.view_url} href={@stock.view_url} label="View ↗" /><span :if={
            !@stock.view_url
          }>Not available</span>
        </dd>
      </dl>
      <.pool
        :for={{pool, index} <- Enum.with_index(@stock.pools, 1)}
        pool={pool}
        index={index}
        chain={@chain}
      />
      <p :if={@stock.pools == []} class="upcoming-details__note">
        Pool 1: address and liquidity not available.
      </p>
    </article>
    """
  end

  def stable(:base), do: "USDC"
  def stable(:robinhood), do: "USDG"

  # Only the terminal's equal-$100 buy quotes belong in this comparison. Keep
  # their original block times so revisiting the directory cannot renew a price.
  @stock_cache :autolaunch_stock_market_data
  @fresh_seconds 120
  @spread_topic "autolaunch:trade:spreads"

  def cache_spreads({:ok, %{amount: "100", spreads: [_ | _] = rows}}) do
    if Regents.Runtime.process_started?(@stock_cache) do
      now = System.system_time(:second)

      Enum.each(rows, &cache_spread(&1, now))

      Regents.Runtime.local_broadcast(@spread_topic, :stock_spreads_updated)
    end

    :ok
  end

  def cache_spreads(_other), do: :ok

  defp cache_spread(row, now) do
    at = min(row.base_block.timestamp, row.robinhood_block.timestamp)
    remaining = at + @fresh_seconds - now

    if remaining > 0 do
      key = {:trade_spread, row.ticker}
      reading = {row.spread_bps, row.cheaper_chain, at}
      Cachex.transaction(@stock_cache, [key], &keep_latest(&1, key, reading, remaining))
    end
  end

  # Two scans can finish in the opposite order from their chain observations.
  defp keep_latest(cache, key, {_bps, _chain, at} = reading, remaining) do
    case Cachex.get(cache, key) do
      {:ok, {_, _, newer}} when newer > at -> :ok
      _ -> Cachex.put(cache, key, reading, expire: :timer.seconds(remaining))
    end
  end

  def subscribe_spreads(socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Regents.PubSub, @spread_topic)
    socket
  end

  def assign_spreads(socket) do
    badges = spread_badges()

    if timer = socket.assigns[:spread_timer], do: Process.cancel_timer(timer)

    expiry =
      badges
      |> Map.values()
      |> Enum.map(& &1[:expires_at])
      |> Enum.reject(&is_nil/1)
      |> Enum.min(fn -> nil end)

    timer =
      if connected?(socket) && expiry do
        delay = max(expiry * 1000 - System.system_time(:millisecond), 1)
        Process.send_after(self(), :stock_spreads_updated, delay)
      end

    assign(socket, spreads: badges, spread_timer: timer)
  end

  defp spread_badges do
    if Catalog.active_chains() == [:base, :robinhood] do
      scannable = MapSet.new(Catalog.stock_pairs(), & &1.ticker)
      robinhood = Map.new(Catalog.assets(:robinhood), &{&1.symbol, &1})

      for %{category: "stock"} = base <- Catalog.assets(:base),
          ticker = String.replace_suffix(base.symbol, "c", ""),
          other = robinhood[ticker],
          {symbol, badge} <- pair_badges(base, other, ticker, scannable),
          into: %{},
          do: {symbol, badge}
    else
      %{}
    end
  end

  defp pair_badges(base, other, ticker, scannable) do
    if MapSet.member?(scannable, ticker) do
      badge = cached_badge(ticker)
      [{base.symbol, badge}, {other.symbol, badge}]
    else
      [{base.symbol, compare_badge(other)}, {other.symbol, compare_badge(base)}]
    end
  end

  # Verified routes can overlap before a stock is admitted to the spread
  # scanner. Open its other chain's buy quote for a side-by-side comparison.
  defp compare_badge(asset) do
    %{
      label: "Dual-listed · Compare on #{Catalog.chain_name(asset.chain)}",
      title: "Compare the $100 buy quote on the other chain",
      url:
        "/autolaunch/trade?" <>
          URI.encode_query(chain: asset.chain, sell: stable(asset.chain), buy: asset.symbol)
    }
  end

  defp cached_badge(ticker) do
    with pid when is_pid(pid) <- Regents.Runtime.whereis(@stock_cache),
         {:ok, {bps, cheaper, at}} <- Cachex.get(@stock_cache, {:trade_spread, ticker}),
         expires_at = at + @fresh_seconds,
         true <- expires_at > System.system_time(:second) do
      %{
        label: spread_label(bps, cheaper),
        expires_at: expires_at,
        title: "$100 buy quotes · " <> Calendar.strftime(DateTime.from_unix!(at), "%H:%M UTC")
      }
    else
      _cold -> %{label: "Dual-listed · Compare spread", title: "Compare buy quotes across chains"}
    end
  end

  defp spread_label(_bps, "parity"), do: "0 bps · Same price"
  defp spread_label(0, chain), do: "<1 bp · Cheaper on #{String.capitalize(chain)}"

  defp spread_label(bps, chain) do
    signed = if bps > 0, do: "+#{bps}", else: Integer.to_string(bps)
    "#{signed} bps · Cheaper on #{String.capitalize(chain)}"
  end

  attr :pool, :map, required: true
  attr :index, :integer, required: true
  attr :chain, :atom, required: true

  defp pool(assigns) do
    ~H"""
    <section class="upcoming-details__pool" aria-label={"Pool #{@index}"}>
      <header>
        <h2>Pool {@index}<span :if={@pool["venue"]}> · {@pool["venue"]}</span></h2>
        <.external
          :if={@pool["buy_url"] && @pool["identifier"]}
          href={@pool["buy_url"]}
          label="View pool ↗"
        />
      </header>
      <dl class="upcoming-details__facts">
        <.address
          label={if @pool["kind"] == "v4", do: "Onchain pool ID", else: "Onchain pool address"}
          value={@pool["identifier"]}
          id={"pool-#{@index}"}
          chain={@chain}
          kind={if @pool["kind"] == "v4", do: "id", else: "address"}
        />
        <.address
          :if={@pool["kind"] == "v4"}
          label="PoolManager address"
          value={@pool["manager"]}
          id={"manager-#{@index}"}
          chain={@chain}
        />
        <dt>Observed liquidity</dt><dd>{liquidity(@pool["liquidity_usd"])}</dd>
        <dt>Observed</dt><dd>
          <time
            :if={at = @pool["observed_at"]}
            datetime={at |> String.replace_suffix(" UTC", "Z") |> String.replace(" ", "T")}
          >{at}</time><span :if={!@pool["observed_at"]}>Date not available</span><span :if={
            @pool["historical"]
          }> · Historical; current depth unknown</span>
        </dd>
      </dl>
    </section>
    """
  end

  attr :label, :string, required: true
  attr :value, :string, default: nil
  attr :id, :string, required: true
  attr :chain, :atom, required: true
  attr :kind, :string, default: "address"

  defp address(assigns) do
    ~H"""
    <dt>{@label}</dt>
    <dd class="upcoming-details__address">
      <Regent.Primitives.address
        :if={@value}
        id={"stock-#{@id}"}
        address={@value}
        chain={Atom.to_string(@chain)}
        kind={@kind}
        variant="full"
      />
      <span :if={!@value}>Not verified</span>
    </dd>
    """
  end

  attr :href, :string, required: true
  attr :label, :string, required: true

  defp external(assigns) do
    ~H"""
    <a href={@href} target="_blank" rel="noopener noreferrer">{@label}</a>
    """
  end

  defp liquidity(nil), do: "Unknown"
  defp liquidity(usd), do: usd |> Decimal.new() |> UsdValue.dollars()

  defp feed_note(%{feed_address: nil}),
    do: "No verified same-chain feed address is available."

  defp feed_note(%{availability: "available"}),
    do: "Current price is not checked here."

  defp feed_note(_stock),
    do: "Address identified; current price and token binding need verification."
end
