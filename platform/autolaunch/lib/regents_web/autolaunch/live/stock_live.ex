defmodule RegentsWeb.Autolaunch.StockLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [grouped_int: 1, safe_short_address: 1, stock_identity: 1, valid_timestamp?: 1]

  import RegentsWeb.Autolaunch.Components.StockSelect, only: [stock_logo: 1]
  alias Regents.Autolaunch.Stocks.{Directory, MarketData, UpcomingCatalog}
  alias Regents.Autolaunch.Trade.Catalog
  alias RegentsWeb.Autolaunch.{BreakUiFixtures, PublicDocuments, UsdValue}
  alias RegentsWeb.NotFoundError

  @stock_cache :autolaunch_stock_market_data
  @fresh_seconds 120
  @spread_topic "autolaunch:trade:spreads"
  @pools_page_size 25

  def mount(%{"symbol" => symbol} = params, _, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params)

    if BreakUiFixtures.active?(break_mode) do
      %{stock: stock, chain: chain, spreads: spreads} = BreakUiFixtures.stock(symbol, break_mode)

      {:ok,
       socket
       |> assign(PublicDocuments.stock_page(stock))
       |> assign(
         break_ui_mode: break_mode,
         spreads: spreads,
         stock: stock,
         chain: chain,
         pools_limit: @pools_page_size,
         directory_query: UpcomingCatalog.filters(params)
       )}
    else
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
             break_ui_mode: :demo,
             stock: stock,
             chain: String.to_existing_atom(stock.chain),
             pools_limit: @pools_page_size,
             directory_query: UpcomingCatalog.filters(params)
           )}
      end
    end
  end

  def handle_event("show_more_pools", _params, socket) do
    limit = Map.get(socket.assigns, :pools_limit, @pools_page_size)
    {:noreply, assign(socket, :pools_limit, limit + @pools_page_size)}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  def handle_info(:stock_spreads_updated, s) do
    if BreakUiFixtures.active?(s.assigns[:break_ui_mode]),
      do: {:noreply, s},
      else: {:noreply, assign_spreads(s)}
  end

  def handle_info(_, s), do: {:noreply, s}

  def render(assigns) do
    pools = assigns.stock.pools || []
    limit = Map.get(assigns, :pools_limit, @pools_page_size)
    visible_pools = Enum.take(pools, limit)

    assigns =
      assign(assigns,
        visible_pools: visible_pools,
        total_pools: length(pools)
      )

    ~H"""
    <article class="fact-page upcoming-details">
      <header class="autolaunch-heading">
        <.link navigate={~p"/autolaunch/stocks?#{@directory_query}"} class="market-back">← Onchain Stocks</.link>
        <div class="upcoming-details__heading">
          <.stock_logo stock={%{symbol: @stock.symbol}} />
          <div>
            <h1 title={@stock.symbol}>{@stock.symbol} <span>· {Catalog.chain_name(@chain)}</span></h1>
            <p title={@stock.name}>{@stock.name}</p>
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
        <.link
          :if={
            Regents.Autolaunch.Options.Config.enabled?() and @chain == :base and
              is_binary(@stock.token_address) and @stock.token_address != ""
          }
          id="stock-options"
          navigate={~p"/autolaunch/options?token=#{@stock.token_address}"}
          class="rg-button rg-button--secondary"
        >
          Compare options
        </.link>
        <.link :if={@stock.sibling} navigate={@stock.sibling.url} class="standalone-link">
          View {@stock.sibling.symbol} on {String.capitalize(@stock.sibling.chain)}
        </.link>
        <Regent.Primitives.copy_button
          id="stock-copy-evidence"
          text={stock_evidence_json(@stock, @chain)}
          variant="secondary"
        >
          Copy asset evidence JSON
        </Regent.Primitives.copy_button>
      </nav>
      <section :if={@total_pools > 0} class="stock-pools" aria-labelledby="stock-pools-title">
        <h2 id="stock-pools-title">Liquidity pools <span>{grouped_int(@total_pools)}</span></h2>
        <p :if={Enum.any?(@visible_pools, & &1["historical"])} class="upcoming-details__note">
          Historical observations show liquidity at the time listed. Current depth is unknown.
        </p>
        <table class="market-comparison" id="stock-pools" aria-labelledby="stock-pools-title">
          <thead>
            <tr>
              <th scope="col">Venue</th>
              <th scope="col" class="market-comparison__amount">Observed liquidity</th>
              <th scope="col">Observed (UTC)</th>
              <th scope="col">Pool address or ID</th>
              <th scope="col" class="market-comparison__amount">
                <span class="visually-hidden">Pool link</span>
              </th>
            </tr>
          </thead>
          <tbody>
            <.pool
              :for={{pool, idx} <- Enum.with_index(@visible_pools, 1)}
              pool={pool}
              index={idx}
              chain={@chain}
            />
          </tbody>
        </table>
      </section>
      <div :if={@total_pools > length(@visible_pools)} class="market-list__more">
        <p class="upcoming-details__note">
          Showing 1–{grouped_int(length(@visible_pools))} of {grouped_int(@total_pools)} pools.
        </p>
        <Regent.Primitives.button type="button" variant="secondary" phx-click="show_more_pools">
          Show more pools
        </Regent.Primitives.button>
      </div>
      <p :if={@total_pools == 0} class="upcoming-details__note">
        No liquidity pools are listed for this stock.
      </p>
      <section class="stock-reference" aria-labelledby="stock-reference-title">
        <h2 id="stock-reference-title">Asset details</h2>
        <dl class="upcoming-details__facts">
          <dt>Network</dt>
          <dd>{Catalog.chain_name(@chain)} · Chain ID {chain_id(@chain)}</dd>
          <dt>Execution status</dt>
          <dd>
            {execution_status_label(@stock)}
            <span class="upcoming-details__note">
              Check the live quote and minimum you will receive before signing.
            </span>
          </dd>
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
          <dt>Chainlink feed address</dt>
          <dd><.identifier value={@stock.feed_address} id="feed" chain={@chain} /></dd>
          <dt>Feed verification</dt><dd>{feed_note(@stock)}</dd>
          <dt>Company URL</dt>
          <dd>
            <.external :if={@stock.company_url} href={@stock.company_url} label={@stock.company_url} />
            <span :if={!@stock.company_url}>Not available</span>
          </dd>
          <dt>Real-world stock</dt>
          <dd>
            <.external :if={@stock.view_url} href={@stock.view_url} label="View ↗" />
            <span :if={!@stock.view_url}>Not available</span>
          </dd>
        </dl>
      </section>
    </article>
    """
  end

  def format_identifier(id), do: safe_short_address(id)

  defp valid_0x_address?(id) when is_binary(id) do
    trimmed = String.trim(id)
    String.starts_with?(trimmed, "0x") and byte_size(trimmed) == 42
  end

  defp valid_0x_address?(_), do: false

  def stable(:base), do: "USDC"
  def stable(:robinhood), do: "USDG"

  defp chain_id(:base), do: 8453
  defp chain_id(:robinhood), do: 4663
  defp chain_id(_other), do: nil

  defp execution_status_label(stock) do
    cond do
      stock.tradeable_now and stock.pools != [] ->
        "Quoteable onchain (live quote & depth check required)"

      stock.tradeable_now ->
        "Available to pair (verify live quote & pool depth before trading)"

      true ->
        stock.status || "Reference listing only (not executable)"
    end
  end

  defp stock_evidence_json(stock, chain) do
    Jason.encode!(%{
      symbol: stock.symbol,
      name: stock.name,
      chain: to_string(chain),
      chain_id: chain_id(chain),
      quote_asset: stable(chain),
      token_address: stock.token_address,
      feed_address: stock.feed_address,
      tradeable_now: stock.tradeable_now,
      pool_count: length(stock.pools || []),
      status: execution_status_label(stock)
    })
  end

  def cache_spreads({:ok, %{amount: "100", spreads: [_ | _] = rows}}) do
    if Regents.Runtime.process_started?(@stock_cache) do
      now = System.system_time(:second)
      Enum.each(rows, &cache_spread(&1, now))
      Regents.Runtime.local_broadcast(@spread_topic, :stock_spreads_updated)
    end

    :ok
  end

  def cache_spreads(_), do: :ok

  defp cache_spread(row, now) do
    at = min(row.base_block.timestamp, row.robinhood_block.timestamp)
    rem_s = at + @fresh_seconds - now

    if rem_s > 0 do
      MarketData.put_spread(
        @stock_cache,
        {:trade_spread, row.ticker},
        {row.spread_bps, row.cheaper_chain, at},
        :timer.seconds(rem_s)
      )
    end
  end

  def subscribe_spreads(s) do
    if connected?(s), do: Phoenix.PubSub.subscribe(Regents.PubSub, @spread_topic)
    s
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
      if connected?(socket) && expiry,
        do:
          Process.send_after(
            self(),
            :stock_spreads_updated,
            max(expiry * 1000 - System.system_time(:millisecond), 1)
          )

    assign(socket, spreads: badges, spread_timer: timer)
  end

  defp spread_badges do
    if Catalog.active_chains() == [:base, :robinhood] do
      scannable = MapSet.new(Catalog.stock_pairs(), & &1.ticker)
      rh = Map.new(Catalog.assets(:robinhood), &{&1.symbol, &1})

      for %{category: "stock"} = base <- Catalog.assets(:base),
          ticker = String.replace_suffix(base.symbol, "c", ""),
          other = rh[ticker],
          {sym, badge} <- pair_badges(base, other, ticker, scannable),
          into: %{},
          do: {sym, badge}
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

  defp compare_badge(asset),
    do: %{
      label: "Dual-listed · Compare on #{Catalog.chain_name(asset.chain)}",
      title: "Compare the $100 buy quote on the other chain",
      url:
        "/autolaunch/trade?" <>
          URI.encode_query(chain: asset.chain, sell: stable(asset.chain), buy: asset.symbol)
    }

  defp cached_badge(ticker) do
    with pid when is_pid(pid) <- Regents.Runtime.whereis(@stock_cache),
         {:ok, {bps, cheaper, at}} <- Cachex.get(@stock_cache, {:trade_spread, ticker}),
         exp = at + @fresh_seconds,
         true <- exp > System.system_time(:second) do
      %{
        label: spread_label(bps, cheaper),
        expires_at: exp,
        title: "$100 buy quotes · " <> Calendar.strftime(DateTime.from_unix!(at), "%H:%M UTC")
      }
    else
      _ -> %{label: "Dual-listed · Compare spread", title: "Compare buy quotes across chains"}
    end
  end

  defp spread_label(_, "parity"), do: "0 bps · Same price"
  defp spread_label(0, c), do: "<1 bp · Cheaper on #{String.capitalize(c)}"

  defp spread_label(bps, c) do
    grouped = RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_int(bps)
    "#{if bps > 0, do: "+#{grouped}", else: grouped} bps · Cheaper on #{String.capitalize(c)}"
  end

  defp pool(assigns) do
    observed_at = assigns.pool["observed_at"]
    valid_observed? = valid_timestamp?(observed_at)
    assigns = assign(assigns, observed_at: observed_at, valid_observed?: valid_observed?)

    ~H"""
    <tr class="upcoming-details__pool">
      <th scope="row">
        <span class="stock-pools__rank">{grouped_int(@index)}</span>
        <span>{@pool["venue"] || "Unknown venue"}</span>
      </th>
      <td data-label="Observed liquidity" class="market-comparison__amount">
        <strong>{format_liquidity(@pool["liquidity_usd"])}</strong>
      </td>
      <td data-label="Observed (UTC)">
        <span>
          <time
            :if={@valid_observed?}
            datetime={@observed_at |> String.replace_suffix(" UTC", "Z") |> String.replace(" ", "T")}
          >{String.replace_suffix(@observed_at, " UTC", "")}</time>
          <span :if={!@valid_observed?}>Date not available</span>
          <small :if={@pool["historical"]}>Historical</small>
        </span>
      </td>
      <td data-label={if @pool["kind"] == "v4", do: "Pool ID", else: "Pool address"}>
        <div class="stock-pools__ids">
          <.identifier
            value={@pool["identifier"]}
            id={"pool-#{@index}"}
            chain={@chain}
            kind={if @pool["kind"] == "v4", do: "id", else: "address"}
          />
          <div :if={@pool["kind"] == "v4"}>
            <small>PoolManager address</small>
            <.identifier value={@pool["manager"]} id={"manager-#{@index}"} chain={@chain} />
          </div>
        </div>
      </td>
      <td class="market-comparison__action">
        <a
          :if={@pool["buy_url"] && @pool["identifier"]}
          href={@pool["buy_url"]}
          aria-label={"View pool #{grouped_int(@index)} on #{@pool["venue"] || "external site"}"}
          target="_blank"
          rel="noopener noreferrer"
        >View pool <Regent.Icons.icon name="arrow-up-right" /></a>
      </td>
    </tr>
    """
  end

  attr :value, :string, default: nil
  attr :id, :string, required: true
  attr :chain, :atom, required: true
  attr :kind, :string, default: "address"

  defp identifier(assigns) do
    is_evm_addr? = valid_0x_address?(assigns.value)

    assigns =
      assign(assigns,
        display_label: format_identifier(assigns.value),
        resolved_kind: if(is_evm_addr?, do: assigns.kind, else: "id")
      )

    ~H"""
    <span class="upcoming-details__address">
      <Regent.Primitives.address
        :if={@value}
        id={"stock-#{@id}"}
        address={@value}
        label={@display_label}
        title={@value}
        chain={Atom.to_string(@chain)}
        kind={@resolved_kind}
        variant="short"
      />
      <span :if={!@value}>Not verified</span>
    </span>
    """
  end

  defp external(assigns),
    do: ~H|<a href={@href} target="_blank" rel="noopener noreferrer">{@label}</a>|

  defp format_liquidity(nil), do: "Unknown"
  defp format_liquidity(""), do: "Unknown"

  defp format_liquidity(val) when is_binary(val) do
    case Decimal.parse(String.trim(val)) do
      {d, ""} -> format_liquidity(d)
      _ -> "Unknown"
    end
  end

  defp format_liquidity(%Decimal{} = d) do
    rounded =
      if Decimal.gte?(Decimal.abs(d), Decimal.new("0.01")),
        do: Decimal.round(d, 2),
        else: Decimal.round(d, 4)

    UsdValue.dollars(rounded)
  end

  defp format_liquidity(val) when is_integer(val), do: val |> Decimal.new() |> format_liquidity()

  defp format_liquidity(val) when is_float(val),
    do: val |> Decimal.from_float() |> format_liquidity()

  defp format_liquidity(_), do: "Unknown"

  defp feed_note(%{feed_address: nil}), do: "No verified same-chain feed address is available."
  defp feed_note(%{availability: "available"}), do: "Current price is not checked here."
  defp feed_note(_), do: "Address identified; current price and token binding need verification."
end
