defmodule Regents.Autolaunch.Stocks.Stock.ReadWeeklyVolume do
  @moduledoc false

  use Ash.Resource.Change

  alias Regents.Autolaunch.Stocks.GeckoTerminal

  @page_size 20
  @last_free_page 10

  @impl true
  def change(changeset, _opts, _context) do
    Ash.Changeset.before_action(changeset, fn cs ->
      if Regents.ProductActivity.active?(:autolaunch), do: read_volume(cs), else: cs
    end)
  end

  defp read_volume(cs) do
    stock = cs.data
    through = Date.add(Date.utc_today(), -1)

    case volume(stock.chain_id, String.downcase(stock.address), through) do
      {:ok, usd, complete?} ->
        Ash.Changeset.force_change_attributes(cs, %{
          weekly_volume_usd: usd,
          weekly_volume_complete: complete?,
          weekly_volume_through: through
        })

      {:error, reason} ->
        Ash.Changeset.add_error(cs, "weekly volume read failed: #{inspect(reason)}")
    end
  end

  defp volume(chain_id, token, through) do
    {net, dollar} = GeckoTerminal.network(chain_id)
    first = Date.add(through, -6)

    with {:ok, pools, complete?} <- dollar_pools(net, token, dollar, 1, []),
         {:ok, sum} <-
           Enum.reduce_while(pools, {:ok, Decimal.new(0)}, &add_pool(&1, &2, net, first, through)) do
      {:ok, Decimal.round(sum, 2), complete?}
    end
  end

  defp dollar_pools(net, token, dollar, page, found) do
    case GeckoTerminal.get("/networks/#{net}/tokens/#{token}/pools?page=#{page}") do
      {:ok, %{"data" => pools}} when is_list(pools) ->
        pair = Enum.sort(["#{net}_#{token}", "#{net}_#{dollar}"])
        found = found ++ Enum.filter(pools, &(GeckoTerminal.pair(&1) == pair))

        cond do
          length(pools) < @page_size ->
            {:ok, Enum.uniq_by(found, &get_in(&1, ["attributes", "address"])), page == 1}

          page == @last_free_page ->
            {:ok, Enum.uniq_by(found, &get_in(&1, ["attributes", "address"])), false}

          true ->
            dollar_pools(net, token, dollar, page + 1, found)
        end

      {:ok, _} ->
        {:error, {:unexpected_answer, page}}

      err ->
        err
    end
  end

  defp add_pool(pool, {:ok, sum}, net, first, through) do
    case pool_volume(net, pool["attributes"]["address"], first, through) do
      {:ok, usd} -> {:cont, {:ok, Decimal.add(sum, usd)}}
      err -> {:halt, err}
    end
  end

  defp pool_volume(net, pool, first, through) when is_binary(pool) do
    if pool =~ ~r/\A0x[0-9a-f]{40}([0-9a-f]{24}|-0x[0-9a-f]{64})?\z/i,
      do: pool_candles(net, pool, first, through),
      else: {:error, :malformed_pool}
  end

  defp pool_volume(_, _, _, _), do: {:error, :malformed_pool}

  defp pool_candles(net, pool, first, through) do
    case GeckoTerminal.get(
           "/networks/#{net}/pools/#{pool}/ohlcv/day?aggregate=1&limit=8&currency=usd"
         ) do
      {:ok, %{"data" => %{"attributes" => %{"ohlcv_list" => candles}}}} when is_list(candles) ->
        if Enum.all?(candles, &candle?/1),
          do: {:ok, week_volume(candles, first, through)},
          else: {:error, {:malformed_candles, pool}}

      {:ok, _} ->
        {:error, {:unexpected_answer, pool}}

      err ->
        err
    end
  end

  defp candle?([s, o, h, l, c, u]) when is_integer(s),
    do: Enum.all?([o, h, l, c, u], &(is_number(&1) and &1 >= 0))

  defp candle?(_), do: false

  defp week_volume(candles, first, through) do
    for [s, _, _, _, _, u] <- candles,
        day = s |> DateTime.from_unix!() |> DateTime.to_date(),
        Date.compare(day, first) != :lt and Date.compare(day, through) != :gt,
        reduce: Decimal.new(0) do
      sum -> Decimal.add(sum, if(is_float(u), do: Decimal.from_float(u), else: Decimal.new(u)))
    end
  end
end
