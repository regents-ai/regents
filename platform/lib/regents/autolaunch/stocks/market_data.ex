defmodule Regents.Autolaunch.Stocks.MarketData do
  @moduledoc false
  require Logger
  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Abi, Rpc}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Assets

  @cache :autolaunch_stock_market_data
  @spread_topic "autolaunch:trade:spreads"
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
  def overview(ch, stk), do: %{prices: prices(ch), venues: venues(ch, stk)}

  def prices(ch) do
    feeds =
      for %{symbol: s, feed: f} <- Enum.sort_by(Assets.known(ch), & &1.admitted),
          f,
          into: %{},
          do: {Assets.ticker(s), f}

    cached({:prices, ch, feeds}, fn -> read_prices(ch, feeds) end, %{})
  end

  def stock_price(ch, sym), do: prices(ch)[Assets.ticker(sym)]
  def regent_price, do: cached(:regent_price, &read_regent_price/0, nil)

  def reset do
    Cachex.clear!(@cache)
    :ok
  end

  def spread_cache, do: @cache
  def spread_topic, do: @spread_topic

  def put_spread(cache, key, reading, ttl) do
    if Regents.Runtime.process_started?(cache) do
      Cachex.transaction(cache, [key], &keep_latest_spread(&1, key, reading, ttl))
    end
  end

  defp keep_latest_spread(cache, key, {_, _, at} = reading, ttl) do
    case Cachex.get(cache, key) do
      {:ok, {_, _, newer}} when newer > at -> :ok
      _ -> Cachex.put(cache, key, reading, expire: ttl)
    end
  end

  defp venues(_, nil), do: []
  defp venues(ch, stk), do: cached({:venues, ch, stk.address}, fn -> read_venues(ch, stk) end, [])

  defp cached(key, read, empty) do
    case Cachex.fetch(@cache, key, fn -> read_once(key, read, empty) end) do
      {st, {:kept, v}} when st in [:ok, :commit] ->
        v

      {:error, r} ->
        Logger.warning("stock market data not read: #{inspect(r)}")
        empty
    end
  end

  defp read_once(key, read, empty) do
    case read.() do
      {:ok, v} ->
        {:ok, _} = Cachex.del(@cache, {:misses, key})
        {:commit, {:kept, v}, expire: @ttl_ms}

      {:partial, v} ->
        missed(key, v)

      :error ->
        missed(key, empty)
    end
  end

  defp missed(key, v) do
    {:ok, m} = Cachex.incr(@cache, {:misses, key})
    {:commit, {:kept, v}, expire: min(@first_retry_ms * Integer.pow(2, m - 1), @ttl_ms)}
  end

  defp read_prices(ch, feeds) do
    ps =
      feeds
      |> Task.async_stream(fn {t, f} -> {t, read_price(ch, f)} end,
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
      ps == %{} -> :error
      map_size(ps) < map_size(feeds) -> {:partial, ps}
      true -> {:ok, ps}
    end
  end

  defp read_price(ch, feed) do
    now = System.os_time(:second)

    url =
      Application.fetch_env!(
        :regents,
        if(ch == :base, do: :base_read_rpc_url, else: :robinhood_read_rpc_url)
      )

    with {:ok, "0x" <> hex} when byte_size(hex) == 320 <-
           Rpc.request("eth_call", [%{to: feed, data: @latest_round_data}, "latest"],
             rpc_url: url,
             log_scope: "stocks market"
           ),
         {:ok, <<_::256, ans::signed-256, _::256, upd::256, _::256>>} <-
           Base.decode16(hex, case: :mixed),
         true <- ans > 0 and upd > 0 and upd <= now and now - upd <= @feed_max_age_seconds do
      {:ok, Decimal.div(Decimal.new(ans), Integer.pow(10, @feed_decimals))}
    else
      _ -> :error
    end
  end

  defp read_regent_price do
    with {:ok, %{"pairs" => [%{"baseToken" => %{"address" => tok}, "priceUsd" => p} | _]}}
         when is_binary(p) <-
           get("#{@dexscreener}/latest/dex/pairs/base/#{@regent_pool}"),
         true <-
           Address.equal?(tok, Abi.regent_address()) and byte_size(p) <= 100 and
             p =~ ~r/^\d+(?:\.\d+)?$/,
         {d, ""} <- Decimal.parse(p, max_digits: :infinity),
         true <- Decimal.gt?(d, 0),
         do: {:ok, d},
         else: (_ -> :error)
  end

  defp read_venues(:base, stk) do
    tok = String.downcase(stk.address)

    case get("#{@geckoterminal}/networks/base/tokens/#{tok}/pools?page=1") do
      {:ok, %{"data" => pools}} when is_list(pools) ->
        dp = Enum.filter(pools, &dollar_pool?(&1, tok))

        {:ok,
         @base_venues |> Enum.flat_map(&deepest_pool(dp, &1, stk.address)) |> deepest_venues()}

      _ ->
        :error
    end
  end

  defp read_venues(:robinhood, stk) do
    with {:ok, c} <- RobinhoodLab.current(),
         {:ok, pairs} when is_list(pairs) <-
           get("#{@dexscreener}/token-pairs/v1/robinhood/#{String.downcase(stk.address)}") do
      usdg = RobinhoodLab.address!(c, :usdg)

      pairs
      |> Enum.filter(&dollar_pair?(&1, stk.address, usdg))
      |> Enum.flat_map(&pair_venue/1)
      |> Enum.group_by(& &1.name)
      |> Enum.map(fn {_, vs} -> Enum.max_by(vs, & &1.liquidity_usd, Decimal) end)
      |> deepest_venues()
      |> then(&{:ok, &1})
    else
      _ -> :error
    end
  end

  defp deepest_venues(vs),
    do:
      vs
      |> Enum.filter(&Decimal.gt?(&1.liquidity_usd, @venue_floor_usd))
      |> Enum.sort_by(& &1.liquidity_usd, {:desc, Decimal})
      |> Enum.take(@venue_limit)

  defp dollar_pair?(
         %{
           "chainId" => "robinhood",
           "baseToken" => %{"address" => b},
           "quoteToken" => %{"address" => o}
         },
         stk,
         usdg
       )
       when is_binary(b) and is_binary(o),
       do:
         (Address.equal?(b, stk) and Address.equal?(o, usdg)) or
           (Address.equal?(b, usdg) and Address.equal?(o, stk))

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

  defp dollar_pool?(%{"relationships" => rels}, tok) do
    sides =
      Enum.map(
        ~w(base_token quote_token),
        &(rels |> get_in([&1, "data", "id"]) |> to_string() |> String.downcase())
      )

    Enum.sort(sides) == Enum.sort(["base_#{tok}", "base_#{String.downcase(@usdc_base)}"])
  end

  defp dollar_pool?(_, _), do: false

  defp deepest_pool(pools, {dex, name}, stk) do
    url =
      if dex == "aerodrome",
        do: "https://aerodrome.finance/swap?from=#{@usdc_base}&to=#{stk}",
        else:
          "https://app.uniswap.org/swap?chain=base&inputCurrency=#{@usdc_base}&outputCurrency=#{stk}"

    pools
    |> Enum.flat_map(&pool_reserve(&1, dex))
    |> Enum.max(Decimal, fn -> nil end)
    |> List.wrap()
    |> Enum.map(&%{name: name, url: url, liquidity_usd: &1})
  end

  defp pool_reserve(
         %{
           "relationships" => %{"dex" => %{"data" => %{"id" => pd}}},
           "attributes" => %{"reserve_in_usd" => txt}
         },
         dex
       )
       when is_binary(pd) and is_binary(txt) do
    with true <- String.starts_with?(pd, dex),
         {amt, ""} <- Float.parse(txt),
         do: [Decimal.from_float(amt)],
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
