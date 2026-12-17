defmodule Regents.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false
  use Boundary,
    top_level?: true,
    deps: [
      Regents,
      RegentsWeb,
      Regents.A2A,
      Regents.Siwa,
      Regents.Stake,
      Regents.Techtree,
      Regents.Keyfleet,
      Regents.Autolaunch,
      Regents.Patchbay
    ]

  use Application

  import Cachex.Spec, only: [expiration: 1, hook: 1]

  @impl true
  def start(_type, _args) do
    case Application.get_env(:regents, :keyfleet_service) do
      nil -> start_site()
      role -> Regents.Application.Keyfleet.start(role)
    end
  end

  defp start_site do
    # Every outbound TLS connection trusts castore's list, not the operating
    # system's: castore drops a compromised root as soon as Mozilla does, which a
    # Debian image can lag by weeks. Req, Finch and Mint read this list through
    # `:public_key.cacerts_get/0`, so it is loaded before anything connects.
    :ok = :public_key.cacerts_load(CAStore.file_path())
    :ok = RegentOAuth.configure(Regents.OAuth)
    :ok = RegentMCPAgents.configure!()
    :ok = Regents.Stake.SnapshotRefresh.attach_failure_notice()
    :ok = Regents.PaymentStream.attach_telemetry()
    :ok = RegentHttp.ErrorSaving.attach()
    :ok = RegentsWeb.VisitLog.Events.attach()

    # Root supervisor uses `:rest_for_one` so a restart of core infrastructure
    # (`EtsOwner`, `TaskSupervisor`, `Repo`, `PubSub`, `ProductActivity`, or
    # `SharedReading`) automatically restarts downstream subscribers and
    # restores PubSub subscriptions, while independent leaf caches (`SupportSupervisor`)
    # and folded products (`ProductsSupervisor`) remain fault-isolated inside
    # their own `:one_for_one` sub-supervisors.
    children =
      [
        RegentsWeb.Telemetry,
        Regents.EtsOwner,
        {Task.Supervisor, name: Regents.TaskSupervisor},
        database_child(),
        {Phoenix.PubSub, name: Regents.PubSub},
        cluster_child(),
        # After PubSub: tracks which folded products have active route traffic so
        # background DB/RPC/HTTP readers stay dormant for inactive products.
        Regents.ProductActivity,
        # After PubSub: the figures every reader they admit sees alike.
        Regents.SharedReading,
        # Fault-isolated leaf caches, task pools, and core shared listeners.
        support_supervisor(),
        # Fault-isolated folded product trees; each restarts cleanly if PubSub or
        # SharedReading above restarts, without affecting sibling products on local crashes.
        products_supervisor(),
        # After the repository and all domain supervisors (caches, Finch pools,
        # Task.Supervisors like Patchbay SiteScan.Tasks): background jobs must
        # start after their dependencies and drain before them on shutdown.
        oban_child(),
        # After Oban: periodic site telemetry measurements (Patchbay operator wallet).
        site_poller_child(),
        # Start to serve requests, typically the last entry
        RegentsWeb.Endpoint,
        metrics_child()
      ]
      |> Enum.reject(&is_nil/1)

    opts = [strategy: :rest_for_one, name: Regents.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp support_supervisor do
    children =
      [
        RegentsWeb.PageMissLog,
        {Regents.RateLimiter, []},
        Regents.SiwaControl.Tokens,
        Regents.Siwa.LocalReadVerifier,
        {RegentsWeb.Plugs.ScannerTarpit, []},
        {Registry, keys: :duplicate, name: RegentsWeb.PaymentStreamListeners},
        Supervisor.child_spec(
          {X402.Extensions.PaymentIdentifier.ETSCache,
           name: Regents.Techtree.SkillsX402ReplayCache},
          id: Regents.Techtree.SkillsX402ReplayCache
        ),
        {Cachex, name: Regents.Account.Agents.HostedAddress.cache()},
        Supervisor.child_spec(
          {Cachex,
           name: :regents_public_read_cache,
           expiration: expiration(interval: :timer.seconds(15)),
           hooks: [hook(module: Cachex.Limit.Scheduled, args: {256, [], []})]},
          id: :regents_public_read_cache
        ),
        {Regents.OpenSea.HoldingsCache, []},
        # Each paired agent's reading from the sign-in service, kept five minutes
        # and shared by the account menu and the Agents page.
        Regents.Account.Agents.ActivityReading,
        # What the papers page shows, kept a minute and shared by every open of it.
        RegentsWeb.PaperProDaily.Feed,
        # Patchbay's home page board figures, kept a minute.
        Regents.Patchbay.Forum.BoardActivity,
        # Each Patchbay question list's thread count, kept a minute.
        Regents.Patchbay.Forum.FeedCount,
        # Room for two Patchbay word searches at once.
        Regents.Patchbay.Forum.SearchSlots,
        # Each agent's reading for an open account menu, unlinked from the page.
        {Task.Supervisor, name: Regents.Account.Agents.Reads},
        # Each product's health read for /api/v1/health, unlinked from the request.
        {Task.Supervisor, name: Regents.Products.Health},
        # After the repository and PubSub: a pairing or the staking figures
        # changed on any Regent site reach the pages showing them.
        shared_changes_child(),
        # After PubSub: a finished ENS lookup announces itself on the topic the
        # signed-in shell listens on.
        Regents.Account.Ens,
        # After SharedReading: the Points board read once for all viewers.
        points_board_child()
      ]
      |> Enum.reject(&is_nil/1)

    supervisor_spec(Regents.SupportSupervisor, children, :one_for_one)
  end

  defp products_supervisor do
    children = [
      product_group(
        Regents.Keyfleet.RootSupervisor,
        [{Regents.Keyfleet.Supervisor, serving?: serving?()}, keyfleet_readings_child()]
      ),
      product_group(
        Regents.Autolaunch.RootSupervisor,
        [{Regents.Autolaunch.Supervisor, serving?: serving?()}, autolaunch_web_child()]
      ),
      product_group(
        Regents.Patchbay.RootSupervisor,
        [{Regents.Patchbay.Supervisor, serving?: serving?()}, patchbay_web_child()]
      ),
      product_group(
        Regents.Techtree.RootSupervisor,
        [Regents.Techtree.Supervisor, techtree_web_child()]
      ),
      Regents.A2A.Supervisor
    ]

    supervisor_spec(Regents.ProductsSupervisor, children, :one_for_one)
  end

  defp product_group(name, children) do
    supervisor_spec(name, Enum.reject(children, &is_nil/1), :rest_for_one)
  end

  defp supervisor_spec(name, children, strategy) do
    %{
      id: name,
      type: :supervisor,
      start: {Supervisor, :start_link, [children, [strategy: strategy, name: name]]}
    }
  end

  defp database_child do
    if Application.get_env(:regents, :database_startup_enabled, false),
      do: Regents.Repo
  end

  defp cluster_child do
    if serving?() and System.get_env("FLY_APP_NAME", "") != "" and
         System.get_env("FLY_PRIVATE_IP", "") != "" do
      Regents.Cluster
    end
  end

  defp shared_changes_child do
    if Application.get_env(:regents, :database_startup_enabled, false),
      do: Regents.SharedChanges
  end

  # AshOban adds a queue and a sweep for every trigger in the site's domains. Every
  # job writes, so the read-only venue (`Regents.read_only?/0`) runs none.
  # Development runs queues for interactive jobs while leaving background crons
  # off unless `REGENTS_DEV_OBAN_CRON=true` enables them.
  defp oban_child do
    if Application.get_env(:regents, :database_startup_enabled, false) and
         not Regents.read_only?() do
      config =
        AshOban.config(
          Application.fetch_env!(:regents, :ash_domains),
          staking_jobs(Application.fetch_env!(:regents, Oban))
        )
        |> folded_crons()

      {Oban, dev_cron(config)}
    end
  end

  defp folded_crons(config) do
    if Application.get_env(:regents, :folded_crons_enabled, true) do
      config
    else
      update_in(config, [:cron, :crontab], &Enum.reject(&1, fn entry -> folded_cron?(entry) end))
    end
  end

  defp folded_cron?(entry) do
    worker = elem(entry, 1)
    name = Atom.to_string(worker)

    String.starts_with?(name, "Elixir.Regents.Keyfleet.") or
      String.starts_with?(name, "Elixir.Regents.Autolaunch.") or
      String.starts_with?(name, "Elixir.Regents.Patchbay.") or
      String.starts_with?(name, "Elixir.Regents.Techtree.")
  end

  defp dev_cron(config) do
    cond do
      Application.get_env(:regents, :oban_cron_enabled, true) ->
        config

      Application.get_env(:regents, :staking_snapshot_refresh_enabled, false) ->
        update_in(config, [:cron, :crontab], &only_snapshot_refresh/1)

      true ->
        Keyword.put(config, :cron, false)
    end
  end

  defp only_snapshot_refresh(entries),
    do: Enum.filter(entries, &match?({_, Regents.Stake.SnapshotRefresh}, &1))

  defp staking_jobs(config) do
    if Application.get_env(:regents, :staking_snapshot_refresh_enabled, false),
      do: config,
      else: update_in(config, [:cron, :crontab], &without_snapshot_refresh/1)
  end

  defp without_snapshot_refresh(entries),
    do: Enum.reject(entries, &match?({_, Regents.Stake.SnapshotRefresh}, &1))

  # The Points board is read only where pages are served, so a task never reads
  # the database before it asks to. The read-only venue has no one signed in to
  # show it to, and no grant on the Points tables.
  defp points_board_child do
    if serving?() and not Regents.read_only?(), do: Regents.Account.Points.Board
  end

  # Keyfleet's shared readings are read only where pages are served, so a task
  # never reads the database before it asks to.
  defp keyfleet_readings_child do
    if serving?(), do: RegentsWeb.Keyfleet.Supervisor
  end

  defp autolaunch_web_child do
    if serving?(), do: RegentsWeb.Autolaunch.Supervisor
  end

  defp patchbay_web_child do
    if serving?(), do: RegentsWeb.Patchbay.Supervisor
  end

  defp techtree_web_child do
    if serving?(), do: RegentsWeb.Techtree.Supervisor
  end

  defp serving?, do: Phoenix.Endpoint.server?(:regents, RegentsWeb.Endpoint)

  # Metrics are served beside the site, never by a process that only runs a task.
  defp metrics_child do
    if serving?(), do: RegentsWeb.Metrics
  end

  defp site_poller_child do
    if serving?() and Application.get_env(:regents, :database_startup_enabled, false) and
         not Regents.read_only?() do
      RegentsWeb.Telemetry.site_poller()
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    RegentsWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
