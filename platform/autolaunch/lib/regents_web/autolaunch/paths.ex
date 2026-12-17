defmodule RegentsWeb.Autolaunch.Paths do
  @moduledoc false
  use RegentsWeb, :verified_routes
  alias RegentChain.Address
  alias Regents.Autolaunch.ReadFailure
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab

  def auction(auction), do: ~p"/autolaunch/auctions/#{symbol(auction)}/#{auction.path_tail}"
  def bid(id), do: ~p"/autolaunch/portfolio/bids/#{id}"
  def token(auction), do: ~p"/autolaunch/tokens/#{symbol(auction)}/#{auction.path_tail}"
  def token_stake(auction), do: token(auction) <> "?trade=stake#trade"

  def auction_url(auction),
    do: url(~p"/autolaunch/auctions/#{symbol(auction)}/#{auction.path_tail}")

  def token_url(auction), do: url(~p"/autolaunch/tokens/#{symbol(auction)}/#{auction.path_tail}")
  def auction_record_url(auction), do: url(~p"/api/v1/autolaunch/auctions/#{auction.id}")
  def token_record_url(token), do: url(~p"/api/v1/autolaunch/tokens/#{token.id}")

  def auction_image_url(auction, version),
    do:
      url(
        ~p"/autolaunch/auctions/#{symbol(auction)}/#{auction.path_tail}/share.png?#{[v: version]}"
      )

  def token_image_url(auction, version),
    do:
      url(
        ~p"/autolaunch/tokens/#{symbol(auction)}/#{auction.path_tail}/share.png?#{[v: version]}"
      )

  def token_video_url(auction, version),
    do:
      url(
        ~p"/autolaunch/tokens/#{symbol(auction)}/#{auction.path_tail}/share.mp4?#{[v: version]}"
      )

  def auction_video_url(auction, version),
    do:
      url(
        ~p"/autolaunch/auctions/#{symbol(auction)}/#{auction.path_tail}/share.mp4?#{[v: version]}"
      )

  def auction_wallet_video_url(auction, wallet, version),
    do:
      url(
        ~p"/autolaunch/auctions/#{symbol(auction)}/#{auction.path_tail}/wallets/#{wallet}/share.mp4?#{[v: version]}"
      )

  def wallet_video_url(auction, wallet, version),
    do:
      url(
        ~p"/autolaunch/tokens/#{symbol(auction)}/#{auction.path_tail}/wallets/#{wallet}/share.mp4?#{[v: version]}"
      )

  def market_image_url(:covered_calls, symbol, version),
    do: url(~p"/autolaunch/stock/covered-call/#{symbol}/share.png?#{[v: version]}")

  def market_image_url(:exposure, series, version),
    do: url(~p"/autolaunch/stock/isolated-afters/#{series}/share.png?#{[v: version]}")

  def market_video_url(:covered_calls, symbol, nil, version),
    do: url(~p"/autolaunch/stock/covered-call/#{symbol}/share.mp4?#{[v: version]}")

  def market_video_url(:covered_calls, symbol, wallet, version),
    do:
      url(
        ~p"/autolaunch/stock/covered-call/#{symbol}/wallets/#{wallet}/share.mp4?#{[v: version]}"
      )

  def market_video_url(:exposure, series, nil, version),
    do: url(~p"/autolaunch/stock/isolated-afters/#{series}/share.mp4?#{[v: version]}")

  def market_video_url(:exposure, series, wallet, version),
    do:
      url(
        ~p"/autolaunch/stock/isolated-afters/#{series}/wallets/#{wallet}/share.mp4?#{[v: version]}"
      )

  def find_auction(symbol, tail) do
    case Regents.Autolaunch.list_auctions_by_path(symbol, tail, actor: nil, load: [:fdv]) do
      {:ok, [auction]} -> {:ok, auction}
      {:ok, _none_or_several} -> :error
      {:error, %Ash.Error.Invalid{}} -> :error
      {:error, error} -> ReadFailure.raise!("market page read", error)
    end
  end

  def find_token(symbol, tail) do
    with {:ok, auction} <- find_auction(symbol, tail),
         {:ok, %Regents.Autolaunch.Token{} = token} <- launched_token(auction) do
      {:ok, auction, token}
    else
      _none -> :error
    end
  end

  defp launched_token(auction) do
    cond do
      not RobinhoodLab.chain?(auction.chain_id) ->
        Regents.Autolaunch.get_public_token_by_auction(auction.id,
          actor: nil,
          load: [:market_cap]
        )
        |> read!()

      is_binary(auction.token_address) ->
        Regents.Autolaunch.get_robinhood_token(auction.token_address,
          actor: nil,
          load: [:market_cap]
        )
        |> read!()

      true ->
        :error
    end
  end

  defp read!({:error, error}), do: ReadFailure.raise!("market page read", error)
  defp read!(found), do: found

  def robinhood_auction_page(address) do
    with {:ok, address} <- Address.normalize(address),
         {:ok, %{} = auction} <- Regents.Autolaunch.get_robinhood_auction(address, actor: nil) do
      auction(auction)
    else
      _unlisted -> nil
    end
  end

  def robinhood_bid_page(%{listing: %{hidden: true}}), do: nil

  def robinhood_bid_page(%{token: %Regents.Autolaunch.Token{}, listing: listing}),
    do: token(listing)

  def robinhood_bid_page(%{listing: %{} = listing}), do: auction(listing)
  def robinhood_bid_page(_position), do: nil
  defp symbol(%{token_symbol: symbol}) when is_binary(symbol), do: symbol
end
