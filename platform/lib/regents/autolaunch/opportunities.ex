defmodule Regents.Autolaunch.Opportunities do
  @moduledoc false
  alias Regents.Autolaunch.Automations
  alias Regents.Autolaunch.Earn.Catalog, as: EarnCatalog
  alias Regents.Autolaunch.Exposure.Deployment, as: Exposure
  alias Regents.Autolaunch.HomeMarket
  alias Regents.Autolaunch.Stocks.Directory
  alias Regents.Autolaunch.Trade.{Catalog, Strategy}

  def list do
    {:ok, %{stocks: stocks, snapshot_date: date}} = Directory.list_all()

    items = [
      earn(),
      trades(stocks, "base"),
      trades(stocks, "robinhood"),
      pairs(stocks),
      item(
        "stock_spreads",
        "/autolaunch/trade#spreads",
        Catalog.stock_pairs(),
        ~s(regents call autolaunch_trade_spreads --scope autolaunch --input '{"amount":"100"}' --json),
        "autolaunch_trade_spreads",
        %{amount: "100"}
      ),
      item(
        "strategies",
        "/autolaunch/trade#strategy",
        Strategy.goals(),
        ~s(regents call autolaunch_strategy_plan --scope autolaunch --input '{"goal":"optimize_yield","amount":"100"}' --json),
        "autolaunch_strategy_plan",
        %{goal: "optimize_yield", amount: "100"}
      ),
      automations(),
      covered_calls(stocks),
      exposure(),
      auctions()
    ]

    {:ok,
     %{
       generated_at: DateTime.to_iso8601(DateTime.utc_now(:second)),
       stock_snapshot_date: date,
       stream_url: "/api/v1/autolaunch/stream",
       opportunities: items
     }}
  end

  defp automations do
    {:ok, %{automations: schedules}} = Automations.list()

    links =
      [
        %{title: "RSS", url: "/autolaunch/feed.xml"},
        %{title: "JSON Feed", url: "/api/v1/autolaunch/feed.json"}
      ] ++
        Enum.map(schedules, &%{title: &1.title, url: &1.bundle_url})

    item(
      "automations",
      "/autolaunch/trade#automations",
      links,
      "regents call autolaunch_automations --scope autolaunch --json",
      "autolaunch_automations",
      %{}
    )
  end

  defp earn do
    products =
      Enum.map(
        EarnCatalog.available_products(),
        &Map.take(&1, [:id, :chain_id, :asset, :market, :protocol])
      )

    item(
      "earn",
      "/autolaunch/earn",
      products,
      "regents call earn_products --scope autolaunch --json",
      "earn_products",
      %{}
    )
    |> availability(EarnCatalog.enabled?())
  end

  defp trades(stocks, chain) do
    assets =
      for stock <- stocks,
          stock.chain == chain and stock.tradeable_now,
          do: Map.take(stock, [:symbol, :token_address, :trade_url])

    item(
      "trade_" <> chain,
      "/autolaunch/trade?chain=" <> chain,
      assets,
      "regents call autolaunch_trade_assets --scope autolaunch -a chain=" <> chain <> " --json",
      "autolaunch_trade_assets",
      %{chain: chain}
    )
  end

  defp pairs(stocks) do
    tradeable = for stock <- stocks, stock.tradeable_now, into: MapSet.new(), do: stock.symbol

    pairs =
      for %{chain: "base", sibling: %{} = peer} = stock <- stocks do
        %{
          base: stock.symbol,
          robinhood: peer.symbol,
          base_tradeable_now: stock.tradeable_now,
          robinhood_tradeable_now: MapSet.member?(tradeable, peer.symbol),
          base_url: stock.url,
          robinhood_url: peer.url
        }
      end

    item(
      "stock_pairs",
      "/autolaunch/stocks",
      pairs,
      "regents call autolaunch_stocks --scope autolaunch --json",
      "autolaunch_stocks",
      %{}
    )
  end

  defp covered_calls(stocks) do
    markets = for stock <- stocks, stock.covered_calls_available, do: stock.symbol

    case markets do
      [symbol | _] ->
        item(
          "covered_calls",
          "/autolaunch/stock/covered-call",
          markets,
          "regents call covered_call_book --scope autolaunch -a symbol=" <> symbol <> " --json",
          "covered_call_book",
          %{symbol: symbol}
        )

      [] ->
        item(
          "covered_calls",
          "/autolaunch/stocks?chain=base",
          [],
          "regents call autolaunch_stocks --scope autolaunch -a chain=base --json",
          "autolaunch_stocks",
          %{chain: "base"}
        )
        |> availability(false)
    end
  end

  defp exposure do
    series =
      case Exposure.current() do
        {:ok, deployment} -> deployment.series
        _off -> []
      end

    item(
      "exposure",
      "/autolaunch/stock/isolated-afters",
      series,
      "regents call autolaunch_after_hour_stocks_list --scope autolaunch --json",
      "autolaunch_after_hour_stocks_list",
      %{}
    )
    |> availability(Exposure.enabled?())
  end

  defp auctions do
    filter = %{state: "active", sort: "ending"}
    # The public directory also runs without a database. An unknown listing is
    rows =
      with true <- Regents.Runtime.repo_started?(),
           {:ok, auctions} <- HomeMarket.auctions(filter, 5) do
        Enum.map(auctions, &Map.take(&1, [:id, :chain_id, :token_symbol, :title]))
      else
        _unavailable -> nil
      end

    item(
      "auctions",
      "/autolaunch/auctions?state=active",
      rows,
      "regents call autolaunch_auctions --scope autolaunch -a state=active -a sort=ending --json",
      "autolaunch_auctions",
      filter
    )
  end

  defp item(category, url, entries, cli, tool, args) do
    %{
      category: category,
      url: url,
      entries: entries,
      status: status(entries),
      cli: cli,
      mcp: %{name: tool, arguments: args}
    }
  end

  defp availability(item, true), do: item
  defp availability(item, false), do: %{item | status: "disabled"}
  defp status(nil), do: "unavailable"
  defp status([]), do: "empty"
  defp status(_entries), do: "available"
end
