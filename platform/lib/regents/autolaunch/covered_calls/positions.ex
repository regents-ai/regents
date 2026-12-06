defmodule Regents.Autolaunch.CoveredCalls.Positions do
  @moduledoc false
  alias Regents.Autolaunch.CoveredCalls.{Book, Chain, Deployment}

  def read(symbol, wallet) do
    with {:ok, config} <- Deployment.current(),
         {:ok, %{contract: contract} = market} <- Deployment.market(symbol),
         {:ok, block, opts} <- Chain.latest(config.lab),
         {:ok, book} <- Chain.book(market, block, opts, &read_again?(contract, wallet, &1, &2)),
         :ok <- Book.keep(contract, book),
         sold =
           with_kept(
             own(book.listings, :seller, wallet),
             Book.settled(contract, :listing, wallet)
           ),
         bought = with_kept(book.listings, Book.bought(contract, wallet)),
         placed = Enum.filter(bought, &(&1.seller == wallet or &1.filled > 0)),
         {:ok, holdings} <- Chain.holdings(market, placed, wallet, block, opts),
         {:ok, bids} <-
           Chain.refundables(market, own(book.bids, :bidder, wallet), block, opts),
         {:ok, balance} <- Chain.balance(market.stock, wallet, block, opts) do
      listings = Map.new(placed, &{&1.id, &1})
      settled_bids = Enum.map(Book.settled(contract, :bid, wallet), &Map.put(&1, :refundable, 0))

      {:ok,
       %{
         wallet: wallet,
         market: market,
         unit: book.unit,
         now: block.timestamp,
         read_at: DateTime.utc_now(),
         sold: sold,
         holdings: Enum.map(holdings, &Map.put(&1, :listing, listings[&1.listing_id])),
         bids:
           bids
           |> with_kept(settled_bids)
           |> Enum.reject(&match?(%{amount: 0, refundable: 0}, &1)),
         balance: balance
       }}
    end
  end

  defp with_kept(read, kept), do: (read ++ kept) |> Enum.uniq_by(& &1.id) |> Enum.sort_by(& &1.id)

  defp read_again?(contract, wallet, kind, id) do
    case {kind, Book.kept(contract, kind, id)} do
      {_kind, nil} -> true
      {_kind, {_owner, :settled, _record}} -> false
      {_kind, {^wallet, _state, _record}} -> true
      {:listing, {_seller, state, _record}} -> state == :live
      {:bid, {_bidder, _state, _record}} -> false
    end
  end

  defp own(records, owner, wallet), do: Enum.filter(records, &(Map.fetch!(&1, owner) == wallet))
end
