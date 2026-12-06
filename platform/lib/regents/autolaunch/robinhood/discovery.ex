defmodule Regents.Autolaunch.Robinhood.Discovery do
  @moduledoc false
  use Oban.Worker,
    queue: :autolaunch_chain,
    max_attempts: 20,
    unique: [period: :infinity, states: :incomplete]

  @behaviour Regents.Chain.Refresh

  require Ash.Query
  require Logger
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{Auction, ChainWatch, LabProjection, LaunchReviews}
  alias Regents.Autolaunch.Auction.MarketState
  alias Regents.Autolaunch.Robinhood.{Lab, Launchpad}
  alias Regents.Autolaunch.Stocks.LaunchActions
  alias Regents.Chain.Refresh, as: ChainRefresh

  @actor %System{}
  @unavailable [:chain_unavailable, :invalid_chain_response, :invalid_block_header, :wrong_chain]
  @page 200
  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    case pass() do
      :ok ->
        {:snooze, if(Lab.test_chain?(), do: 1, else: 300)}

      {:error, reason} when reason in @unavailable ->
        Logger.warning("Robinhood launches not read (#{reason}); reading again in a minute")
        {:snooze, 60}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @impl Oban.Worker
  def backoff(%Oban.Job{}), do: 60
  def jobs, do: if(Lab.configured?(), do: [new(%{})], else: [])

  @impl ChainRefresh
  def refresh(chain_id) do
    if Lab.chain?(chain_id) and not Regents.Autolaunch.Prelaunch.read_only?(),
      do: ChainWatch.soon(new(%{}))

    :ok
  end

  def pass do
    with {:ok, head} <- Launchpad.head(),
         {:ok, next} <- Launchpad.next_launch_id(head) do
      known = known(head.chain_id)

      1..(next - 1)//1
      |> Stream.reject(&MapSet.member?(known, &1))
      |> Enum.take(@page)
      |> Enum.each(&discover(head, &1))
    end
  end

  defp known(chain_id) do
    Auction
    |> Ash.Query.for_read(:market, %{}, actor: @actor)
    |> Ash.Query.filter(chain_id == ^chain_id and not is_nil(launch_id))
    |> Ash.Query.select([:launch_id])
    |> Ash.read!()
    |> MapSet.new(& &1.launch_id)
  end

  defp discover(head, launch_id) do
    with {:ok, launch} <- Launchpad.launch(head, launch_id),
         {:ok, review} <- review(head.chain_id, launch),
         {:ok, _auction} <- Ash.transaction(Auction, fn -> project(head, launch, review) end) do
      :ok
    else
      {:error, reason} ->
        Logger.warning("Robinhood launch #{launch_id} not listed: #{inspect(reason)}")
    end
  end

  defp review(chain_id, launch) do
    Regents.Autolaunch.matching_robinhood_launch_review(
      chain_id,
      launch.launcher,
      launch.name,
      launch.symbol,
      launch.stock.address,
      actor: @actor
    )
  end

  defp project(head, launch, review) do
    with {:ok, auction} <- record(head, launch, origin(review)),
         :ok <- LabProjection.project_graduated_token(auction),
         :ok <- adopt(review, launch) do
      auction
    else
      {:error, reason} -> Ash.DataLayer.rollback(Auction, reason)
    end
  end

  defp origin(nil), do: {:chain, nil, %{}}

  defp origin(%{human_account_id: account_id} = review),
    do: {:site, account_id, Map.take(review, [:telegram, :discord, :links])}

  defp adopt(nil, _launch), do: :ok

  defp adopt(review, launch) do
    with {:ok, _adopted} <-
           Regents.Autolaunch.adopt_robinhood_launch_review(review, actor: @actor) do
      LaunchReviews.clear_draft(:memestock, review.human_account_id, launch.name, launch.symbol)
    end
  end

  defp record(head, launch, {origin, creator_id, links}) do
    Regents.Autolaunch.record_launch_auction(
      Map.merge(links, %{
        kind: :stocks,
        origin: origin,
        chain_id: head.chain_id,
        auction_address: launch.auction,
        creator_human_account_id: creator_id,
        creator_address: launch.launcher,
        title: launch.name,
        summary: launch.description,
        token_symbol: String.slice(launch.symbol, 0, 16),
        website: launch.website,
        image: launch.image,
        featured: false,
        state:
          MarketState.observed(launch.lifecycle, head.clock, launch.start_block, launch.end_block),
        quote_token_address: launch.stock.address,
        quote_token_symbol: launch.stock.symbol,
        quote_token_decimals: launch.stock.decimals,
        current_clearing_price: "0",
        required_currency_raised: Integer.to_string(LaunchActions.required_stock_raised()),
        treasury_address: launch.launchpad,
        contracts_version: launch.contracts_version,
        token_address: launch.token,
        launch_id: launch.launch_id,
        start_block: launch.start_block,
        end_block: launch.end_block
      }),
      actor: @actor
    )
  end
end
