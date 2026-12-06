defmodule Regents.Autolaunch.Auction.MarketState do
  @moduledoc false
  alias Regents.Autolaunch.Chain.Lifecycle

  @type t :: :created | :active | :ended | :graduated | :failed
  @rank %{created: 0, active: 1, ended: 2, graduated: 3, failed: 3}

  def observed(lifecycle, clock, start_block, end_block),
    do: scheduled(Lifecycle.fetch(lifecycle), clock, start_block, end_block)

  defp scheduled({:ok, finished}, _clock, _start_block, _end_block)
       when finished in [:graduated, :failed],
       do: finished

  defp scheduled(_unfinished, clock, start_block, _end_block) when clock < start_block,
    do: :created

  defp scheduled(_unfinished, clock, _start_block, end_block) when clock < end_block, do: :active
  defp scheduled(_unfinished, _clock, _start_block, _end_block), do: :ended
  def join(current, _observed) when current in [:graduated, :failed], do: current

  def join(current, observed),
    do: if(@rank[observed] >= @rank[current], do: observed, else: current)
end
