defmodule RegentsWeb.Autolaunch.MarketPageLive do
  @moduledoc false

  use RegentsWeb, :live_view

  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab

  alias RegentsWeb.Autolaunch.{
    AuctionLive,
    HomeMarket,
    Paths,
    PublicDocuments,
    ShareCard,
    TokenLive
  }

  alias RegentsWeb.NotFoundError

  def mount(%{"symbol" => symbol, "tail" => tail}, session, socket) do
    {page, doc_kind, page_params, share, auction} =
      page!(socket.assigns.live_action, symbol, tail)

    socket
    |> assign(market_page: page, market_page_params: page_params)
    |> assign(:share, if(connected?(socket), do: nil, else: share))
    |> assign(PublicDocuments.market_page(doc_kind, auction.title, auction.token_symbol))
    |> then(&page.mount(Map.put(page_params, "resolved_auction", auction), session, &1))
  end

  def handle_params(params, uri, socket) do
    %{market_page: page, market_page_params: page_params} = socket.assigns
    directory = if socket.assigns.live_action == :auction, do: "auctions", else: "tokens"
    list_path = HomeMarket.path(params, %{"view" => directory}, "/autolaunch/#{directory}")
    page.handle_params(Map.merge(params, page_params), uri, assign(socket, :list_path, list_path))
  end

  def handle_event(event, params, socket),
    do: socket.assigns.market_page.handle_event(event, params, socket)

  def handle_info(message, socket), do: socket.assigns.market_page.handle_info(message, socket)
  def render(assigns), do: assigns.market_page.render(assigns)

  defp page!(:auction, symbol, tail) do
    case Paths.find_auction(symbol, tail) do
      {:ok, auction} -> auction_page(auction)
      :error -> raise NotFoundError
    end
  end

  defp page!(:token, symbol, tail) do
    case Paths.find_token(symbol, tail) do
      {:ok, auction, token} -> token_page(auction, token)
      :error -> raise NotFoundError
    end
  end

  defp auction_page(auction) do
    if RobinhoodLab.chain?(auction.chain_id),
      do:
        {AuctionLive, :robinhood_auction,
         %{
           "chain" => :robinhood,
           "auction_id" => auction.id,
           "auction" => auction.auction_address
         }, ShareCard.meta(auction), auction},
      else:
        {AuctionLive, :auction,
         %{"chain" => :base, "auction_id" => auction.id, "kind" => auction.kind},
         ShareCard.meta(auction), auction}
  end

  defp token_page(auction, token) do
    if RobinhoodLab.chain?(auction.chain_id),
      do:
        {TokenLive, :robinhood_token,
         %{"chain" => :robinhood, "token" => auction.token_address, "auction_id" => auction.id},
         ShareCard.token_meta(auction, token), auction},
      else:
        {TokenLive, :token,
         %{"chain" => :base, "token_id" => token.id, "auction_id" => auction.id},
         ShareCard.token_meta(auction, token), auction}
  end
end
