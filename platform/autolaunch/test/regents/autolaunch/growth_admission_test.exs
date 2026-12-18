defmodule Regents.Autolaunch.GrowthAdmissionTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO
  alias Mix.Tasks.Regents.Autolaunch.{BaseAdmissionBatch, VerifyBaseFeeds}
  alias Phoenix.LiveView.{AsyncResult, Socket}
  alias Regents.Autolaunch.Stocks.AdmissionBatch
  alias RegentsWeb.Autolaunch.{PortfolioLive, PublicDocuments, StockLive}

  @address "0x1111111111111111111111111111111111111111"
  @zero "0x0000000000000000000000000000000000000000"
  @now 1_800_000_000
  @product %{asset: "USDC", decimals: 6, chain_id: 8453, market: "Example vault", id: "usdc"}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)
    {:ok, _} = Application.ensure_all_started(:cachex)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(RegentsWeb.Endpoint),
      do: start_supervised!({RegentsWeb.Endpoint, server: false})

    :ok
  end

  defp feed(name),
    do: %{
      "name" => name,
      "proxyAddress" => @address,
      "decimals" => 8,
      "docs" => %{"assetClass" => "Equity"}
    }

  test "discovery returns canonical identities and respects observed liquidity" do
    mu =
      feed("Coinbase MU / USD")
      |> Map.delete("proxyAddress")
      |> Map.put("contractAddress", @address)

    pltr = feed("Coinbase PLTR")

    hits =
      AdmissionBatch.match_chainlink_feeds([
        pltr,
        mu,
        mu,
        feed("Coinbase NVDA"),
        feed("Coinbase ANT")
      ])

    assert Enum.sort(Enum.map(hits, & &1.symbol)) == ~w(MUc PLTRc)
    assert [deeper, shallower] = hits
    assert Decimal.gte?(deeper.liquidity_usd, shallower.liquidity_usd)
    assert Enum.all?(hits, &(&1.feed_address == @address and &1.symbol == &1.ticker <> "c"))
    assert Enum.all?(hits, &String.starts_with?(&1.stock_address, "0xb200"))
    assert Enum.any?(hits, &(&1.feed_name == "Coinbase MU / USD"))
  end

  test "crypto, non-dollar, malformed and non-equity entries cannot become matches" do
    entries = [
      feed("CBBTC / USD"),
      feed("CBETH / USD"),
      feed("Coinbase MU / EUR"),
      feed("MU / USD"),
      put_in(feed("Coinbase MU"), ["docs", "assetClass"], "Crypto"),
      nil,
      %{}
    ]

    assert AdmissionBatch.match_chainlink_feeds(entries) == []
  end

  test "an incorrect scale or invalid designated proxy excludes a feed" do
    good = feed("Coinbase MU")

    assert AdmissionBatch.match_chainlink_feeds([
             %{good | "decimals" => 18},
             %{good | "proxyAddress" => @zero},
             Map.merge(good, %{"proxyAddress" => "0x12", "contractAddress" => @address})
           ]) == []
  end

  defp hex(bytes), do: "0x" <> Base.encode16(bytes)

  defp rpc(opts) do
    price = Keyword.get(opts, :price, 10_839_000_000)
    updated = Keyword.get(opts, :updated, @now - 60)
    answered = Keyword.get(opts, :answered, 17)
    decimals = Keyword.get(opts, :decimals, 8)

    fn
      "0xfeaf968c" ->
        {:ok, hex(<<17::256, price::signed-256, updated::256, updated::256, answered::256>>)}

      "0x313ce567" ->
        {:ok, hex(<<decimals::256>>)}
    end
  end

  defp verify(opts), do: AdmissionBatch.verify_feed_round(@address, rpc: rpc(opts), now: @now)

  test "both ABI reads produce the exact positive dollar price and timestamp" do
    assert {:ok, round} = verify([])
    assert round.feed_address == @address
    assert round.decimals == 8
    assert Decimal.equal?(round.price_usd, "108.39")
    assert round.age_seconds == 60
    assert DateTime.to_unix(round.updated_at) == @now - 60
  end

  test "freshness includes the seventh day and respects a custom maximum" do
    assert {:ok, _} = verify(updated: @now - 604_800)
    assert {:error, :stale_round} = verify(updated: @now - 604_801)

    assert {:error, :stale_round} =
             AdmissionBatch.verify_feed_round(@address,
               rpc: rpc([]),
               now: @now,
               max_age_seconds: 59
             )
  end

  test "zero and negative signed answers cannot price a stock" do
    for price <- [0, -1], do: assert({:error, :invalid_price} == verify(price: price))
  end

  test "unsupported decimals are rejected even for a positive fresh round" do
    assert {:error, :unsupported_decimals} = verify(decimals: 18)
  end

  test "round identifiers and timestamps must describe a completed round" do
    for opts <- [[answered: 16], [updated: 0], [updated: @now + 1]],
        do: assert({:error, :malformed_response} == verify(opts))
  end

  test "wrong word count, invalid hex and RPC refusals are distinguishable" do
    for payload <- [
          "0x12",
          "0x" <> String.duplicate("ff", 161),
          "0x" <> String.duplicate("zz", 160),
          nil
        ] do
      assert {:error, :malformed_response} =
               AdmissionBatch.verify_feed_round(@address, rpc: fn _ -> {:ok, payload} end)
    end

    for selector <- ["0xfeaf968c", "0x313ce567"] do
      stub = fn
        ^selector -> {:error, :unavailable}
        other -> rpc([]).(other)
      end

      assert {:error, :rpc_error} = AdmissionBatch.verify_feed_round(@address, rpc: stub)
    end
  end

  test "invalid feed addresses never make an RPC call" do
    for address <- [@zero, "0x7", nil] do
      assert {:error, :invalid_address} =
               AdmissionBatch.verify_feed_round(address,
                 rpc: fn _ -> flunk("unexpected call") end
               )
    end
  end

  test "preflight keeps dated candidates separate from verified rounds and discoveries" do
    report = AdmissionBatch.preflight_report()
    assert report.launchpad != report.governance_safe
    assert Enum.map(report.ready_now, & &1.symbol) == ~w(ANTc CRCLc INTCc)

    assert Enum.all?(
             report.ready_now,
             &(&1.pool_address && &1.feed_address && &1.route_checklist != [])
           )

    assert length(report.awaiting_feed) >= 40
    refute Map.has_key?(report, :round_checks)

    checked =
      AdmissionBatch.preflight_report(rdd_entries: [feed("Coinbase MU")], rpc: rpc([]), now: @now)

    assert [%{symbol: "MUc"}] = checked.feed_matches
    assert Enum.map(checked.round_checks, & &1.symbol) == ~w(ANTc CRCLc INTCc MUc)
    assert Enum.all?(checked.round_checks, &(&1.status == :verified))
    assert checked.ready_now == report.ready_now
    assert checked.awaiting_feed == report.awaiting_feed
  end

  defp temp_path do
    path =
      Path.join(System.tmp_dir!(), "growth-admission-#{System.unique_integer([:positive])}.json")

    on_exit(fn -> File.rm(path) end)
    path
  end

  test "Safe export contains the requested transactions and confirms path and count" do
    path = temp_path()
    args = ["--out", path, "--routes", "ANTc=#{@address},INTCc=#{@address}"]
    output = capture_io(fn -> BaseAdmissionBatch.run(args) end)
    assert output =~ path
    assert output =~ "2 transactions"
    report = AdmissionBatch.preflight_report()

    assert %{"version" => "1.0", "chainId" => "8453", "transactions" => txs, "meta" => meta} =
             path |> File.read!() |> Jason.decode!()

    assert meta["createdFromSafeAddress"] == report.governance_safe

    assert Enum.map(txs, & &1["contractInputsValues"]["stock"]) ==
             Enum.map(Enum.take_every(report.ready_now, 2), & &1.stock_address)

    assert Enum.all?(txs, &(&1["value"] == "0" and &1["to"] == report.launchpad))
    assert_raise File.Error, fn -> BaseAdmissionBatch.run(args) end
  end

  test "offline verification task and preflight command print readable JSON" do
    path = temp_path()
    File.write!(path, Jason.encode!([feed("Coinbase AMD-USD")]))

    assert %{"feed_matches" => [%{"symbol" => "AMDc"}], "ready_rounds" => []} =
             capture_io(fn -> VerifyBaseFeeds.run(["--rdd-file", path]) end) |> Jason.decode!()

    assert %{"ready_now" => [%{"route_checklist" => [_ | _]} | _]} =
             capture_io(fn -> BaseAdmissionBatch.run(["--preflight"]) end) |> Jason.decode!()
  end

  test "live task requests Base's directory and reads every ready proxy without a database" do
    defaults = Req.default_options()
    on_exit(fn -> Req.default_options(defaults) end)
    ready = AdmissionBatch.candidates().ready_now
    addresses = Enum.map(ready, &String.downcase(&1.feed_address))
    round = rpc(updated: System.os_time(:second) - 10)

    Req.default_options(
      plug: fn
        %{method: "GET"} = conn ->
          assert conn.host == "reference-data-directory.vercel.app"
          assert conn.request_path == "/feeds-ethereum-mainnet-base-1.json"
          Req.Test.json(conn, [feed("Coinbase MU")])

        %{method: "POST"} = conn ->
          assert %{
                   "method" => "eth_call",
                   "params" => [%{"to" => address, "data" => selector}, "latest"]
                 } = conn.body_params

          assert address in addresses
          {:ok, value} = round.(selector)
          Req.Test.json(conn, %{jsonrpc: "2.0", id: 1, result: value})
      end
    )

    report = capture_io(fn -> VerifyBaseFeeds.run(["--verify-ready"]) end) |> Jason.decode!()
    assert Enum.map(report["ready_rounds"], & &1["feed_address"]) == addresses

    assert Enum.all?(
             report["ready_rounds"],
             &(&1["decimals"] == 8 and not Map.has_key?(&1, "error"))
           )

    assert [%{"symbol" => "MUc"}] = report["feed_matches"]
  end

  test "the dual-listed stock mount names its company and opposite chain" do
    {:ok, socket} = StockLive.mount(%{"symbol" => "NVDAc"}, %{}, socket())
    assert socket.assigns.page_title == "Trade NVDAc (NVIDIA Corporation) on Base"
    assert socket.assigns.page_description =~ "cross-chain spreads against Robinhood Chain"
  end

  test "the single-chain SGOV mount describes only its own venues" do
    {:ok, socket} = StockLive.mount(%{"symbol" => "SGOV"}, %{}, socket())

    assert socket.assigns.page_title ==
             "Trade SGOV (iShares 0-3 Month Treasury Bond ETF) on Robinhood Chain"

    assert socket.assigns.page_description ==
             "Trade SGOV on Robinhood Chain with live multi-venue quotes on Autolaunch."
  end

  test "pair metadata uses catalog symbols and the requested chain" do
    pair =
      PublicDocuments.trade_page(%{"chain" => "robinhood", "sell" => "usdg", "buy" => "sgov"})

    assert pair[:page_title] == "Trade USDG for SGOV on Robinhood Chain"
    assert pair[:page_description] =~ "USDG to SGOV on Robinhood Chain"
  end

  test "unsupported chains, wrong-chain assets and identical legs get the default metadata" do
    for {chain, sell, buy} <- [
          {"base", "USDG", "SGOV"},
          {"fake", "USDC", "NVDAc"},
          {"base", "USDC", "<script>"},
          {"base", "usdc", "USDC"},
          {"base", [], nil}
        ] do
      assert PublicDocuments.trade_page(%{"chain" => chain, "sell" => sell, "buy" => buy}) ==
               PublicDocuments.page("/autolaunch/trade")
    end
  end

  defp socket,
    do: %Socket{
      assigns: %{
        __changed__: %{},
        account_control: %{kind: :sign_in},
        access_context: nil,
        session_lease: nil
      }
    }

  defp html(rendered), do: rendered |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()

  defp summary(holdings, earn, rates \\ AsyncResult.ok(%{regent: Decimal.new(2)})) do
    html(PortfolioLive.summary(%{__changed__: %{}, holdings: holdings, earn: earn, rates: rates}))
  end

  defp position(position, idle \\ 0),
    do:
      {@product,
       {:ok, %{holding: %{position: position, usdc: idle}, terms: %{block: %{number: 1}}}}}

  test "priced portfolio adds held and staked tokens plus stablecoin deposits exactly once" do
    holding = %{
      held: "1.25",
      staked: "0.75",
      token: %{price_quote: "4.5", auction: %{kind: :agent, chain_id: 8453}}
    }

    holdings = AsyncResult.ok([holding, %{holding | token: nil}])
    earn = AsyncResult.ok([position({:held, 2_500_000})])
    result = summary(holdings, earn)
    assert result =~ "$20.50"
    assert result =~ ~s(inert class="portfolio__activation")

    active = summary(holdings, AsyncResult.ok([position({:held, 1}, 100)]))
    assert active =~ ~s(<p class="portfolio__activation">)
    refute active =~ ~s(inert class="portfolio__activation")
  end

  test "repeated vault observations count the newest wallet cash once and preserve both deposits" do
    older = position({:held, 1_000_000}, 8_000_000)
    {@product, {:ok, reading}} = position({:held, 2_000_000}, 3_000_000)
    newer = {%{@product | id: "another-vault"}, {:ok, put_in(reading.terms.block.number, 2)}}
    result = summary(AsyncResult.ok([]), AsyncResult.ok([older, newer]))
    assert result =~ "$6.00"
    assert result =~ ~s(<p class="portfolio__activation">)
    refute result =~ ~s(inert class="portfolio__activation")
  end

  test "loading, failed and unpriced reads cannot imply zero USD or an empty Earn account" do
    for {holdings, earn, label} <- [
          {AsyncResult.loading(), AsyncResult.loading(), "Reading balances…"},
          {AsyncResult.ok([%{token: nil}]), AsyncResult.ok([]), "No priced holdings yet"},
          {AsyncResult.ok([]), AsyncResult.ok([{@product, {:error, :offline}}]), "—"}
        ] do
      result = summary(holdings, earn)
      assert result =~ label
      refute result =~ "$0"
      assert result =~ ~s(inert class="portfolio__activation")
    end
  end

  test "only signed-in portfolio renders the summary and confirmed no-deposit nudge" do
    {:ok, mounted} = PortfolioLive.mount(%{}, %{}, socket())
    assigns = Map.put(mounted.assigns, :earn_positions, AsyncResult.ok([position(:none)]))
    signed_out = html(PortfolioLive.render(assigns))
    assert signed_out =~ "Sign in to see your portfolio"
    refute signed_out =~ "portfolio__summary"
    refute signed_out =~ "portfolio__activation"

    signed_in = html(PortfolioLive.render(%{assigns | account_control: %{kind: :signed_in}}))
    assert signed_in =~ "portfolio__summary"
    assert signed_in =~ ~s(<p class="portfolio__activation">)
    refute signed_in =~ ~s(inert class="portfolio__activation")
    assert signed_in =~ ~s(href="/autolaunch/earn")

    assert signed_in =~
             ~s(href="/autolaunch/trade?chain=robinhood&amp;sell=USDG&amp;buy=SGOV&amp;amount=100")
  end
end
