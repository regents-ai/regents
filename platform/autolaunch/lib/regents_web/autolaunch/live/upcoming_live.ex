defmodule RegentsWeb.Autolaunch.UpcomingLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [grouped_int: 1, pluralize: 3, stock_identity: 1]

  import RegentsWeb.Autolaunch.Components.StockSelect, only: [stock_logo: 1]
  alias Regents.Autolaunch.Stocks.{Directory, UpcomingCatalog}
  alias RegentsWeb.Autolaunch.{BreakUiFixtures, StockLive}

  @column_page_size 25

  @impl true
  def mount(params, _session, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params)

    if BreakUiFixtures.active?(break_mode) do
      {:ok,
       socket
       |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/stocks"))
       |> assign(break_ui_mode: break_mode, spreads: %{}, column_limits: %{})}
    else
      {:ok,
       socket
       |> StockLive.subscribe_spreads()
       |> StockLive.assign_spreads()
       |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/stocks"))
       |> assign(break_ui_mode: :demo, column_limits: %{})}
    end
  end

  @impl true
  def handle_params(params, _uri, socket) do
    query = UpcomingCatalog.filters(params)
    break_mode = BreakUiFixtures.resolve_mode(params, socket.assigns)

    if BreakUiFixtures.active?(break_mode) do
      %{stocks: raw_stocks, spreads: spreads} = BreakUiFixtures.upcoming(break_mode)
      filters = Map.merge(%{q: "", chain: "", availability: ""}, query)

      stocks =
        Enum.filter(raw_stocks, fn s ->
          q = String.downcase(filters.q)

          (q == "" or
             String.contains?(
               String.downcase("#{s.symbol} #{s.name} #{s.token_address}"),
               q
             )) and
            (filters.chain == "" or s.chain == filters.chain) and
            (filters.availability == "" or s.availability == filters.availability)
        end)

      {:noreply,
       assign(socket,
         break_ui_mode: break_mode,
         spreads: spreads,
         filters: filters,
         query: query,
         groups: Enum.group_by(stocks, &{&1.availability, &1.chain}),
         count: length(stocks)
       )}
    else
      {:ok, %{stocks: stocks, count: count}} = Directory.list_all(query)

      {:noreply,
       assign(socket,
         filters: Map.merge(%{q: "", chain: "", availability: ""}, query),
         query: query,
         groups: Enum.group_by(stocks, &{&1.availability, &1.chain}),
         count: count
       )}
    end
  end

  @impl true
  def handle_event("filter", params, socket),
    do:
      {:noreply,
       push_patch(socket, to: ~p"/autolaunch/stocks?#{UpcomingCatalog.filters(params)}")}

  def handle_event("show_more_column", %{"column" => col_id}, socket) when is_binary(col_id) do
    limits =
      Map.update(
        socket.assigns[:column_limits] || %{},
        col_id,
        @column_page_size * 2,
        &(&1 + @column_page_size)
      )

    {:noreply, assign(socket, :column_limits, limits)}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  @impl true
  def handle_info(:stock_spreads_updated, socket) do
    if BreakUiFixtures.active?(socket.assigns[:break_ui_mode]),
      do: {:noreply, socket},
      else: {:noreply, StockLive.assign_spreads(socket)}
  end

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
            maxlength="80"
            placeholder="Name, ticker or address"
          />
        </label>
        <.filter_select
          :for={
            {label, name, opts} <- [
              {"Network", "chain",
               [{"", "All networks"}, {"base", "Base"}, {"robinhood", "Robinhood"}]},
              {"Availability", "availability",
               [
                 {"", "All stocks"},
                 {"available", "Available to Pair"},
                 {"soon", "Soon Available"},
                 {"feed_required", "Feed Required"}
               ]}
            ]
          }
          label={label}
          name={name}
          opts={opts}
          value={@filters[String.to_existing_atom(name)]}
        />
        <noscript><button class="rg-button" type="submit">Search</button></noscript>
        <.link
          inert={@filters.q == "" and @filters.chain == "" and @filters.availability == ""}
          patch={~p"/autolaunch/stocks"}
        >Reset</.link>
      </form>
      <p id="stock-directory-count" role="status">
        {if @count == 0,
          do: "No stocks match these filters.",
          else:
            "#{RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_int(@count)} #{if @count == 1, do: "stock", else: "stocks"}"}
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
            limit={Map.get(@column_limits || %{}, "upcoming-#{stage}-#{chain}", 25)}
          />
        </div>
      </section>
    </div>
    """
  end

  defp filter_select(assigns) do
    ~H"""
    <label>
      <span>{@label}</span>
      <span class="rg-select">
        <select name={@name}>
          <option :for={{val, text} <- @opts} value={val} selected={@value == val}>{text}</option>
        </select>
      </span>
    </label>
    """
  end

  defp column(assigns) do
    limit = Map.get(assigns, :limit, @column_page_size)
    visible = Enum.take(assigns.stocks, limit)
    assigns = assign(assigns, visible_stocks: visible, total_stocks: length(assigns.stocks))

    ~H"""
    <section class={"upcoming-column upcoming-column--#{@chain}"} aria-labelledby={@id}>
      <h3 id={@id}><span>{@name}</span><span>{grouped_int(@total_stocks)}</span></h3>
      <ul class="upcoming-column__stocks">
        <li :for={stock <- @visible_stocks}>
          <.link
            navigate={~p"/autolaunch/stocks/#{stock.symbol}?#{@query}"}
            class="upcoming-stock"
            aria-label={"#{stock.symbol} on #{@name}: stock details"}
          >
            <.stock_logo stock={%{symbol: stock.symbol}} />
            <span class="stock-select__symbol" title={stock.symbol}>{stock.symbol}</span>
            <span class="stock-select__name" title={stock.name}>{stock.name}</span>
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
      <div :if={@total_stocks > length(@visible_stocks)} class="upcoming__more market-list__more">
        <p>
          Showing 1–{grouped_int(length(@visible_stocks))} of {grouped_int(@total_stocks)} {pluralize(
            @total_stocks,
            "stock",
            "stocks"
          )}.
        </p>
        <Regent.Primitives.button
          type="button"
          variant="secondary"
          phx-click="show_more_column"
          phx-value-column={@id}
        >
          Show more
        </Regent.Primitives.button>
      </div>
    </section>
    """
  end
end
