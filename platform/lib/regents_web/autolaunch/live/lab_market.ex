defmodule RegentsWeb.Autolaunch.LabMarket do
  @moduledoc false
  import Phoenix.Component, only: [assign: 3]
  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [linked_wallets: 1]
  alias Regents.Autolaunch.{AuctionReading, ChainHead}
  alias Regents.Autolaunch.LaunchDiscovery.Count
  alias Regents.SharedReading

  @feeds ["base", "stocks", "robinhood"]

  def feed(:agent), do: "base"
  def feed(:stocks), do: "stocks"

  def assign_robinhood_stale(socket) do
    if Phoenix.LiveView.connected?(socket),
      do: SharedReading.subscribe(ChainHead.key("robinhood"))

    robinhood_stale(socket)
  end

  def robinhood_stale(socket),
    do: assign(socket, :robinhood_stale?, ChainHead.stale?("robinhood"))

  def assign_launches_catching_up(socket) do
    if Phoenix.LiveView.connected?(socket),
      do: Enum.each(Count.keys(), &SharedReading.subscribe/1)

    launches_catching_up(socket)
  end

  def launches_catching_up(socket),
    do: assign(socket, :launches_catching_up?, Count.catching_up?())

  def subscribe_heads(socket) do
    if Phoenix.LiveView.connected?(socket),
      do: Enum.each(@feeds, &SharedReading.subscribe(ChainHead.key(&1)))

    socket
  end

  def subscribe_wallet_bids(socket) do
    if Phoenix.LiveView.connected?(socket),
      do:
        Enum.each(
          linked_wallets(socket.assigns.access_context),
          &Regents.Autolaunch.Bid.subscribe_wallet/1
        )

    socket
  end

  def subscribe_market(socket, auction_id) do
    if Phoenix.LiveView.connected?(socket),
      do: Phoenix.PubSub.subscribe(Regents.PubSub, AuctionReading.market_topic(auction_id))

    socket
  end

  def subscribe_auction(socket, auction_id, feed) do
    if Phoenix.LiveView.connected?(socket) do
      Phoenix.PubSub.subscribe(Regents.PubSub, AuctionReading.page_topic(auction_id))
      SharedReading.subscribe(ChainHead.key(feed))
    end

    subscribe_market(socket, auction_id)
  end

  def reading(auction_id) do
    case Regents.Autolaunch.get_auction_reading(auction_id, actor: nil) do
      {:ok, %AuctionReading{} = reading} ->
        {AuctionReading.market(reading), if(reading.page, do: AuctionReading.page(reading))}

      {:ok, nil} ->
        {nil, nil}
    end
  end

  def newer(%{version: held} = payload, %{version: version}) when version <= held, do: payload
  def newer(_held, payload), do: payload
end
