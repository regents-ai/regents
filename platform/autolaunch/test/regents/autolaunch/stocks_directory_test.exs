defmodule Regents.Autolaunch.Stocks.DirectoryTest do
  use ExUnit.Case, async: false

  alias Regents.Autolaunch.Stocks.{Directory, UpcomingCatalog}
  alias Regents.Autolaunch.Trade.Catalog

  setup do
    config = [
      autolaunch_base_deployment: "base",
      autolaunch_robinhood_deployment: "robinhood",
      autolaunch_base_covered_calls_deployment: "covered-calls"
    ]

    for {key, file} <- config do
      set(key, Application.app_dir(:regents, "priv/autolaunch/deployment/#{file}.json"))
    end

    set(:autolaunch_base_deployment_id, "base-mainnet")
    set(:prelaunch_read_only, true)
    set(:covered_calls, :on)
    :ok
  end

  test "all ten admitted Base stock tokens are exact eight-decimal Trade assets" do
    admitted =
      Enum.filter(
        UpcomingCatalog.stocks(),
        &(&1["section"] == "available" and &1["chain"] == "base")
      )

    assert length(admitted) == 10

    for row <- admitted do
      assert {:ok, %{category: "stock", decimals: 8} = asset} =
               Catalog.find_asset(:base, row["symbol"])

      assert asset.address == String.downcase(row["token_address"])
      assert {:ok, ^asset} = Catalog.find_asset(:base, row["token_address"])
    end
  end

  test "spot-only Base stocks are eligible for quotes while awaiting an oracle for launches" do
    for symbol <-
          ~w(NFLXc PLTRc RBLXc AMDc MUc LLYc PYPLc RDDTc HIMSc TTWOc ORCLc HOODc AVGOc BRK.Bc GMEc) do
      assert {:ok, stock} = Directory.show(symbol)
      assert stock.tradeable_now
      assert stock.trade_url == "/autolaunch/trade?chain=base&buy=#{symbol}"
      assert stock.availability == "feed_required"
      assert is_nil(stock.feed_address)
      assert is_nil(stock.launch_url)
    end
  end

  test "feed-backed MetaDEX Base soon stocks are tradeable while awaiting launchpad admission" do
    for symbol <- ~w(ANTc CRCLc INTCc) do
      assert {:ok, stock} = Directory.show(symbol)
      assert stock.availability == "soon"
      assert is_binary(stock.feed_address)
      assert stock.tradeable_now
      assert stock.trade_url == "/autolaunch/trade?chain=base&buy=#{symbol}"
      assert is_nil(stock.launch_url)
      assert {:ok, %{category: "stock", decimals: 8}} = Catalog.find_asset(:base, symbol)
    end
  end

  test "published stock pool addresses verify against the correct factory and spacing" do
    {:ok, %{stocks: rows}} = Directory.list_all(%{chain: "base"})

    meta_factory = "0x9cb220581b91b0c83223012fe69688b92ad07a76"
    v3_factory = "0xf8f2eb4940cfe7d13603dddd87f123820fc061ef"

    evidence =
      for row <- rows,
          pool <- row.pools,
          spacing = pool["tick_spacing"],
          do: {row.symbol, pool["factory"], spacing, pool["historical"]}

    assert Enum.all?(evidence, fn {_sym, factory, spacing, historical} ->
             factory in [meta_factory, v3_factory] and spacing in [1, 10] and historical == true
           end)

    meta_ten = for {symbol, ^meta_factory, 10, true} <- evidence, do: symbol
    v3_ten = for {symbol, ^v3_factory, 10, true} <- evidence, do: symbol
    v3_one = for {symbol, ^v3_factory, 1, true} <- evidence, do: symbol

    for required <-
          ~w(AAPLc AMZNc GOOGLc METAc MSFTc MSTRc NVDAc SNDKc SPCXc TSLAc ANTc CRCLc INTCc HIMSc TTWOc ORCLc HOODc AVGOc BRK.Bc GMEc) do
      assert required in meta_ten
    end

    assert Enum.sort(v3_ten) ==
             Enum.sort(
               ~w(AAPLc AMZNc GOOGLc METAc MSFTc MSTRc NVDAc SNDKc SPCXc TSLAc NFLXc PLTRc RBLXc AMDc MUc LLYc PYPLc RDDTc)
             )

    assert length(v3_one) == 18
    assert Enum.all?(v3_one, &(&1 not in v3_ten))
  end

  test "an unrelated V4 pool on the same stock retains its original evidence" do
    {:ok, row} = Directory.show("NVDAc")
    v4 = Enum.find(row.pools, &(&1["kind"] == "v4"))
    assert v4["venue"] == "uniswap v4"
    refute Map.has_key?(v4, "tick_spacing")
  end

  test "a missing token or missing supported pool cannot enter the trade catalog" do
    for symbol <- ~w(COINc CLSKc IONQc ASTSc MARAc RIOTc ADIc ISRGc NEMc) do
      assert {:error, :unknown_asset} = Catalog.find_asset(:base, symbol)
      assert {:ok, stock} = Directory.show(symbol)
      refute stock.tradeable_now
      assert is_nil(stock.trade_url)
    end

    for excluded <- ~w(WWc OPENc PTONc NVAXc KSSc) do
      assert {:error, :stock_not_found} = Directory.show(excluded)
      assert {:error, :unknown_asset} = Catalog.find_asset(:base, excluded)
    end
  end

  test "no duplicate symbol or token address in either chain's swap selector" do
    for chain <- [:base, :robinhood] do
      assets = Catalog.assets(chain)
      assert length(assets) == Catalog.chain_info(chain).asset_count
      assert Enum.uniq_by(assets, &String.downcase(&1.symbol)) == assets
      assert Enum.uniq_by(assets, & &1.address) == assets
    end
  end

  test "all includes the complete snapshot, one record per chain and ticker" do
    assert {:ok, %{stocks: rows, count: count, snapshot_date: date}} =
             Directory.list_all(%{"chain" => "all", "availability" => "all"})

    assert {:ok, _} = Date.from_iso8601(date)
    assert count == length(UpcomingCatalog.stocks())
    assert count == length(rows)
    assert Enum.uniq_by(rows, &{&1.chain, &1.symbol}) == rows
  end

  test "list without limit or cursor returns the full unpaginated directory unchanged" do
    params = %{"chain" => "all", "availability" => "all"}
    assert {:ok, full} = Directory.list(params)
    assert {:ok, ^full} = Directory.list_all(params)
    assert Map.keys(full) |> Enum.sort() == [:count, :snapshot_date, :stocks]
    assert full.count == length(UpcomingCatalog.stocks())
  end

  test "limit and cursor page through every record exactly once" do
    expected_total = length(UpcomingCatalog.stocks())

    {:ok, first_page} = Directory.list(%{"limit" => "40"})
    assert first_page.count == 40
    assert first_page.total_count == expected_total
    assert first_page.pagination == %{limit: 40, cursor: "0", next_cursor: "40", has_more: true}

    {:ok, cursor_only} = Directory.list(%{"cursor" => "0"})
    assert cursor_only.pagination.limit == 100

    all_pages =
      Stream.unfold("0", fn
        nil ->
          nil

        cursor ->
          {:ok, page} = Directory.list(%{"limit" => "40", "cursor" => cursor})
          {page.stocks, page.pagination.next_cursor}
      end)
      |> Enum.concat()

    assert length(all_pages) == expected_total
    assert Enum.uniq_by(all_pages, &{&1.chain, &1.symbol}) == all_pages
  end

  test "list filters intersect chain, search words and launch status" do
    assert {:ok, %{stocks: [%{symbol: "NVDAc"}]}} =
             Directory.list(%{
               "chain" => "base",
               "q" => "NVIDIA   base",
               "availability" => "available"
             })

    assert {:ok, %{stocks: []}} =
             Directory.list(%{chain: :base, q: "NVIDIA", availability: :soon})
  end

  test "search supports pasted token addresses" do
    {:ok, record} = Directory.show("AAPL")

    assert {:ok, %{stocks: [^record]}} =
             Directory.list(%{"q" => String.upcase(record.token_address)})
  end

  test "directory accepts atom and HTTP parameter spellings equivalently" do
    assert Directory.list(%{chain: :robinhood, availability: :soon, q: "coIn"}) ==
             Directory.list(%{"chain" => "robinhood", "availability" => "soon", "q" => "coIn"})
  end

  test "empty results remain a successful public read" do
    assert {:ok, %{count: 0, stocks: []}} = Directory.list(%{q: "never-a-real-symbol-here"})
  end

  test "unknown chains and availability values are rejected instead of widening the result" do
    assert {:error, :invalid_chain} = Directory.list(%{chain: "mainnet"})
    assert {:error, :invalid_availability} = Directory.list(%{availability: "admitted"})
  end

  test "unexpected fields, invalid pagination, and structured query values are refused" do
    assert {:error, :invalid_query} = Directory.list(%{"q" => %{"like" => "AAPL"}})
    assert {:error, :invalid_query} = Directory.list(%{"bogus" => "1"})
    assert {:error, :invalid_query} = Directory.list(%{"limit" => "0"})
    assert {:error, :invalid_query} = Directory.list(%{"limit" => "101"})
    assert {:error, :invalid_query} = Directory.list(%{"limit" => "abc"})
    assert {:error, :invalid_query} = Directory.list(%{"cursor" => "-1"})
    assert {:error, :invalid_query} = Directory.list(%{"cursor" => "not-a-cursor"})
    assert {:error, :invalid_query} = Directory.list([])
  end

  test "detail matches its list entry including historical evidence and pool observation time" do
    assert {:ok, stock} = Directory.show("  nvDAc ")
    assert {:ok, %{stocks: [^stock]}} = Directory.list(%{chain: :base, q: "nvdac"})
    assert [%{"historical" => true, "observed_at" => date} | _] = stock.pools
    assert String.starts_with?(date, "2026-11-")
  end

  test "unknown and blank detail identifiers cannot resolve another asset" do
    for symbol <- ["", "  ", "USDC", "AAPLc/../../", nil, 1] do
      assert {:error, :stock_not_found} = Directory.show(symbol)
    end
  end

  test "sibling links go both ways and preserve the chain-specific identifier" do
    assert {:ok, base} = Directory.show("NVDAc")
    assert {:ok, hood} = Directory.show(base.sibling.symbol)
    assert base.sibling == %{chain: hood.chain, symbol: hood.symbol, url: hood.url}
    assert hood.sibling == %{chain: base.chain, symbol: base.symbol, url: base.url}
    refute String.downcase(base.token_address) == String.downcase(hood.token_address)
  end

  test "a single-chain issuer has no invented counterpart" do
    assert {:ok, %{sibling: nil}} = Directory.show("SGOV")
  end

  test "Robinhood research pools alone cannot open an undeployed stock route" do
    assert {:ok, stock} = Directory.show("NFLX")
    assert stock.pools != []
    refute stock.tradeable_now
    assert stock.sibling.symbol == "NFLXc"
  end

  test "disabled trading on one chain preserves the directory and the other chain's trade link" do
    Application.delete_env(:regents, :autolaunch_robinhood_deployment)
    assert {:ok, %{tradeable_now: false, trade_url: nil}} = Directory.show("AMZN")
    assert {:ok, %{tradeable_now: true}} = Directory.show("AMZNc")
  end

  test "covered call access requires the deployed market's chain and token address" do
    assert {:ok, %{covered_calls_available: true}} = Directory.show("AMZNc")
    assert {:ok, %{covered_calls_available: false}} = Directory.show("AMZN")
    assert {:ok, %{covered_calls_available: false}} = Directory.show("AAPLc")
    Application.put_env(:regents, :covered_calls, :off)
    assert {:ok, %{covered_calls_available: false}} = Directory.show("AMZNc")
  end

  test "covered call access recognizes every deployed market, not only the first" do
    {:ok, amzn} = Directory.show("AMZNc")
    {:ok, nvda} = Directory.show("NVDAc")

    path =
      Path.join(
        System.tmp_dir!(),
        "covered-calls-multi-#{System.unique_integer([:positive])}.json"
      )

    File.write!(
      path,
      Jason.encode!(%{
        chain_id: 8453,
        markets: [
          %{
            symbol: "AMZNc",
            stock: amzn.token_address,
            contract: "0xee5b494b7974fea38add81a92ea3c794adb8dde6",
            feed: "0x06a8e4b3abb3b7543d8396fb2b763d22820cb295"
          },
          %{
            symbol: "NVDAc",
            stock: nvda.token_address,
            contract: "0x1111111111111111111111111111111111111111",
            feed: "0x2222222222222222222222222222222222222222"
          }
        ]
      })
    )

    on_exit(fn -> File.rm(path) end)
    set(:autolaunch_base_covered_calls_deployment, path)

    assert {:ok, %{covered_calls_available: true}} = Directory.show("AMZNc")
    assert {:ok, %{covered_calls_available: true}} = Directory.show("NVDAc")
    assert {:ok, %{covered_calls_available: false}} = Directory.show("AAPLc")
  end

  test "prelaunch mode closes creation links even for listed stocks" do
    assert {:ok, %{availability: "available", launch_url: nil}} = Directory.show("AMZNc")
  end

  test "an open launch link requires the cached admission for this exact token and chain" do
    {:ok, _apps} = Application.ensure_all_started(:cachex)
    cache = Regents.Autolaunch.Stocks.Assets.cache()
    unless Process.whereis(cache), do: start_supervised!({Cachex, name: cache})
    Cachex.clear!(cache)
    {:ok, apple} = Directory.show("AAPLc")
    {:ok, amazon} = Directory.show("AMZNc")

    rows = [
      %{chain_id: 8453, address: apple.token_address, admitted: true},
      %{chain_id: 8453, address: amazon.token_address, admitted: false}
    ]

    {:ok, true} = Cachex.put(cache, 8453, rows)
    {:ok, true} = Cachex.put(cache, 4663, [])

    set(
      :autolaunch_base_stocks_deployment,
      Application.app_dir(:regents, "priv/autolaunch/deployment/base-stocks.json")
    )

    set(:stock_list_kept_ms, 60_000)
    Application.put_env(:regents, :prelaunch_read_only, false)
    assert {:ok, stock} = Directory.show("AAPLc")
    assert URI.parse(stock.launch_url).path == "/autolaunch/create"

    assert stock.launch_url |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query() ==
             %{"stock_chain" => "base", "stock" => apple.token_address}

    assert {:ok, %{launch_url: nil}} = Directory.show("AMZNc")
    assert {:ok, %{launch_url: nil}} = Directory.show("AAPL")
  end

  defp set(key, value) do
    original = Application.fetch_env(:regents, key)
    Application.put_env(:regents, key, value)

    on_exit(fn ->
      case original do
        {:ok, previous} -> Application.put_env(:regents, key, previous)
        :error -> Application.delete_env(:regents, key)
      end
    end)
  end
end
