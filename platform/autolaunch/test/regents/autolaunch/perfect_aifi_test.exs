defmodule Regents.Autolaunch.PerfectAifiTest do
  use ExUnit.Case, async: false

  alias Regents.Autolaunch.MarketIntelligence
  alias Regents.Autolaunch.Stocks.{AdmissionBatch, UpcomingCatalog}
  alias Regents.Autolaunch.Trade.{Catalog, Spreads, StockPool}
  alias RegentsWeb.{Endpoint, Router}

  @tickers ~w(AAPL AMD AMZN CRCL GME GOOGL INTC META MSFT MSTR MU NVDA PLTR SNDK SPCX TSLA)
  @at ~U[2026-11-30 21:00:00Z]
  @origin "https://regents.sh"
  @cache :autolaunch_market_intelligence
  @entry %{
    symbol: "ANTc",
    stock_address: "0xb20000000000000000000016e38fd364d271ba28",
    route_address: "0x1111111111111111111111111111111111111111"
  }

  setup_all do
    Application.ensure_all_started(:phoenix)
    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Endpoint),
      do: start_supervised!({Endpoint, server: false})
    Application.ensure_all_started(:cachex)
    :ok
  end

  test "the complete paired catalog scans both venues and isolates a missing quote" do
    assert Enum.map(Catalog.stock_pairs(), & &1.ticker) == @tickers
    tasks = start_supervised!(Task.Supervisor)

    read = fn params ->
      {:ok, buy} = Catalog.find_asset(params.chain, params.buy)
      {:ok, sell} = Catalog.find_asset(params.chain, params.sell)

      {:ok,
       %{
         buy: buy,
         sell: sell,
         amount_in: 100 * 10 ** sell.decimals,
         best: %{amount_out: 10 ** buy.decimals},
         block: %{number: 1, hash: "0x01", timestamp: System.system_time(:second)}
       }}
    end

    assert {:ok, %{spreads: rows, errors: []}} = Spreads.scan(%{}, read, tasks)
    assert Enum.map(rows, & &1.ticker) == @tickers
    assert Enum.all?(rows, &(&1.spread_bps == 0 and &1.cheaper_chain == "parity"))

    partial = fn
      %{buy: "MUc"} -> {:ok, %{best: nil}}
      params -> read.(params)
    end

    assert {:ok, %{spreads: [%{ticker: "PLTR"}], errors: [missing]}} =
             Spreads.scan(%{symbols: "muc,PLTR,MU"}, partial, tasks)

    assert {missing.ticker, missing.chain, missing.reason,
            missing.available_quote.robinhood.stock.symbol} ==
             {"MU", "base", "invalid_quote", "MU"}
  end

  test "spread magnitude and exact decimal APYs determine rank, with deterministic ties" do
    snapshot = %{
      observed_at: @at,
      spreads: [
        spread("NVDA", 42, "robinhood"),
        spread("MU", -60, "base"),
        spread("AMD", 42, "robinhood"),
        spread("GME", 0, "parity")
      ],
      earn_leaders: [
        yield_row("low", "5.10000000000000001"),
        yield_row("high", "5.10000000000000002")
      ]
    }

    [largest, amd, nvda, parity, high, low] = MarketIntelligence.feed_items(@origin, snapshot)
    assert largest.title =~ "-60 bps (cheaper on Base)"
    assert largest.url == @origin <> "/autolaunch/trade?chain=base&buy=MUc"
    assert largest.content_text =~ "$138.50"
    assert largest.content_text =~ "$137.92"
    assert largest.tags == ["Spread", "Stocks"]
    assert {amd._autolaunch.ticker, nvda._autolaunch.spread_bps} == {"AMD", 42}
    assert nvda.url == @origin <> "/autolaunch/trade?chain=robinhood&buy=NVDA"
    assert parity.title =~ "0 bps (equal prices)"
    assert high.title == "Aave V3 USDC on Base: 5.10000000000000002% APY"
    assert low.tags == ["Yield", "Earn"]
    assert low.url == @origin <> "/autolaunch/earn"
    assert high.date_published == "2026-11-30T21:00:00Z"
  end

  test "compounding conventions stay visible when ranking the live Earn readings" do
    basis = Map.delete(yield_row("annual", nil), :apy_percent)

    nominal =
      Map.merge(basis, %{kind: "aave_v3", rate_now: %{ray: Integer.to_string(5 * 10 ** 25)}})

    vault = Map.merge(basis, %{id: "vault", kind: "erc4626", rate_now: %{yearly_percent: "6.00"}})
    snapshot = %{earn_leaders: [vault, nominal, yield_row("reported", "5.14")]}
    assert [quoted, estimated, annualized] = MarketIntelligence.feed_items(@origin, snapshot)
    assert quoted.title =~ "5.14% APY"
    assert estimated.title =~ "5.12% estimated APY (daily compounding)"
    assert annualized._autolaunch.annual_rate_percent == "6.00"
    refute Map.has_key?(annualized._autolaunch, :apy_percent)
  end

  test "missing and malformed sources leave valid readings usable" do
    assert MarketIntelligence.feed_items(@origin, nil) == []
    assert MarketIntelligence.feed_items(@origin, %{}) == []

    invalid = [
      nil,
      %{},
      %{spread("MU", 0, "parity") | base_price_usd: "0"},
      %{spread("MU", 5, "base") | robinhood_price_usd: :unknown}
    ]

    snapshot = %{
      spreads: invalid,
      earn_leaders: [nil, yield_row("bad", "NaN"), yield_row("good", 0)],
      auctions: "unknown",
      covered_calls: nil,
      observed_at: "yesterday"
    }

    assert [item] = MarketIntelligence.feed_items(@origin, snapshot)
    refute Map.has_key?(item, :date_published)
    assert item._autolaunch.apy_percent == "0"
    assert MarketIntelligence.rfc2822(nil) == nil

    assert MarketIntelligence.rfc2822("2026-11-30T16:00:00-05:00") ==
             "Mon, 30 Nov 2026 21:00:00 +0000"
  end

  test "offline reads tolerate a stopped cache and a cold cache" do
    if Process.whereis(@cache) do
      Cachex.clear!(@cache)
    else
      assert %{spreads: [], observed_at: nil} = MarketIntelligence.snapshot()
      start_supervised!({Cachex, name: @cache})
    end

    assert %{spreads: [], earn_leaders: []} = MarketIntelligence.snapshot(live?: false)
    assert Cachex.get!(@cache, :snapshot) == nil
  end

  test "a cold live read shares the completed snapshot when all markets are offline" do
    for key <- [
          :autolaunch_base_deployment,
          :autolaunch_robinhood_deployment,
          :earn,
          :covered_calls
        ] do
      original = Application.fetch_env(:regents, key)
      Application.delete_env(:regents, key)

      on_exit(fn ->
        if match?({:ok, _}, original), do: Application.put_env(:regents, key, elem(original, 1))
      end)
    end

    unless Process.whereis(@cache), do: start_supervised!({Cachex, name: @cache})
    Cachex.clear!(@cache)

    unless Process.whereis(Regents.Autolaunch.TaskSupervisor),
      do: start_supervised!({Task.Supervisor, name: Regents.Autolaunch.TaskSupervisor})

    MarketIntelligence.snapshot()

    assert {:ok, %{observed_at: %DateTime{}, spreads: [], earn_leaders: []} = cached} =
             Cachex.fetch(@cache, :snapshot, fn -> {:ignore, :missing} end)

    assert MarketIntelligence.snapshot(live?: false) == cached
  end

  test "JSON and RSS lead with the same dated, escaped market observations" do
    unless Process.whereis(@cache), do: start_supervised!({Cachex, name: @cache})
    Cachex.clear!(@cache)

    snapshot = %{
      observed_at: @at,
      spreads: [spread("NVDA", 42, "robinhood")],
      earn_leaders: [yield_row("aave", "5.12")],
      auctions: [
        %{id: "auction", title: "A & B <offer>\x01", state: "active"},
        %{id: "ended", title: "Ended", state: "graduated"}
      ],
      covered_calls: [%{symbol: "AMZNc", id: 17}]
    }

    Cachex.put!(@cache, :snapshot, snapshot)
    assert MarketIntelligence.snapshot(live?: false) == snapshot

    feed = get("/api/v1/autolaunch/feed.json") |> Jason.decode!()
    assert feed["version"] == "https://jsonfeed.org/version/1.1"
    assert [spread, vault, auction, call | static] = feed["items"]
    assert spread["_autolaunch"]["spread_bps"] == 42
    assert vault["tags"] == ["Yield", "Earn"]
    assert auction["title"] == "A & B <offer>\x01"
    assert call["url"] =~ "/api/v1/autolaunch/covered-calls/AMZNc"
    assert Enum.any?(static, &("Automation" in &1["tags"]))
    ids = Enum.map(feed["items"], & &1["id"])
    assert Enum.uniq(ids) == ids

    rss = get("/autolaunch/feed.xml")

    parser = """
    import json, sys, xml.etree.ElementTree as ET
    root = ET.fromstring(sys.argv[1])
    print(json.dumps([root.tag, root.get("version"), [e.text for e in root.findall("./channel/item/guid")],
                      [e.text for e in root.findall("./channel/item/pubDate")]]))
    """

    {parsed, 0} = System.cmd("python3", ["-c", parser, rss])
    assert ["rss", "2.0", ^ids, dates] = Jason.decode!(parsed)
    # Live observations carry the snapshot's time; the static catalog keeps its
    # committed release date instead of looking fresh on every poll.
    assert {live, catalog} = Enum.split(dates, 4)
    assert live == List.duplicate("Mon, 30 Nov 2026 21:00:00 +0000", 4)
    assert catalog != [] and Enum.uniq(catalog) == ["Mon, 30 Nov 2026 00:00:00 +0000"]
    assert rss =~ "<lastBuildDate>Mon, 30 Nov 2026 21:00:00 +0000</lastBuildDate>"

    assert rss =~ "A &amp; B &lt;offer&gt;"
    assert rss =~ "<category>Spread</category><category>Stocks</category>"
    refute rss =~ "\x01"
  end

  test "all five setup cards point their copy buttons at usable snippets" do
    html = get("/autolaunch/agents")
    {:ok, doc} = Floki.parse_document(html)
    cards = Floki.find(doc, ".agent-setup article")

    assert Enum.map(cards, &(Floki.find(&1, "h3") |> Floki.text())) ==
             [
               "Claude Desktop / Claude Code",
               "Codex",
               "Cursor",
               "OpenClaw / Agent Skill",
               "regents-cli"
             ]

    snippets =
      for button <- Floki.find(cards, "button.rg-copy") do
        [target] = Floki.attribute(button, "data-copy-target")
        [code] = Floki.find(doc, "#" <> target)
        Floki.text(code)
      end

    url = @origin <> "/mcp/autolaunch"
    assert Enum.count(snippets, &String.starts_with?(&1, "{")) == 2

    for config <- snippets, String.starts_with?(config, "{") do
      assert Jason.decode!(config)["mcpServers"]["autolaunch"]["url"] == url
    end

    assert "claude mcp add --transport http autolaunch #{url}" in snippets
    assert "codex mcp add autolaunch --url #{url}" in snippets
    assert "[mcp_servers.autolaunch]\nurl = \"#{url}\"" in snippets
    assert "curl -fsSL #{@origin}/autolaunch/skill.md" in snippets

    bundle = get("/autolaunch/automations/cross-chain-stock-spread-watch.md")
    assert bundle =~ "`15 */4 * * *` (UTC)"
    refute bundle =~ "--json --json"

    assert Enum.any?(
             snippets,
             &String.ends_with?(&1, "/automations/cross-chain-stock-spread-watch.md")
           )

    assert Enum.any?(
             snippets,
             &String.ends_with?(
               &1,
               "regents call autolaunch_opportunities --scope autolaunch --json"
             )
           )
  end

  test "only non-admitted verified pools qualify, ordered by observed dollar liquidity" do
    candidates = AdmissionBatch.candidates()
    assert Enum.map(candidates.ready_now, & &1.symbol) == ~w(ANTc CRCLc INTCc)
    assert length(candidates.awaiting_feed) == 46
    assert Enum.all?(candidates.awaiting_feed, &is_nil(&1.feed_address))

    eligible =
      for %{"chain" => "base", "section" => section} = row <- UpcomingCatalog.stocks(),
          section != "available",
          StockPool.verified(row) != [],
          do: row["symbol"]

    assert Enum.sort(Enum.map(candidates.ready_now ++ candidates.awaiting_feed, & &1.symbol)) ==
             Enum.sort(eligible)

    for group <- [candidates.ready_now, candidates.awaiting_feed] do
      assert Enum.sort_by(group, & &1.liquidity_usd, {:desc, Decimal}) == group
    end

    refute "COINc" in eligible
  end

  test "the unsigned import fixes the chain, Safe, launchpad, ABI and order" do
    second = %{
      @entry
      | symbol: "CRCLc",
        stock_address: "0xb20000000000000000000019f6e7c675b73c2e4d"
    }

    assert {:ok, batch} = AdmissionBatch.safe_batch([@entry, second], now: @at)
    assert batch["version"] == "1.0"
    assert batch["createdAt"] == DateTime.to_unix(@at, :millisecond)
    assert batch["chainId"] == "8453"
    assert batch["meta"]["createdFromSafeAddress"] == "0x9fa152b0eadbfe9a7c5c0a8e1d11784f22669a3e"
    assert batch["meta"]["txBuilderVersion"] == "1.16.5"

    for {tx, entry} <- Enum.zip(batch["transactions"], [@entry, second]) do
      stock = String.replace_prefix(entry.stock_address, "0x", "")
      route = String.replace_prefix(entry.route_address, "0x", "")

      assert tx["data"] ==
               "0xf6f19fe1" <>
                 String.pad_leading(stock, 64, "0") <> String.pad_leading(route, 64, "0")

      assert tx["to"] == "0x1db36b3bd9ec61c54b06a753fec0b425237d7e7c"
      assert tx["value"] == "0"

      assert tx["contractInputsValues"] == %{
               "stock" => entry.stock_address,
               "route" => entry.route_address
             }

      assert tx["contractMethod"]["name"] == "admitStock"
      assert Enum.map(tx["contractMethod"]["inputs"], & &1["type"]) == ~w(address address)
    end

    assert length(batch["transactions"]) == 2
  end

  test "invalid inputs fail the entire batch" do
    zero = "0x" <> String.duplicate("0", 40)
    assert {:error, :empty_batch} = AdmissionBatch.safe_batch([])

    for field <- [:stock_address, :route_address],
        bad <- [
          zero,
          nil,
          "0xb200",
          @entry.stock_address <> "f",
          "0x" <> String.duplicate("g", 40)
        ] do
      assert {:error, :invalid_address} =
               AdmissionBatch.safe_batch([@entry, Map.put(@entry, field, bad)])
    end

    assert {:error, :duplicate_stock} =
             AdmissionBatch.safe_batch([
               @entry,
               %{@entry | stock_address: String.upcase(@entry.stock_address)}
             ])

    assert {:error, :same_stock_and_route} =
             AdmissionBatch.safe_batch([%{@entry | route_address: @entry.stock_address}])

    assert {:error, :non_coinbase_b20_stock} =
             AdmissionBatch.safe_batch([
               %{@entry | stock_address: "0x" <> String.duplicate("2", 40)}
             ])

    assert {:error, _} = AdmissionBatch.safe_batch([nil])
  end

  defp spread(ticker, bps, chain),
    do: %{
      ticker: ticker,
      spread_bps: bps,
      cheaper_chain: chain,
      base_price_usd: "138.50",
      robinhood_price_usd: "137.92"
    }

  defp yield_row(id, apy),
    do: %{id: id, protocol: "Aave V3", asset: "USDC", chain: "Base", apy_percent: apy}

  defp get(path) do
    conn =
      Plug.Test.conn(:get, path)
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.fetch_query_params()
      |> Plug.Conn.put_private(:phoenix_endpoint, Endpoint)
      |> Router.call(Router.init([]))

    assert conn.status == 200
    conn.resp_body
  end
end
