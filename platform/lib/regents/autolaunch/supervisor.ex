defmodule Regents.Autolaunch.Supervisor do
  @moduledoc false
  use Supervisor
  import Cachex.Spec, only: [expiration: 1, hook: 1]

  alias Regents.Autolaunch.{Chain, ChainHead, CoveredCalls, DexScreener, Earn}
  alias Regents.Autolaunch.{LaunchDiscovery, MarketIntelligence, ReadCache, RegentFacts}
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
        bounded_cache(
          DexScreener.cache(),
          1_000,
          expiration(default: :timer.minutes(1), interval: :timer.seconds(10))
        ),
        bounded_cache(
          Chain.CcaLists.cache(),
          10_000,
          expiration(default: :timer.minutes(30), interval: :timer.minutes(1))
        ),
        bounded_cache(Earn.SharedTerms.cache(), 2_000, expiration(interval: :timer.minutes(1))),
        ReadCache,
        {Task.Supervisor, name: Regents.Autolaunch.TaskSupervisor},
        Stocks.MarketData,
        RegentFacts,
        CoveredCalls.Book,
        bounded_cache(
          Regents.Autolaunch.Options.Adapters.GreekHoldings,
          500,
          expiration(interval: :timer.minutes(1))
        ),
        bounded_cache(Stocks.Assets.cache(), 200, expiration(interval: :timer.minutes(1))),
        bounded_cache(
          :autolaunch_market_intelligence,
          200,
          expiration(interval: :timer.minutes(1))
        ),
        chain_reader_children(serving?)
      ]
      |> List.flatten()
      |> Enum.reject(&is_nil/1)

    Supervisor.init(children, strategy: :one_for_one)
  end

  defp bounded_cache(name, max_entries, exp_spec) do
    Supervisor.child_spec(
      {Cachex,
       name: name,
       expiration: exp_spec,
       hooks: [hook(module: Cachex.Limit.Scheduled, args: {max_entries, [], []})]},
      id: name
    )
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
