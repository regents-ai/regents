defmodule Regents.Autolaunch.AuctionStats do
  @moduledoc false
  alias Regents.Autolaunch.{Auction, Lab}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab

  @type counts :: %{live: non_neg_integer(), graduated: non_neg_integer()}

  def revstake, do: counts(kind: :agent)
  def memestock, do: counts(kind: :stocks)

  def by_chain do
    with {:ok, revstake} <- counts(kind: :agent, chain_id: Lab.chain_id()),
         {:ok, base} <- counts(kind: :stocks, chain_id: Lab.chain_id()),
         {:ok, robinhood} <- counts(kind: :stocks, chain_id: RobinhoodLab.chain_id()) do
      {:ok, %{revstake: %{base: revstake}, memestock: %{base: base, robinhood: robinhood}}}
    end
  end

  defp counts(filter) do
    with {:ok, live} <- count([{:state, :active} | filter]),
         {:ok, graduated} <- count([{:state, :graduated} | filter]) do
      {:ok, %{live: live, graduated: graduated}}
    end
  end

  defp count(filter) do
    Auction
    |> Ash.Query.for_read(:listed, %{}, actor: nil)
    |> Ash.Query.do_filter([{:hidden, false} | filter])
    |> Ash.count()
  end
end
