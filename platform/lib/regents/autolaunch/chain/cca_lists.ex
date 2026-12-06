defmodule Regents.Autolaunch.Chain.CcaLists do
  @moduledoc false

  @last_block Integer.pow(2, 64) - 1
  @reads 256

  def cache, do: __MODULE__
  def reads, do: @reads

  def tick_hint(read_next, floor, next_active, max_price) when floor < max_price do
    start = if next_active < max_price, do: max(next_active, floor), else: floor
    ticks(read_next, start, max_price, @reads)
  end

  def tick_hint(_, _, _, _), do: {:error, :bid_preparation_unavailable}

  defp ticks(_, current, _, 0), do: {:ok, current}

  defp ticks(read_next, current, max_price, left) do
    with {:ok, next} <- read_next.(current) do
      cond do
        next >= max_price -> {:ok, current}
        next > current -> ticks(read_next, next, max_price, left - 1)
        true -> {:error, :bid_preparation_unavailable}
      end
    end
  end

  def crossing(reads, %{id: id, start_block: start}, below?) do
    with {:ok, {bid, bid_start}} <- last_bid_below(reads, {id, start}, reads.last_bid, below?),
         {:ok, {last, following}} <- from_kept(reads, max(bid_start, start), below?) do
      {:ok, %{last: last, following: following, bid: bid}}
    end
  end

  defp last_bid_below(_, {lo, _} = low, hi, _) when lo >= hi, do: {:ok, low}

  defp last_bid_below(reads, {lo, _} = low, hi, below?) do
    mid = div(lo + hi + 1, 2)

    with {:ok, mid_start} <- reads.bid_start.(mid),
         {:ok, %{price: price}} <- reads.checkpoint.(mid_start) do
      if below?.(price),
        do: last_bid_below(reads, {mid, mid_start}, hi, below?),
        else: last_bid_below(reads, low, mid - 1, below?)
    end
  end

  defp from_kept(reads, from, below?) do
    key = {reads.key, from}

    case Cachex.get(cache(), key) do
      {:ok, kept} when is_integer(kept) and kept > reads.at ->
        walk(reads, from, below?, nil)

      {:ok, kept} when is_integer(kept) ->
        case walk(reads, kept, below?, key) do
          {:error, :bid_needs_partial_exit_hints_unavailable} = refused ->
            Cachex.del(cache(), key)
            refused

          other ->
            other
        end

      _ ->
        walk(reads, from, below?, key)
    end
  end

  defp walk(reads, block, below?, key) do
    with {:ok, cp} <- reads.checkpoint.(block) do
      if cp.next != 0 and below?.(cp.price),
        do: follow(reads, block, cp.next, below?, key, @reads),
        else: {:error, :bid_needs_partial_exit_hints_unavailable}
    end
  end

  defp follow(_, block, @last_block, _, key, _), do: kept(key, block, {:ok, {block, :final}})
  defp follow(_, block, _, _, key, 0), do: kept(key, block, {:error, :price_history_long})

  defp follow(reads, block, next, below?, key, left) when next > block do
    with {:ok, cp} <- reads.checkpoint.(next) do
      cond do
        not below?.(cp.price) -> kept(key, block, {:ok, {block, next}})
        cp.next == 0 -> {:error, :bid_needs_partial_exit_hints_unavailable}
        true -> follow(reads, next, cp.next, below?, key, left - 1)
      end
    end
  end

  defp follow(_, _, _, _, _, _), do: {:error, :bid_needs_partial_exit_hints_unavailable}

  defp kept(nil, _, result), do: result

  defp kept(key, block, result),
    do:
      (
        Cachex.put(cache(), key, block)
        result
      )
end
