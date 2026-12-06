defmodule Regents.Autolaunch.Auction.MarketState do
  @moduledoc false
  alias Regents.Autolaunch.Chain.Lifecycle

  @type t :: :created | :active | :ended | :graduated | :failed
  @rank %{created: 0, active: 1, ended: 2, graduated: 3, failed: 3}

  def observed(lifecycle, clock, start_block, end_block),
    do: scheduled(Lifecycle.fetch(lifecycle), clock, start_block, end_block)

  defp scheduled({:ok, done}, _, _, _) when done in [:graduated, :failed], do: done
  defp scheduled(_, clock, start_block, _) when clock < start_block, do: :created
  defp scheduled(_, clock, _, end_block) when clock < end_block, do: :active
  defp scheduled(_, _, _, _), do: :ended

  def join(current, _) when current in [:graduated, :failed], do: current

  def join(current, observed),
    do: if(@rank[observed] >= @rank[current], do: observed, else: current)
end

defmodule Regents.Autolaunch.Auction.Changes.ImageColor do
  @moduledoc false
  use Ash.Resource.Change

  @impl true
  def change(cs, _opts, _ctx) do
    color = cs |> Ash.Changeset.get_attribute(:image) |> Regents.Autolaunch.ImageColor.for_url()
    Ash.Changeset.force_change_attribute(cs, :image_color, color)
  end
end

defmodule Regents.Autolaunch.Auction.Changes.JoinMarketState do
  @moduledoc false
  use Ash.Resource.Change
  alias Regents.Autolaunch.Auction.MarketState

  @impl true
  def change(cs, _opts, _ctx) do
    case Ash.Changeset.fetch_change(cs, :state) do
      {:ok, obs} ->
        Ash.Changeset.force_change_attribute(cs, :state, MarketState.join(cs.data.state, obs))

      :error ->
        cs
    end
  end

  @impl true
  def atomic(cs, _opts, _ctx) do
    case Ash.Changeset.fetch_change(cs, :state) do
      {:ok, obs} ->
        {:atomic,
         %{
           state:
             expr(
               cond do
                 state in [:graduated, :failed] -> state
                 ^obs in [:graduated, :failed] -> ^obs
                 ^obs == :ended -> :ended
                 ^obs == :active and state == :created -> :active
                 true -> state
               end
             )
         }}

      :error ->
        :ok
    end
  end
end
