defmodule RegentsWeb.Autolaunch.Components.HomeStocks do
  @moduledoc false
  use Phoenix.Component

  alias Regents.Autolaunch.MarketIntelligence
  alias Regents.Autolaunch.Stocks.Directory
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, StockSelect}
  alias RegentsWeb.Autolaunch.UsdValue

  @fresh_ms :timer.minutes(2)

  def list do
    {:ok, %{stocks: stocks}} = Directory.list_all()

    stocks
    |> Enum.sort_by(&{is_nil(&1.trade_url), &1.availability != "available", &1.ticker, &1.chain})
    |> Enum.map(fn stock ->
      stock
      |> Map.take([:symbol, :name, :chain, :url, :trade_url])
      |> Map.put(:has_pool?, stock.pools != [] and is_binary(stock.token_address))
    end)
  end

  def spread_leader do
    now = System.system_time(:millisecond)
    snapshot = MarketIntelligence.snapshot(live?: false)

    for(
      %{observed_at: %DateTime{} = at, spread_bps: bps} = row <- snapshot[:spreads] || [],
      is_integer(bps),
      age = now - DateTime.to_unix(at, :millisecond),
      age >= 0 and age < @fresh_ms,
      do: row
    )
    |> Enum.max_by(&abs(&1.spread_bps), fn -> nil end)
  end

  def prices({:ok, %{block: block, prices: prices}}) when map_size(prices) > 0 do
    # Leave headroom for the next 30-second refresh before the two-minute cutoff.
    if (System.system_time(:second) - block.timestamp) in 0..80 do
      %{block: block, time: DateTime.from_unix!(block.timestamp), prices: prices}
    else
      :unavailable
    end
  end

  def prices(_), do: :unavailable

  defp lookup(%{prices: prices}, stock), do: prices[stock.symbol]
  defp lookup(_, _), do: nil

  defp price_status(%{has_pool?: false}, _), do: {"No pool", "No pricing pool in the directory"}
  defp price_status(_, :loading), do: {"Loading…", "Checking the latest block"}

  defp price_status(_, :unavailable),
    do: {"Offline", "Network prices are temporarily unavailable"}

  defp price_status(_, _), do: {"No price", "No current price from a pool with active liquidity"}

  defp spot_price(price) do
    UsdValue.dollars(if Decimal.lt?(price, 1), do: price, else: Decimal.round(price, 2))
  end

  defp venue("aerodrome" <> _), do: "Aerodrome"
  defp venue("Aerodrome" <> _), do: "Aerodrome"
  defp venue("Uniswap V4" <> _), do: "Uniswap v4"
  defp venue(name), do: String.capitalize(name)

  attr :stocks, :list, required: true
  attr :prices, :map, required: true

  def picker(assigns) do
    ~H"""
    <section
      id="home-stocks"
      class="home-stocks"
      aria-labelledby="home-stocks-title"
      phx-hook=".StockPicker"
    >
      <div class="home-stocks__heading">
        <h2 id="home-stocks-title">Onchain stocks</h2>
        <.link href="/autolaunch/stocks">
          {if length(@stocks) > 1,
            do: "View all #{AutolaunchHelpers.grouped_int(length(@stocks))}",
            else: "All stocks"}
          <Regent.Icons.icon name="arrow-right" />
        </.link>
      </div>
      <form
        id="home-stock-filters"
        phx-update="ignore"
        role="search"
        action="/autolaunch/stocks"
        method="get"
        aria-label="Find a stock"
      >
        <label class="home-stocks__search">
          <Regent.Icons.icon name="search" />
          <input
            id="home-stock-search"
            name="q"
            type="search"
            placeholder="Search by name or ticker"
            aria-label="Search by name or ticker"
            aria-controls="home-stock-table"
            autocomplete="off"
            enterkeyhint="search"
          />
        </label>
        <fieldset>
          <legend class="visually-hidden">Network</legend>
          <label :for={{key, name} <- [{"", "All"}, {"base", "Base"}, {"robinhood", "Robinhood"}]}>
            <input type="radio" name="chain" value={key} checked={key == ""} class="visually-hidden" />
            <span>
              <span :if={key != ""} aria-hidden="true">
                <AutolaunchHelpers.chain_icon chain={if key == "base", do: :base, else: :robinhood} />
              </span>
              {name}
            </span>
          </label>
        </fieldset>
      </form>
      <div id="home-stock-scroll" role="region" aria-label="Stock results" tabindex="0">
        <table id="home-stock-table" aria-labelledby="home-stocks-title">
          <thead>
            <tr>
              <th scope="col">Stock</th>
              <th scope="col" class="home-stocks__network">Network</th>
              <th scope="col" class="home-stocks__venue">Exchange</th>
              <th scope="col" class="home-stocks__price">Spot price</th>
              <th scope="col" class="home-stocks__action">
                <span class="visually-hidden">Action</span>
              </th>
            </tr>
          </thead>
          <tbody>
            <tr :for={stock <- @stocks} :key={{stock.chain, stock.symbol}} data-chain={stock.chain}>
              <% snapshot = @prices[stock.chain] %>
              <% quote = lookup(snapshot, stock) %>
              <% network = String.capitalize(stock.chain) %>
              <th scope="row">
                <.link
                  href={stock.url}
                  class="home-stocks__identity"
                  title={"#{stock.symbol} · #{stock.name}"}
                >
                  <StockSelect.stock_logo stock={stock} />
                  <span>
                    <strong>{stock.symbol}</strong>
                    <small dir="auto">{stock.name}</small>
                  </span>
                </.link>
              </th>
              <td class="home-stocks__network">
                <span>
                  <span aria-hidden="true">
                    <AutolaunchHelpers.chain_icon chain={
                      if stock.chain == "base", do: :base, else: :robinhood
                    } />
                  </span>
                  {network}
                </span>
              </td>
              <td class="home-stocks__venue">
                <span :if={quote}>{venue(quote.venue)}</span>
              </td>
              <td class="home-stocks__price">
                <%= if quote do %>
                  <data
                    value={Decimal.to_string(quote.price, :normal)}
                    data-pool={quote.pool}
                    dir="ltr"
                    title={"#{venue(quote.venue)} · #{stock.symbol} / #{if stock.chain == "base", do: "USDC", else: "USDG"}"}
                  >
                    {spot_price(quote.price)}
                  </data>
                <% else %>
                  <% {label, reason} = price_status(stock, snapshot) %>
                  <span title={reason}>{label}</span>
                <% end %>
              </td>
              <td class="home-stocks__action">
                <.link
                  href={stock.trade_url || stock.url}
                  aria-label={
                    if stock.trade_url,
                      do: "Trade #{stock.symbol} on #{network}",
                      else: "View #{stock.symbol} on #{network}"
                  }
                  class={stock.trade_url && "home-stocks__trade"}
                >
                  {if stock.trade_url, do: "Trade", else: "Details"}
                  <Regent.Icons.icon name="arrow-right" />
                </.link>
              </td>
            </tr>
          </tbody>
        </table>
        <p class="home-stocks__empty" hidden={@stocks != []}>
          {if @stocks == [],
            do: "No stocks are listed yet.",
            else: "No stocks match. Try another name or network."}
        </p>
      </div>
      <div class="home-stocks__foot">
        <span role="status" aria-live="polite"></span>
        <div class="home-stocks__sources">
          <span
            :for={{key, text} <- [{"base", "Base · USDC"}, {"robinhood", "Robinhood · USDG"}]}
            :if={@prices[key]}
            data-source={key}
          >
            {text}
            <%= case @prices[key] do %>
              <% %{block: block, time: time} -> %>
                <time
                  data-block={block.number}
                  data-hash={block.hash}
                  datetime={DateTime.to_iso8601(time)}
                >{Calendar.strftime(
                  time,
                  "%H:%M:%S UTC"
                )}</time>
              <% :loading -> %>
                Loading…
              <% :unavailable -> %>
                Prices unavailable
            <% end %>
          </span>
        </div>
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".StockPicker">
        export default {
          mounted() {
            const form = this.el.querySelector("form")
            const scroll = this.el.querySelector("#home-stock-scroll")
            this.filter = () => {
              const query = form.elements.q.value.trim().toLowerCase()
              const chain = form.elements.chain.value
              for (const source of this.el.querySelectorAll("[data-source]")) {
                source.hidden = !!chain && source.dataset.source !== chain
              }
              let count = 0
              let priced = 0
              for (const row of this.el.querySelectorAll("tbody tr")) {
                const label = row.querySelector("th").textContent.toLowerCase()
                row.hidden = (chain && row.dataset.chain !== chain) || !label.includes(query)
                if (!row.hidden) {
                  count++
                  if (row.querySelector("data")) priced++
                }
              }
              this.el.querySelector(".home-stocks__empty").hidden = count > 0
              const status = this.el.querySelector('[role="status"]')
              const total = count.toLocaleString() + (count === 1 ? " listing" : " listings")
              const summary = total + (priced ? " · " + priced.toLocaleString() + " priced" : "")
              if (status.textContent !== summary) status.textContent = summary
            }
            form.oninput = () => {
              this.filter()
              scroll.scrollTop = 0
            }
            form.onsubmit = event => {
              event.preventDefault()
              this.el.querySelector("tbody tr:not([hidden]) td:last-child a")?.focus()
            }
            this.filter()
          },
          updated() { this.filter() }
        }
      </script>
    </section>
    """
  end
end
