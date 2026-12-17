defmodule Regents.Autolaunch.ChainWatch do
  @moduledoc false
  use Oban.Worker,
    queue: :autolaunch_default,
    max_attempts: 1,
    unique: [period: :infinity, states: :incomplete]

  alias Regents.Autolaunch.{AuctionActivity, AuctionMarket, TokenTrades}
  alias Regents.Autolaunch.CoveredCalls.Sales
  alias Regents.Autolaunch.Robinhood.Discovery
  alias Regents.Chain.Refresh, as: ChainRefresh
  alias Regents.ProductActivity

  @impl Oban.Worker
  def perform(%Oban.Job{} = job) do
    market =
      if ProductActivity.cron_allowed?(:autolaunch, job),
        do: AuctionMarket.jobs() ++ TokenTrades.jobs(),
        else: []

    (market ++ Discovery.jobs() ++ AuctionActivity.jobs() ++ Sales.jobs())
    |> Enum.each(&Oban.insert!/1)

    :ok
  end

  defdelegate soon(changeset), to: ChainRefresh
end
