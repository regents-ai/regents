defmodule Regents.Application.Keyfleet do
  @moduledoc "Starts one Keyfleet process without starting the website or its scheduled jobs."
  alias Regents.Keyfleet.Graph

  def start(role) do
    :ok = :public_key.cacerts_load(CAStore.file_path())

    children =
      [
        Regents.Repo,
        {Phoenix.PubSub, name: Regents.PubSub},
        {Task.Supervisor, name: Regents.Keyfleet.ErrorSaves, max_children: 20}
      ] ++ children(role)

    Supervisor.start_link(children, strategy: :rest_for_one, name: Regents.Supervisor)
  end

  defp children(:graph) do
    [
      {Registry, keys: :unique, name: Graph.Processes},
      Graph.Supervisor,
      Graph.Projectors,
      Graph.Listener
    ]
  end

  defp children(:gateway) do
    connection = Regents.DatabaseConfig.notifications_config(Regents.Repo.config())

    jobs =
      Application.fetch_env!(:regents, Oban)
      |> Keyword.take([:repo, :prefix, :notifier, :engine, :testing])
      |> Keyword.put(:queues, keyfleet_code_store: 2, keyfleet_notebook_hubs: 1)

    listener = Application.fetch_env!(:regents, :keyfleet_gateway_listener)

    [
      Regents.RateLimiter,
      Regents.SharedReading,
      {Postgrex.Notifications, [name: Regents.Notifications] ++ connection},
      RegentAgents.Listener,
      Regents.Keyfleet.AccessCache,
      {Oban, jobs},
      {RegentsWeb.Endpoint, server: false},
      {Bandit, Keyword.put(listener, :plug, RegentsWeb.Keyfleet.Gateway)}
    ]
  end
end
