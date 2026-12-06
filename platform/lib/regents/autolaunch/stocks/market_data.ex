defmodule Regents.Autolaunch.Stocks.MarketData do
  @moduledoc false

  require Logger

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Abi, Rpc}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Assets

  @cache :autolaunch_stock_market_data
  @ttl_ms 600_000
  @first_retry_ms 1_000
  @latest_round_data "0xfeaf968c"
  @feed_decimals 8
  @feed_max_age_seconds 7 * 24 * 60 * 60
  @usdc_base "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913"
  @dexscreener "https://api.dexscreener.com"
  @dexscreener_pages "https://dexscreener.com"
  @geckoterminal "https://api.geckoterminal.com/api/v2"
  @regent_pool "0x4ed3b69ac263ad86482f609b2c2105f64bcfd3a7e02e8e078ec9fec1f0324bed"
  @base_venues [{"aerodrome", "Aerodrome"}, {"uniswap", "Uniswap"}]
  @venue_floor_usd 10_000
  @venue_limit 2

  def child_spec(_), do: Supervisor.child_spec({Cachex, name: @cache}, id: __MODULE__)

  def overview(chain, stock), do: %{prices: prices(chain), venues: venues(chain, stock)}

  def prices(chain) do
    feeds =
      for %{symbol: symbol, feed: feed} <- Enum.sort_by(Assets.known(chain), & &1.admitted),
          feed,
          into: %{},
          do: {Assets.ticker(symbol), feed}

    cached({:prices, chain, feeds}, fn -> read_prices(chain, feeds) end, %{})
  end

  def stock_price(chain, symbol), do: prices(chain)[Assets.ticker(symbol)]
  def regent_price, do: cached(:regent_price, &read_regent_price/0, nil)

  def reset do
    Cachex.clear!(@cache)
    :ok
  end

  defp venues(_, nil), do: []

  defp venues(chain, stock),
    do: cached({:venues, chain, stock.address}, fn -> read_venues(chain, stock) end, [])

  defp cached(key, read, empty) do
    case Cachex.fetch(@cache, key, fn -> read_once(key, read, empty) end) do
      {status, {:kept, value}} when status in [:ok, :commit] ->
        value

      {:error, reason} ->
        Logger.warning("stock market data not read: #{inspect(reason)}")
        empty
    end
  end

  defp read_once(key, read, empty) do
    case read.() do
      {:ok, value} ->
        {:ok, _} = Cachex.del(@cache, {:misses, key})
        {:commit, {:kept, value}, expire: @ttl_ms}

      {:partial, value} ->
        missed(key, value)

      :error ->
        missed(key, empty)
    end
  end

  defp missed(key, value) do
    {:ok, misses} = Cachex.incr(@cache, {:misses, key})
    {:commit, {:kept, value}, expire: min(@first_retry_ms * Integer.pow(2, misses - 1), @ttl_ms)}
  end

  defp read_prices(chain, feeds) do
    prices =
      feeds
      |> Task.async_stream(fn {t, f} -> {t, read_price(chain, f)} end,
        max_concurrency: 4,
        timeout: 10_000,
        on_timeout: :kill_task
      )
      |> Enum.flat_map(fn
        {:ok, {t, {:ok, p}}} -> [{t, p}]
        _ -> []
      end)
      |> Map.new()

    cond do
      feeds == %{} -> {:ok, %{}}
      prices == %{} -> :error
      map_size(prices) < map_size(feeds) -> {:partial, prices}
      true -> {:ok, prices}
    end
  end

  defp read_price(chain, feed) do
    now = System.os_time(:second)

    url =
      Application.fetch_env!(
        :regents,
        if(chain == :base, do: :base_read_rpc_url, else: :robinhood_read_rpc_url)
      )

    with {:ok, "0x" <> hex} when byte_size(hex) == 320 <-
           Rpc.request("eth_call", [%{to: feed, data: @latest_round_data}, "latest"],
             rpc_url: url,
             log_scope: "stocks market"
           ),
         {:ok, <<_::256, answer::signed-256, _::256, updated::256, _::256>>} <-
           Base.decode16(hex, case: :mixed),
         true <-
           answer > 0 and updated > 0 and updated <= now and
             now - updated <= @feed_max_age_seconds do
      {:ok, Decimal.div(Decimal.new(answer), Integer.pow(10, @feed_decimals))}
    else
      _ -> :error
    end
  end

  defp read_regent_price do
    with {:ok, %{"pairs" => [%{"baseToken" => %{"address" => token}, "priceUsd" => price} | _]}}
         when is_binary(price) <- get("#{@dexscreener}/latest/dex/pairs/base/#{@regent_pool}"),
         true <-
           Address.equal?(token, Abi.regent_address()) and byte_size(price) <= 100 and
             price =~ ~r/^\d+(?:\.\d+)?$/,
         {decimal, ""} <- Decimal.parse(price, max_digits: :infinity),
         true <- Decimal.gt?(decimal, 0) do
      {:ok, decimal}
    else
      _ -> :error
    end
  end

  defp read_venues(:base, stock) do
    token = String.downcase(stock.address)

    case get("#{@geckoterminal}/networks/base/tokens/#{token}/pools?page=1") do
      {:ok, %{"data" => pools}} when is_list(pools) ->
        dollar_pools = Enum.filter(pools, &dollar_pool?(&1, token))

        {:ok,
         @base_venues
         |> Enum.flat_map(&deepest_pool(dollar_pools, &1, stock.address))
         |> deepest_venues()}

      _ ->
        :error
    end
  end

  defp read_venues(:robinhood, stock) do
    with {:ok, config} <- RobinhoodLab.current(),
         {:ok, pairs} when is_list(pairs) <-
           get("#{@dexscreener}/token-pairs/v1/robinhood/#{String.downcase(stock.address)}") do
      usdg = RobinhoodLab.address!(config, :usdg)

      pairs
      |> Enum.filter(&dollar_pair?(&1, stock.address, usdg))
      |> Enum.flat_map(&pair_venue/1)
      |> Enum.group_by(& &1.name)
      |> Enum.map(fn {_, vs} -> Enum.max_by(vs, & &1.liquidity_usd, Decimal) end)
      |> deepest_venues()
      |> then(&{:ok, &1})
    else
      _ -> :error
    end
  end

  defp deepest_venues(venues),
    do:
      venues
      |> Enum.filter(&Decimal.gt?(&1.liquidity_usd, @venue_floor_usd))
      |> Enum.sort_by(& &1.liquidity_usd, {:desc, Decimal})
      |> Enum.take(@venue_limit)

  defp dollar_pair?(
         %{
           "chainId" => "robinhood",
           "baseToken" => %{"address" => b},
           "quoteToken" => %{"address" => o}
         },
         stock,
         usdg
       )
       when is_binary(b) and is_binary(o),
       do:
         (Address.equal?(b, stock) and Address.equal?(o, usdg)) or
           (Address.equal?(b, usdg) and Address.equal?(o, stock))

  defp dollar_pair?(_, _, _), do: false

  defp pair_venue(%{"dexId" => dex, "pairAddress" => id, "liquidity" => %{"usd" => usd}})
       when is_binary(dex) and dex != "" and is_binary(id) and is_number(usd) do
    if id =~ ~r/\A0x(?:[0-9a-fA-F]{40}|[0-9a-fA-F]{64})\z/,
      do: [
        %{
          name: String.capitalize(dex),
          url: "#{@dexscreener_pages}/robinhood/#{String.downcase(id)}",
          liquidity_usd: Decimal.from_float(usd / 1)
        }
      ],
      else: []
  end

  defp pair_venue(_), do: []

  defp dollar_pool?(%{"relationships" => rels}, token) do
    sides =
      Enum.map(
        ~w(base_token quote_token),
        &(rels |> get_in([&1, "data", "id"]) |> to_string() |> String.downcase())
      )

    Enum.sort(sides) == Enum.sort(["base_#{token}", "base_#{String.downcase(@usdc_base)}"])
  end

  defp dollar_pool?(_, _), do: false

  defp deepest_pool(pools, {dex, name}, stock) do
    url =
      if dex == "aerodrome",
        do: "https://aerodrome.finance/swap?from=#{@usdc_base}&to=#{stock}",
        else:
          "https://app.uniswap.org/swap?chain=base&inputCurrency=#{@usdc_base}&outputCurrency=#{stock}"

    pools
    |> Enum.flat_map(&pool_reserve(&1, dex))
    |> Enum.max(Decimal, fn -> nil end)
    |> List.wrap()
    |> Enum.map(&%{name: name, url: url, liquidity_usd: &1})
  end

  defp pool_reserve(
         %{
           "relationships" => %{"dex" => %{"data" => %{"id" => p_dex}}},
           "attributes" => %{"reserve_in_usd" => text}
         },
         dex
       )
       when is_binary(p_dex) and is_binary(text) do
    with true <- String.starts_with?(p_dex, dex),
         {amount, ""} <- Float.parse(text),
         do: [Decimal.from_float(amount)],
         else: (_ -> [])
  end

  defp pool_reserve(_, _), do: []

  defp get(url) do
    case Req.get(url,
           headers: [accept: "application/json"],
           connect_options: [timeout: 3_000],
           receive_timeout: 5_000,
           retry: false
         ) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      _ -> :error
    end
  rescue
    _ -> :error
  end
end
