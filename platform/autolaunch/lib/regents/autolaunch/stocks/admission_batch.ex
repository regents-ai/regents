defmodule Regents.Autolaunch.Stocks.AdmissionBatch do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.LabAbi
  alias Regents.Autolaunch.Stocks.UpcomingCatalog
  alias Regents.Autolaunch.Trade.StockPool

  @deployment Application.app_dir(:regents, "priv/autolaunch/deployment/base-stocks.json")
  @external_resource @deployment
  @manifest @deployment |> File.read!() |> Jason.decode!()
  @launchpad @manifest["addresses"]["launchpad"]
  @governance_safe @manifest["addresses"]["governance_safe"]
  @chain_id Integer.to_string(Map.fetch!(@manifest, "chain_id"))
  @inputs [
    %{"internalType" => "address", "name" => "stock", "type" => "address"},
    %{"internalType" => "address", "name" => "route", "type" => "address"}
  ]
  @max_age 604_800
  @coinbase_usd ~r/\ACoinbase ([A-Z0-9.]{1,12})(?: \/ USD|-USD)?\z/
  @checklist [
    "Confirm the stock and USDC addresses, pool bytecode, tick spacing and current liquidity on Base.",
    "Confirm the feed prices this Coinbase stock in USD. Verify its latest round and eight decimals.",
    "Check the route bytecode and its stock, pool and oracle bindings. Confirm the stock still needs admission.",
    "Simulate admitStock(stock, route) from the governance Safe on Base (8453). Review the launchpad, calldata and zero value before signing."
  ]

  def candidates do
    rows =
      for %{"chain" => "base", "section" => section} = stock <- UpcomingCatalog.stocks(),
          section != "available",
          [_ | _] = verified <- [StockPool.verified(stock)],
          stock_address = Address.normalize!(stock["token_address"]),
          String.starts_with?(stock_address, "0xb200") do
        pools = Map.new(verified)

        deepest =
          stock["pools"]
          |> Enum.filter(&Map.has_key?(pools, &1["identifier"]))
          |> Enum.max_by(&Decimal.new(&1["liquidity_usd"]), Decimal)

        %{
          symbol: stock["symbol"],
          ticker: stock["ticker"],
          stock_address: stock_address,
          feed_address: stock["feed_address"],
          feed_status: stock["feed_status"],
          pool_address: deepest["identifier"],
          observed_at: deepest["observed_at"],
          liquidity_usd: Decimal.new(deepest["liquidity_usd"])
        }
      end

    {ready, awaiting} =
      rows
      |> Enum.sort_by(& &1.symbol)
      |> Enum.sort_by(& &1.liquidity_usd, {:desc, Decimal})
      |> Enum.split_with(&match?({:ok, _}, Address.normalize(&1.feed_address)))

    %{
      ready_now: ready,
      awaiting_feed: awaiting,
      launchpad: @launchpad,
      governance_safe: @governance_safe
    }
  end

  def match_chainlink_feeds(entries), do: match_entries(entries, candidates().awaiting_feed)

  def verify_feed_round(feed_address, opts \\ []) do
    case Address.normalize(feed_address) do
      {:ok, addr} -> read_round(addr, opts)
      :error -> {:error, :invalid_address}
    end
  end

  def preflight_report(opts \\ []) do
    c = candidates()
    ready = Enum.map(c.ready_now, &Map.put(&1, :route_checklist, @checklist))

    report =
      Map.merge(c, %{
        ready_now: ready,
        runbook: [
          "Discover new feeds with mix regents.autolaunch.verify_base_feeds --rdd-file PATH (omit --rdd-file for the live Base directory).",
          "Run mix regents.autolaunch.verify_base_feeds --verify-ready to check all catalog-ready rounds on Base.",
          "Complete the route checklist for each selected stock. Stop on any failed or missing check.",
          "Export reviewed routes with mix regents.autolaunch.base_admission_batch --routes SYMBOL=ROUTE --out PATH. Import the unsigned JSON into the named governance Safe to simulate and review."
        ]
      })

    report =
      if e = opts[:rdd_entries],
        do: Map.put(report, :feed_matches, match_entries(e, c.awaiting_feed)),
        else: report

    if opts[:rpc] do
      rows = ready ++ Map.get(report, :feed_matches, [])
      Map.put(report, :round_checks, Enum.map(rows, &round_check(&1, opts)))
    else
      report
    end
  end

  def safe_batch(entries, opts \\ [])
  def safe_batch([], _), do: {:error, :empty_batch}

  def safe_batch([_ | _] = entries, opts) do
    with {:ok, now} <- timestamp(opts),
         {:ok, txs} <- transactions(entries, MapSet.new(), []) do
      {:ok,
       %{
         "version" => "1.0",
         "chainId" => @chain_id,
         "createdAt" => DateTime.to_unix(now, :millisecond),
         "meta" => %{
           "name" => "Autolaunch Base Memestock Admission Batch",
           "description" =>
             "Admit the listed Base stock tokens with their operator-supplied routes.",
           "txBuilderVersion" => "1.16.5",
           "createdFromSafeAddress" => @governance_safe
         },
         "transactions" => txs
       }}
    end
  end

  def safe_batch(_, _), do: {:error, :invalid_batch}

  defp timestamp([]), do: {:ok, DateTime.utc_now()}
  defp timestamp([{:now, %DateTime{} = now}]), do: {:ok, now}
  defp timestamp(_), do: {:error, :invalid_options}
  defp transactions([], _, acc), do: {:ok, Enum.reverse(acc)}

  defp transactions([%{symbol: sym, stock_address: stk, route_address: rt} | rest], seen, acc)
       when is_binary(sym) and byte_size(sym) > 0 do
    with {:ok, stk} <- normalize_address(stk), {:ok, rt} <- normalize_address(rt) do
      cond do
        not String.starts_with?(stk, "0xb200") -> {:error, :non_coinbase_b20_stock}
        stk == rt -> {:error, :same_stock_and_route}
        MapSet.member?(seen, stk) -> {:error, :duplicate_stock}
        true -> transactions(rest, MapSet.put(seen, stk), [transaction(stk, rt) | acc])
      end
    else
      :error -> {:error, :invalid_address}
    end
  end

  defp transactions(_, _, _), do: {:error, :invalid_entry}
  defp normalize_address("0X" <> hex), do: Address.normalize("0x" <> hex)
  defp normalize_address(addr), do: Address.normalize(addr)

  defp transaction(stk, rt) do
    "0x" <> args = LabAbi.encode_values(@inputs, [stk, rt])

    %{
      "to" => @launchpad,
      "value" => "0",
      "data" => LabAbi.selector("admitStock(address,address)") <> args,
      "contractMethod" => %{"inputs" => @inputs, "name" => "admitStock", "payable" => false},
      "contractInputsValues" => %{"stock" => stk, "route" => rt}
    }
  end

  defp match_entries(entries, awaiting) do
    feeds =
      for %{"name" => name} = e <- entries,
          is_binary(name),
          [_, ticker] <- [Regex.run(@coinbase_usd, name)],
          equity?(Map.get(e, "docs")),
          Map.get(e, "decimals", 8) in [8, "8"],
          {:ok, addr} <- [Address.normalize(e["proxyAddress"] || e["contractAddress"])],
          do: {ticker, name, addr}

    by_ticker = Enum.group_by(Enum.uniq(feeds), &elem(&1, 0))

    for %{feed_address: nil} = row <- awaiting,
        {ticker, name, addr} <- Map.get(by_ticker, row.ticker, []) do
      row
      |> Map.take([:symbol, :stock_address, :liquidity_usd])
      |> Map.merge(%{ticker: ticker, feed_name: name, feed_address: addr})
    end
  end

  defp equity?(%{"assetClass" => c}), do: c in ~w(Equity equity Equities equities)
  defp equity?(d), do: is_nil(d) or is_map(d)

  defp read_round(addr, opts) do
    rpc = Keyword.get(opts, :rpc, &Rpc.request("eth_call", [%{to: addr, data: &1}, "latest"], []))
    now = Keyword.get(opts, :now, System.os_time(:second))

    with {:ok, payload} <- read_hex(rpc, "0xfeaf968c", 160),
         {:ok, <<dec::256>>} <- read_hex(rpc, "0x313ce567", 32),
         :ok <- if(dec == 8, do: :ok, else: {:error, :unsupported_decimals}),
         {:ok, ans, upd} <-
           valid_round(payload, now, Keyword.get(opts, :max_age_seconds, @max_age)),
         {:ok, ts} <- DateTime.from_unix(upd) do
      {:ok,
       %{
         feed_address: addr,
         price_usd: Decimal.new(1, ans, -8),
         decimals: 8,
         updated_at: ts,
         age_seconds: now - upd
       }}
    else
      {:error, :invalid_unix_time} -> {:error, :malformed_response}
      err -> err
    end
  end

  defp read_hex(rpc, sel, size) do
    case rpc.(sel) do
      {:error, _} ->
        {:error, :rpc_error}

      {:ok, "0x" <> hex} when byte_size(hex) == size * 2 ->
        with(:error <- Base.decode16(hex, case: :mixed), do: {:error, :malformed_response})

      _ ->
        {:error, :malformed_response}
    end
  end

  defp valid_round(
         <<0::176, rd::80, ans::signed-256, _::256, upd::256, 0::176, ansd::80>>,
         now,
         max_age
       )
       when is_integer(now) and is_integer(max_age) and max_age >= 0 do
    cond do
      ans <= 0 -> {:error, :invalid_price}
      rd not in 1..ansd//1 or upd not in 1..now//1 -> {:error, :malformed_response}
      now - upd > max_age -> {:error, :stale_round}
      true -> {:ok, ans, upd}
    end
  end

  defp valid_round(_, _, _), do: {:error, :malformed_response}

  defp round_check(row, opts) do
    case verify_feed_round(row.feed_address, opts) do
      {:ok, round} ->
        Map.merge(round, %{symbol: row.symbol, status: :verified})

      {:error, r} ->
        %{symbol: row.symbol, feed_address: row.feed_address, status: :failed, reason: r}
    end
  end
end
