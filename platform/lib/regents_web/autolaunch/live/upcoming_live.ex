defmodule RegentsWeb.Autolaunch.UpcomingLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [stock_identity: 1]
  import RegentsWeb.Autolaunch.Components.StockSelect, only: [stock_logo: 1]

  alias Regents.Autolaunch.Stocks.{Directory, UpcomingCatalog}
  alias RegentsWeb.Autolaunch.Components.HomeProducts
  alias RegentsWeb.Autolaunch.StockLive

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> StockLive.subscribe_spreads()
     |> StockLive.assign_spreads()
     |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/stocks"))}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    query = UpcomingCatalog.filters(params)
    {:ok, %{stocks: stocks, count: count}} = Directory.list_all(query)

    {:noreply,
     assign(socket,
       filters: Map.merge(%{q: "", chain: "", availability: ""}, query),
       query: query,
       groups: Enum.group_by(stocks, &{&1.availability, &1.chain}),
       count: count
     )}
  end

  @impl true
  def handle_event("filter", params, socket),
    do:
      {:noreply,
       push_patch(socket, to: ~p"/autolaunch/stocks?#{UpcomingCatalog.filters(params)}")}

  @impl true
  def handle_info(:stock_spreads_updated, socket),
    do: {:noreply, StockLive.assign_spreads(socket)}

  def handle_info(_, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <div class="fact-page upcoming">
      <header class="autolaunch-heading">
        <h1>Onchain Stocks</h1>
      </header>

      <form
        id="stock-directory-filters"
        class="upcoming__filters"
        phx-change="filter"
        phx-submit="filter"
        action={~p"/autolaunch/stocks"}
        method="get"
      >
        <label>
          <span>Search stocks</span>
          <input
            phx-debounce="200"
            type="search"
            name="q"
            value={@filters.q}
            placeholder="Name, ticker or address"
          />
        </label>
        <label>
          <span>Network</span>
          <span class="rg-select">
            <select name="chain">
              <option
                :for={
                  {val, label} <- [{"", "All networks"}, {"base", "Base"}, {"robinhood", "Robinhood"}]
                }
                value={val}
                selected={@filters.chain == val}
              >
                {label}
              </option>
            </select>
          </span>
        </label>
        <label>
          <span>Availability</span>
          <span class="rg-select">
            <select name="availability">
              <option
                :for={
                  {val, label} <- [
                    {"", "All stocks"},
                    {"available", "Available to Pair"},
                    {"soon", "Soon Available"},
                    {"feed_required", "Feed Required"}
                  ]
                }
                value={val}
                selected={@filters.availability == val}
              >
                {label}
              </option>
            </select>
          </span>
        </label>
        <noscript><button class="rg-button" type="submit">Search</button></noscript>
        <.link
          inert={@filters.q == "" and @filters.chain == "" and @filters.availability == ""}
          patch={~p"/autolaunch/stocks"}
        >Reset</.link>
      </form>
      <p id="stock-directory-count" role="status">
        {if @count == 0,
          do: "No stocks match these filters.",
          else: "#{@count} #{if @count == 1, do: "stock", else: "stocks"}"}
      </p>

      <section
        :for={
          {stage, label} <- [
            {"available", "Available to pair"},
            {"soon", "Soon available"},
            {"feed_required", "Feed required"}
          ]
        }
        :if={Map.has_key?(@groups, {stage, "base"}) or Map.has_key?(@groups, {stage, "robinhood"})}
        class="fact-page__section"
        aria-labelledby={"upcoming-" <> stage}
      >
        <h2 id={"upcoming-" <> stage}>{label}</h2>
        <div class="upcoming__columns">
          <.column
            :for={{chain, name} <- [base: "Base", robinhood: "Robinhood"]}
            :if={stocks = @groups[{stage, Atom.to_string(chain)}]}
            id={"upcoming-#{stage}-#{chain}"}
            chain={chain}
            name={name}
            query={@query}
            stocks={stocks}
            spreads={@spreads}
          />
        </div>
      </section>

      <HomeProducts.product_cards
        launches_open={!Regents.Autolaunch.Prelaunch.read_only?()}
        only={~w(memestock calls)}
      />
    </div>
    """
  end

  defp column(assigns) do
    ~H"""
    <section class={"upcoming-column upcoming-column--#{@chain}"} aria-labelledby={@id}>
      <h3 id={@id}><span>{@name}</span><span>{length(@stocks)}</span></h3>
      <ul class="upcoming-column__stocks">
        <li :for={stock <- @stocks}>
          <.link
            navigate={~p"/autolaunch/stocks/#{stock.symbol}?#{@query}"}
            class="upcoming-stock"
            aria-label={"#{stock.symbol} on #{@name}: stock details"}
          >
            <.stock_logo stock={%{symbol: stock.symbol}} />
            <span class="stock-select__symbol">{stock.symbol}</span>
            <span class="stock-select__name">{stock.name}</span>
            <.stock_identity :if={stock.token_address} chain={@chain} />
            <span :if={!stock.token_address} class="stock-select__identity">{@name} · Pending verification</span>
          </.link>
          <.link
            :if={stock.tradeable_now}
            navigate={
              ~p"/autolaunch/trade?#{[chain: @chain, sell: StockLive.stable(@chain), buy: stock.symbol]}"
            }
            class="upcoming-stock__trade"
            aria-label={"Trade #{stock.symbol} on #{@name}"}
          >Trade {stock.symbol}</.link>
          <div
            :if={(stock.trade_url && @spreads[stock.symbol]) || stock.launch_url}
            class="upcoming-stock__actions"
          >
            <.link
              :if={badge = stock.trade_url && @spreads[stock.symbol]}
              navigate={badge[:url] || stock.trade_url}
              class="stock-spread"
              title={badge.title}
            >{badge.label}</.link>
            <.link
              :if={stock.launch_url}
              navigate={stock.launch_url}
              aria-label={"Launch a memestock paired with #{stock.symbol}"}
            >Launch</.link>
          </div>
        </li>
      </ul>
    </section>
    """
  end
end
