defmodule Regents.Autolaunch.AuctionMarket do
  @moduledoc false
  use Oban.Worker,
    queue: :autolaunch_chain,
    max_attempts: 20,
    unique: [keys: [:auction_id], period: :infinity, states: :incomplete]

  @behaviour Regents.Chain.Refresh

  require Ash.Query
  require Logger
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{Auction, AuctionReading, ChainWatch, LabPositions, LabProjection}
  alias Regents.Autolaunch.Auction.MarketState
  alias Regents.Autolaunch.AuctionMarket.Read
  alias Regents.Autolaunch.AuctionReading.Page
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Chain.Refresh, as: ChainRefresh

  @actor %System{}
  @unavailable [:chain_unavailable, :invalid_chain_response, :invalid_block_header, :wrong_chain]
  @fresh_s 20 * 60
  @read_at [:block, :clock]
  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"auction_id" => id}}) do
    if Regents.ProductActivity.active?(:autolaunch) do
      case Ash.get(Auction, id, action: :market, actor: @actor, not_found_error?: false) do
        {:ok, nil} -> {:cancel, :not_found}
        {:ok, %{state: :failed}} -> :ok
        {:ok, auction} -> auction |> read() |> next(auction)
        {:error, error} -> {:error, error}
      end
    else
      :ok
    end
  end

  @impl Oban.Worker
  def backoff(%Oban.Job{}), do: 60
  def jobs, do: Enum.map(auctions(Auction), &new(%{auction_id: &1.id}))

  @impl ChainRefresh
  def refresh(chain_id) do
    if not Regents.Autolaunch.Prelaunch.read_only?() do
      Auction
      |> Ash.Query.filter(chain_id == ^chain_id)
      |> auctions()
      |> Enum.each(&ChainWatch.soon(new(%{auction_id: &1.id})))
    end

    :ok
  end

  defp next({:ok, :failed}, _auction), do: :ok
  defp next({:ok, state}, auction), do: {:snooze, wait_s(%{auction | state: state})}

  defp next({:error, :lab_contract_missing}, auction),
    do: {:snooze, wait_s(auction)}

  defp next({:error, reason}, auction) when reason in @unavailable do
    Logger.warning(
      "Market reading for auction #{auction.id} not read (#{reason}); reading again in a minute"
    )

    with :ok <- degrade(auction.id), do: {:snooze, 60}
  end

  defp next({:error, reason}, _), do: {:error, reason}

  defp wait_s(%{chain_id: chain, state: state}) do
    cond do
      Regents.Autolaunch.Lab.test_chain?(chain) or
          Regents.Autolaunch.Robinhood.Lab.test_chain?(chain) ->
        1

      state == :graduated ->
        1_200

      true ->
        300
    end
  end

  defp auctions(query) do
    venues = Read.venues()
    chains = Enum.map(venues, &elem(&1, 0))

    query
    |> Ash.Query.for_read(:market, %{}, actor: @actor)
    |> Ash.Query.filter(chain_id in ^chains and not is_nil(auction_address) and state != :failed)
    |> Ash.Query.select([:id, :chain_id, :kind])
    |> Ash.read!()
    |> Enum.filter(&({&1.chain_id, &1.kind} in venues))
  end

  defp read(auction) do
    with {:ok, venue} <- Read.venue(auction),
         {:ok, head} <- Read.head(venue),
         {:ok, held} <- Regents.Autolaunch.get_auction_reading(auction.id, actor: @actor),
         {:ok, disp?} <- displaced?(held, head.block, venue.opts),
         :ok <- newer(held, head.block, disp?),
         {:ok, snap} <- Read.snapshot(venue, head, auction, ladder(held, disp?)),
         :ok <- write(auction.id, snap, disp?) do
      {:ok, MarketState.join(auction.state, snap.state)}
    else
      :not_newer -> {:ok, auction.state}
      {:error, reason} -> {:error, reason}
    end
  end

  defp displaced?(nil, _, _), do: {:ok, false}
  defp displaced?(%{read_block: r}, %{number: n}, _) when n < r, do: {:ok, true}
  defp displaced?(%{read_block: n, block_hash: h}, %{number: n, hash: h}, _), do: {:ok, false}

  defp displaced?(held, _, opts) do
    with {:ok, canonical?} <-
           Rpc.canonical?(%{number: held.read_block, hash: held.block_hash}, opts),
         do: {:ok, not canonical?}
  end

  defp newer(nil, _, _), do: :ok
  defp newer(_, _, true), do: :ok
  defp newer(%{read_block: r}, %{number: n}, false) when n > r, do: :ok
  defp newer(_, _, false), do: :not_newer
  defp ladder(%{page: %Page{ladder: l}}, false), do: l
  defp ladder(_, _), do: nil

  defp write(auction_id, snap, disp?) do
    Ash.transaction([Auction, AuctionReading], fn ->
      with {:ok, %Auction{} = a} <-
             Regents.Autolaunch.get_lab_market_auction_for_update(auction_id, actor: @actor),
           {:ok, held} <- Regents.Autolaunch.get_auction_reading(auction_id, actor: @actor),
           :ok <- newer(held, snap.block, disp?),
           :ok <- project(a, snap),
           :ok <- record(auction_id, held, snap, disp?) do
        :ok
      else
        :not_newer -> :ok
        {:ok, nil} -> Ash.DataLayer.rollback(Auction, :not_found)
        {:error, reason} -> Ash.DataLayer.rollback(Auction, reason)
      end
    end)
    |> case do
      {:ok, :ok} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp project(auction, snap) do
    market = %{
      state: MarketState.join(auction.state, snap.state),
      price: snap.current_clearing_price,
      fields: %{
        minimum_reached: snap.minimum_reached,
        currency_raised: snap.currency_raised,
        floor_price: snap.terms.floor_price,
        token_supply: snap.terms.token_supply
      }
    }

    changed? =
      auction.state != market.state or auction.current_clearing_price != market.price or
        auction.minimum_reached != market.fields.minimum_reached or
        is_nil(auction.currency_raised) or
        not Decimal.eq?(auction.currency_raised, Decimal.new(market.fields.currency_raised)) or
        is_nil(auction.floor_price) or is_nil(auction.token_supply)

    with {:ok, _} <- LabPositions.project(snap.positions),
         :ok <- refresh_row(auction, changed?, market),
         {:ok, _} <- LabProjection.project_token_price(auction.id, snap.price_quote),
         do: :ok
  end

  defp refresh_row(_, false, _), do: :ok

  defp refresh_row(auction, true, m) do
    with {:ok, row} <-
           Regents.Autolaunch.refresh_lab_market_auction(auction, m.state, m.price, m.fields,
             actor: @actor
           ),
         do: LabProjection.project_graduated_token(row)
  end

  defp record(auction_id, nil, snap, _) do
    %{
      auction_id: auction_id,
      read_block: snap.block.number,
      block_hash: snap.block.hash,
      read_at: DateTime.utc_now(),
      degraded: snap.page == :unread,
      market: snap.market,
      page: if(snap.page != :unread, do: snap.page)
    }
    |> Regents.Autolaunch.record_auction_reading(actor: @actor)
    |> written()
  end

  defp record(_, held, snap, disp?) do
    with {:ok, page_changed?} <- page_changed?(held.page, snap.page),
         do: maybe_refresh_reading(held, snap, disp?, page_changed?)
  end

  defp maybe_refresh_reading(held, snap, disp?, page_changed?) do
    unread? = snap.page == :unread

    if disp? or held.degraded != unread? or page_changed? or
         DateTime.diff(DateTime.utc_now(), held.read_at) >= @fresh_s or
         Map.take(held.market, Map.keys(snap.market)) != snap.market do
      attrs = %{
        read_block: snap.block.number,
        block_hash: snap.block.hash,
        read_at: DateTime.utc_now(),
        degraded: unread?,
        market: snap.market
      }

      attrs =
        if (disp? and not unread?) or page_changed?,
          do: Map.put(attrs, :page, snap.page),
          else: attrs

      held |> Regents.Autolaunch.refresh_auction_reading(attrs, actor: @actor) |> written()
    else
      :ok
    end
  end

  defp written({:ok, _}), do: :ok
  defp written({:error, e}), do: {:error, e}
  defp page_changed?(_, p) when p in [nil, :unread], do: {:ok, false}
  defp page_changed?(nil, _), do: {:ok, true}

  defp page_changed?(held, page) do
    with {:ok, p} <- Ash.Type.cast_input(Page, page, []),
         {:ok, now} <- figures(p),
         {:ok, before} <- figures(held),
         do: {:ok, now != before}
  end

  defp figures(page) do
    with {:ok, dumped} <- Ash.Type.dump_to_embedded(Page, page, []),
         do: {:ok, Map.drop(dumped, @read_at)}
  end

  defp degrade(auction_id) do
    case Regents.Autolaunch.get_auction_reading(auction_id, actor: @actor) do
      {:ok, %AuctionReading{degraded: false} = r} ->
        r |> Regents.Autolaunch.degrade_auction_reading(actor: @actor) |> written()

      {:ok, _} ->
        :ok

      {:error, e} ->
        {:error, e}
    end
  end
end
