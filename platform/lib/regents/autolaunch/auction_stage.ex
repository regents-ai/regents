defmodule Regents.Autolaunch.AuctionStage do
  @moduledoc false
  @type stage :: :created | :open | :finishing | :pool_ready | :failed

  def read(state, %{clock: clock, blocks: blocks}, required, pool) do
    stage = stage(state, clock, blocks, pool)

    %{
      stage: stage,
      facts: %{
        minimum_reached: blocks.raised >= required,
        claims_open: stage == :pool_ready and clock >= blocks.claim,
        refunds_open: stage == :failed,
        liquidity_locked: locked(stage, pool)
      }
    }
  end

  defp stage(:failed, _clock, _blocks, _pool), do: :failed
  defp stage(_state, clock, %{start: start}, _pool) when clock < start, do: :created
  defp stage(_state, clock, %{end: finish}, _pool) when clock < finish, do: :open
  defp stage(:graduated, _clock, _blocks, {:ok, _pool}), do: :pool_ready
  defp stage(_state, _clock, _blocks, _pool), do: :finishing

  defp locked(:pool_ready, {:ok, %{positions: positions}}),
    do: positions != [] and Enum.all?(positions, & &1.locked?)

  defp locked(_stage, _pool), do: nil
end
