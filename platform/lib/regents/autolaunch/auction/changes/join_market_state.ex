defmodule Regents.Autolaunch.Auction.Changes.JoinMarketState do
  @moduledoc """
  Keeps an auction's stored lifecycle state monotonic (`MarketState.join/2`)
  atomically in SQL so concurrent refreshes never regress a progressed or
  finished auction state.
  """
  use Ash.Resource.Change

  alias Regents.Autolaunch.Auction.MarketState

  @impl true
  def change(changeset, _opts, _context) do
    case Ash.Changeset.fetch_change(changeset, :state) do
      {:ok, observed} ->
        Ash.Changeset.force_change_attribute(
          changeset,
          :state,
          MarketState.join(changeset.data.state, observed)
        )

      :error ->
        changeset
    end
  end

  @impl true
  def atomic(changeset, _opts, _context) do
    case Ash.Changeset.fetch_change(changeset, :state) do
      {:ok, observed} ->
        {:atomic,
         %{
           state:
             expr(
               cond do
                 state in [:graduated, :failed] -> state
                 ^observed in [:graduated, :failed] -> ^observed
                 ^observed == :ended -> :ended
                 ^observed == :active and state == :created -> :active
                 true -> state
               end
             )
         }}

      :error ->
        :ok
    end
  end
end
