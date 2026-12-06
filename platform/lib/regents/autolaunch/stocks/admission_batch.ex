defmodule Regents.Autolaunch.Stocks.AdmissionBatch do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Autolaunch.LabAbi
  alias Regents.Autolaunch.Stocks.FeedVerifier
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

  defdelegate match_chainlink_feeds(entries), to: FeedVerifier
  defdelegate verify_feed_round(address, opts \\ []), to: FeedVerifier
  defdelegate preflight_report(opts \\ []), to: FeedVerifier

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
      |> Enum.split_with(&match?({:ok, _address}, Address.normalize(&1.feed_address)))

    %{
      ready_now: ready,
      awaiting_feed: awaiting,
      launchpad: @launchpad,
      governance_safe: @governance_safe
    }
  end

  def safe_batch(entries, opts \\ [])
  def safe_batch([], _opts), do: {:error, :empty_batch}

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

  def safe_batch(_entries, _opts), do: {:error, :invalid_batch}
  defp timestamp([]), do: {:ok, DateTime.utc_now()}
  defp timestamp([{:now, %DateTime{} = now}]), do: {:ok, now}
  defp timestamp(_opts), do: {:error, :invalid_options}
  defp transactions([], _seen, acc), do: {:ok, Enum.reverse(acc)}

  defp transactions(
         [%{symbol: symbol, stock_address: stock, route_address: route} | rest],
         seen,
         acc
       )
       when is_binary(symbol) and byte_size(symbol) > 0 do
    with {:ok, stock} <- normalize_address(stock),
         {:ok, route} <- normalize_address(route) do
      cond do
        not String.starts_with?(stock, "0xb200") -> {:error, :non_coinbase_b20_stock}
        stock == route -> {:error, :same_stock_and_route}
        MapSet.member?(seen, stock) -> {:error, :duplicate_stock}
        true -> transactions(rest, MapSet.put(seen, stock), [transaction(stock, route) | acc])
      end
    else
      :error -> {:error, :invalid_address}
    end
  end

  defp transactions(_entries, _seen, _acc), do: {:error, :invalid_entry}
  defp normalize_address("0X" <> hex), do: Address.normalize("0x" <> hex)
  defp normalize_address(address), do: Address.normalize(address)

  defp transaction(stock, route) do
    "0x" <> arguments = LabAbi.encode_values(@inputs, [stock, route])

    %{
      "to" => @launchpad,
      "value" => "0",
      "data" => LabAbi.selector("admitStock(address,address)") <> arguments,
      "contractMethod" => %{"inputs" => @inputs, "name" => "admitStock", "payable" => false},
      "contractInputsValues" => %{"stock" => stock, "route" => route}
    }
  end
end
