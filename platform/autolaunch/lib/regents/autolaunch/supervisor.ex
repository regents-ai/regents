defmodule Regents.Autolaunch.Supervisor do
  @moduledoc false
  use Supervisor
  import Cachex.Spec, only: [expiration: 1, hook: 1]

  alias Regents.Autolaunch.{Chain, ChainHead, CoveredCalls, DexScreener, Earn}
  alias Regents.Autolaunch.{LaunchDiscovery, MarketIntelligence, RegentFacts}
  alias Regents.Autolaunch.Stocks

  alias Regents.Autolaunch.StoredImage.{Resizer, SizeCache}

  def start_link(opts), do: Supervisor.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(opts) do
    :ok = Regents.Autolaunch.load_deployments!()
    serving? = Keyword.get(opts, :serving?, false)

    children =
      [
        {SizeCache, max_size: 300, gc_memory_check_interval: :timer.seconds(3)},
        Resizer,
        Supervisor.child_spec(
          {Cachex,
           name: DexScreener.cache(),
           expiration: expiration(default: :timer.minutes(1), interval: :timer.seconds(10)),
           hooks: [hook(module: Cachex.Limit.Scheduled, args: {1_000, [], []})]},
          id: DexScreener.cache()
        ),
        Supervisor.child_spec(
          {Cachex,
           name: Chain.CcaLists.cache(),
           expiration: expiration(default: :timer.minutes(30), interval: :timer.minutes(1)),
           hooks: [hook(module: Cachex.Limit.Scheduled, args: {10_000, [], []})]},
          id: Chain.CcaLists.cache()
        ),
        Supervisor.child_spec({Cachex, name: Earn.SharedTerms.cache()},
          id: Earn.SharedTerms.cache()
        ),
        {Task.Supervisor, name: Regents.Autolaunch.TaskSupervisor},
        Stocks.MarketData,
        RegentFacts,
        CoveredCalls.Book,
        Supervisor.child_spec({Cachex, name: Regents.Autolaunch.Options.Adapters.GreekHoldings},
          id: Regents.Autolaunch.Options.Adapters.GreekHoldings
        ),
        Supervisor.child_spec({Cachex, name: Stocks.Assets.cache()},
          id: Stocks.Assets.cache()
        ),
        Supervisor.child_spec({Cachex, name: :autolaunch_market_intelligence},
          id: :autolaunch_market_intelligence
        ),
        chain_reader_children(serving?)
      ]
      |> List.flatten()
      |> Enum.reject(&is_nil/1)

    Supervisor.init(children, strategy: :one_for_one)
  end

  defp chain_reader_children(true) do
    if not Regents.read_only?() and
         Application.get_env(:regents, :autolaunch_chain_polling_enabled, true) do
      LaunchDiscovery.Count.children() ++
        ChainHead.children() ++
        CoveredCalls.PriceLine.children() ++ [MarketIntelligence.Refresher]
    end
  end

  defp chain_reader_children(false), do: nil
end
