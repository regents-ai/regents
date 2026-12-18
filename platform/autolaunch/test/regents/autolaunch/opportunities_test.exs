defmodule Regents.Autolaunch.OpportunitiesTest do
  use ExUnit.Case, async: false

  alias Regents.Autolaunch.{Automations, Opportunities}
  alias Regents.Autolaunch.Stocks.Directory

  test "radar dates generation separately from pool research" do
    assert {:ok, radar} = Opportunities.list()
    assert {:ok, timestamp, 0} = DateTime.from_iso8601(radar.generated_at)
    assert abs(DateTime.diff(timestamp, DateTime.utc_now())) < 10
    assert {:ok, _date} = Date.from_iso8601(radar.stock_snapshot_date)
  end

  test "radar offers separate trading, spread, strategy and automation reads" do
    {:ok, %{opportunities: items}} = Opportunities.list()

    assert Enum.sort(Enum.map(items, & &1.category)) ==
             ~w(auctions automations covered_calls earn exposure stock_pairs stock_spreads strategies trade_base trade_robinhood)

    assert Enum.all?(
             items,
             &(String.starts_with?(&1.url, "/autolaunch/") and is_map(&1.mcp.arguments))
           )
  end

  test "each trading radar entry points to the matching stock and chain in the directory" do
    {:ok, %{opportunities: items}} = Opportunities.list()

    for chain <- ~w(base robinhood) do
      item = Enum.find(items, &(&1.category == "trade_" <> chain))
      {:ok, %{stocks: stocks}} = Directory.list_all(%{chain: chain})
      expected = Enum.filter(stocks, & &1.tradeable_now)

      assert item.entries ==
               Enum.map(expected, &Map.take(&1, [:symbol, :token_address, :trade_url]))

      assert item.mcp == %{name: "autolaunch_trade_assets", arguments: %{chain: chain}}
    end
  end

  test "cross-chain radar names each pair once, with working detail links in both directions" do
    {:ok, %{opportunities: items}} = Opportunities.list()
    pairs = Enum.find(items, &(&1.category == "stock_pairs")).entries
    assert Enum.uniq_by(pairs, & &1.base) == pairs

    pair = Enum.find(pairs, &(&1.base == "AAPLc"))

    assert %{
             robinhood: "AAPL",
             base_url: "/autolaunch/stocks/AAPLc",
             robinhood_url: "/autolaunch/stocks/AAPL"
           } = pair

    assert {:ok, %{tradeable_now: tradeable}} = Directory.show("AAPL")
    assert pair.robinhood_tradeable_now == tradeable
  end

  test "an unavailable auction listing is distinguishable from a listing with no bids" do
    {:ok, %{opportunities: items}} = Opportunities.list()
    auctions = Enum.find(items, &(&1.category == "auctions"))
    assert %{mcp: %{arguments: %{sort: "ending", state: "active"}}} = auctions

    if is_nil(Process.whereis(Regents.Repo)) do
      assert %{entries: nil, status: "unavailable"} = auctions
    else
      assert is_list(auctions.entries)
      assert auctions.status in ["empty", "available"]
    end
  end

  test "all schedules have distinct identifiers and UTC cron expressions" do
    assert {:ok, %{timezone: "UTC", automations: jobs}} = Automations.list()

    assert Enum.sort(Enum.map(jobs, & &1.id)) ==
             ~w(after-hours-exposure-watch auction-and-launch-scout auction-graduation-scout base-robinhood-stock-monitor base-wallet-health-and-yield-watch covered-call-friday-roll cross-chain-stock-spread-watch daily-yield-rebalance sgov-treasury-park)

    assert Enum.all?(jobs, &(length(String.split(&1.cron)) == 5 and &1.cadence != ""))
    assert Enum.find(jobs, &(&1.id == "covered-call-friday-roll")).cron == "0 17 * * 5"
  end

  test "scheduled stock monitor requests the same company on both chains" do
    {:ok, %{automations: jobs}} = Automations.list()
    monitor = Enum.find(jobs, &(&1.id == "base-robinhood-stock-monitor"))
    assert monitor.cli == "regents call autolaunch_stocks --scope autolaunch -a q=NVDA --json"
    assert monitor.mcp == monitor.webmcp
    assert {:ok, %{stocks: matches}} = Directory.list(monitor.mcp.arguments)
    assert Enum.sort(Enum.map(matches, & &1.symbol)) == ["NVDA", "NVDAc"]
  end

  test "every playbook is read-only and requires owner review before any signature" do
    {:ok, %{automations: jobs}} = Automations.list()

    assert Enum.all?(jobs, fn job ->
             !String.contains?(job.cli, [" prepare", " launch ", " settle", " sign "]) and
               Enum.any?(job.safety_checklist, &String.contains?(&1, "owner review"))
           end)
  end

  test "playbooks preserve the distinct installed browser and hosted tool identifiers" do
    {:ok, %{automations: jobs}} = Automations.list()
    earn = Enum.find(jobs, &(&1.id == "daily-yield-rebalance"))
    calls = Enum.find(jobs, &(&1.id == "covered-call-friday-roll"))
    assert {earn.mcp.name, earn.webmcp.name} == {"earn_products", "autolaunch_earn_products"}

    assert {calls.mcp.name, calls.webmcp.name} ==
             {"covered_call_book", "autolaunch_covered_call_listings"}

    assert calls.mcp.arguments == calls.webmcp.arguments
  end

  test "opportunity discovery links each UTC schedule to its own portable bundle" do
    {:ok, %{opportunities: items}} = Opportunities.list()
    {:ok, %{automations: jobs}} = Automations.list()
    links = Enum.find(items, &(&1.category == "automations")).entries
    assert %{title: "RSS", url: "/autolaunch/feed.xml"} in links
    assert %{title: "JSON Feed", url: "/api/v1/autolaunch/feed.json"} in links

    for job <- jobs do
      assert %{title: job.title, url: job.bundle_url} in links
      assert job.id == job.slug
      assert job.timezone == "UTC"
      assert job.arguments == job.mcp.arguments
      assert {:ok, markdown} = Automations.bundle(job.slug <> ".md")
      assert markdown =~ job.instructions
      assert Enum.all?(job.safety_checklist, &String.contains?(markdown, &1))
    end
  end

  test "only the exact published filename selects an automation" do
    for filename <- [
          "../daily-yield-rebalance.md",
          "%2e%2e%2fdaily-yield-rebalance.md",
          "/daily-yield-rebalance.md",
          "daily-yield-rebalance.md/",
          nil
        ] do
      assert :error == Automations.bundle(filename)
    end
  end
end
