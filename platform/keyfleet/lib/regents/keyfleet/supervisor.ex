defmodule Regents.Keyfleet.Supervisor do
  @moduledoc """
  Keyfleet's processes that run here: only those that keep what they are
  given in memory, read nothing outside the one database and PubSub, and write
  nothing but the site's errors. They are the task supervisor
  `Regents.Keyfleet.ErrorSaves`, under which a failure a page read rescued is
  saved beside the page (`RegentsWeb.Keyfleet.PageRead`; past twenty at once, a
  failure is only logged); the access cache (`Regents.Keyfleet.AccessCache`):
  who was let into a fleet's notebooks or code lately, cleared at once through
  PubSub when a Key changes hands; the keep of what waits for each Key's holder
  (`Regents.Keyfleet.Chain.RewardsWaiting`), a table it owns, which the page
  reading the chain writes into; and, where pages are served, the agents here
  in each fleet (`Regents.Keyfleet.Agents.Here`), read from the database once
  for every open page. `Regents.Application` starts it after PubSub and
  `Regents.SharedReading`, saying whether pages are served (`serving?`).
  Keyfleet's other processes come with the slice that starts them
  (`SOURCE.json`, `not_started`).
  """
  use Supervisor

  import Cachex.Spec, only: [expiration: 1, hook: 1]

  def start_link(serving?: serving?),
    do: Supervisor.start_link(__MODULE__, serving?, name: __MODULE__)

  defp local_graph(true) do
    if Application.fetch_env!(:regents, :keyfleet_graph)[:enabled] do
      [
        {Registry, keys: :unique, name: Regents.Keyfleet.Graph.Processes},
        Regents.Keyfleet.Graph.Supervisor,
        Regents.Keyfleet.Graph.Projectors
      ]
    else
      []
    end
  end

  defp local_graph(false), do: []

  @impl true
  def init(serving?) do
    Supervisor.init(
      ([
         {Task.Supervisor, name: Regents.Keyfleet.ErrorSaves, max_children: 20},
         Regents.Keyfleet.AccessCache,
         Supervisor.child_spec(
           {Cachex,
            name: Regents.Keyfleet.Fleets.Cache.cache(),
            expiration: expiration(interval: :timer.seconds(15)),
            hooks: [hook(module: Cachex.Limit.Scheduled, args: {1_000, [], []})]},
           id: Regents.Keyfleet.Fleets.Cache.cache()
         ),
         Supervisor.child_spec(
           {Cachex,
            name: :keyfleet_read_cache,
            expiration: expiration(interval: :timer.seconds(15)),
            hooks: [hook(module: Cachex.Limit.Scheduled, args: {500, [], []})]},
           id: :keyfleet_read_cache
         ),
         Regents.Keyfleet.Fleets.Cache,
         Regents.Keyfleet.Onboarding.Guard,
         Regents.Keyfleet.Chain.RewardsWaiting,
         if(serving?, do: Regents.Keyfleet.Graph.Client),
         if(serving?, do: Regents.Keyfleet.Agents.Here),
         if(serving?, do: Regents.Keyfleet.Seasons.CoinList),
         if(serving?, do: Regents.Keyfleet.Flight.WaitBroker),
         if(serving?, do: Regents.Keyfleet.Flight.LeaseReaper)
       ] ++ local_graph(serving?))
      |> Enum.reject(&is_nil/1),
      strategy: :one_for_one
    )
  end
end
