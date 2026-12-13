defmodule Regents.Test.GoldenPathDB do
  @moduledoc """
  Shared seeded-PostgreSQL test harness and Everystate JSONL trace conformance
  runner for all 8 golden-path E2E and conformance suites.

  Starts `Regents.Repo` once per VM against a local throwaway/test database
  (`REGENTS_TEST_DB`, default `"regents_golden_paths_test"`), prepares every
  product schema via `Regents.Release.prepare_database!/1` plus external
  `regent_names` test tables, and provides deterministic fixture seeders and
  live `everystate conform` verification helpers.
  """
  use Boundary, top_level?: true, check: [out: false]

  alias Regents.Account.Accounts
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Repo

  @sys %SystemActor{}

  @extra_names_ddl [
    """
    CREATE TABLE IF NOT EXISTS regent_names.basenames_mint_allowances (
      parent_node varchar(255) NOT NULL,
      address varchar(255) NOT NULL,
      parent_name varchar(255) NOT NULL,
      snapshot_block_number bigint NOT NULL DEFAULT 1,
      snapshot_total integer NOT NULL DEFAULT 0,
      free_mints_used integer NOT NULL DEFAULT 0,
      created_at timestamp(6) without time zone NOT NULL DEFAULT NOW(),
      updated_at timestamp(6) without time zone NOT NULL DEFAULT NOW(),
      PRIMARY KEY (parent_node, address)
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS regent_names.basenames_mints (
      id bigserial PRIMARY KEY,
      parent_node varchar(255) NOT NULL,
      parent_name varchar(255) NOT NULL,
      label varchar(255) NOT NULL,
      fqdn varchar(255) NOT NULL,
      node varchar(255) NOT NULL,
      ens_fqdn varchar(255),
      ens_node varchar(255),
      owner_address varchar(255) NOT NULL,
      tx_hash varchar(255),
      ens_tx_hash varchar(255),
      ens_assigned_at timestamp(6) without time zone,
      payment_tx_hash varchar(255),
      payment_chain_id bigint,
      price_wei bigint,
      is_free boolean NOT NULL DEFAULT false,
      is_in_use boolean NOT NULL DEFAULT false,
      created_at timestamp(6) without time zone NOT NULL DEFAULT NOW(),
      claim_status varchar(64) NOT NULL DEFAULT 'reserved',
      upgrade_tx_hash varchar(255),
      upgraded_at timestamp(0) without time zone,
      formation_agent_slug varchar(255),
      attached_agent_slug varchar(255)
    )
    """,
    """
    CREATE UNIQUE INDEX IF NOT EXISTS basenames_mints_node_unique
      ON regent_names.basenames_mints (node)
    """,
    """
    CREATE TABLE IF NOT EXISTS regent_names.basenames_payment_credits (
      id bigserial PRIMARY KEY,
      parent_node varchar(255) NOT NULL,
      parent_name varchar(255) NOT NULL,
      address varchar(255) NOT NULL,
      payment_tx_hash varchar(255) NOT NULL,
      payment_chain_id bigint,
      price_wei bigint NOT NULL DEFAULT 0,
      consumed_at timestamp(6) without time zone,
      consumed_node varchar(255),
      consumed_fqdn varchar(255),
      created_at timestamp(6) without time zone NOT NULL DEFAULT NOW()
    )
    """
  ]

  @sup_name Regents.Test.GoldenPathSupervisor

  @doc "Ensures Postgres, PubSub, RateLimiter, Endpoint, Oban, and all schemas are ready."
  def ensure_started! do
    :global.trans({__MODULE__, :ensure_started}, fn ->
      {:ok, _} = Application.ensure_all_started(:phoenix)
      {:ok, _} = Application.ensure_all_started(:ecto_sql)
      {:ok, _} = Application.ensure_all_started(:postgrex)
      {:ok, _} = Application.ensure_all_started(:oban)
      {:ok, _} = Application.ensure_all_started(:nebulex)
      {:ok, _} = Application.ensure_all_started(:nebulex_local)

      privy_cfg = Application.get_env(:regents, :privy, [])

      if is_nil(Keyword.get(privy_cfg, :app_id)) do
        Application.put_env(
          :regents,
          :privy,
          Keyword.put(privy_cfg, :app_id, "test-privy-app-id")
        )
      end

      ensure_supervisor!()

      ensure_process!(Regents.PubSub, {Phoenix.PubSub, name: Regents.PubSub})
      ensure_process!(Regents.RateLimiter, Regents.RateLimiter)
      ensure_process!(Regents.EtsOwner, Regents.EtsOwner)
      ensure_process!(Regents.ProductActivity, Regents.ProductActivity)
      ensure_process!(Regents.A2A.TaskLock, Regents.A2A.TaskLock)
      ensure_process!(RegentsWeb.PaperProDaily.Feed, RegentsWeb.PaperProDaily.Feed)

      ensure_process!(
        Regents.Products.Health,
        {Task.Supervisor, name: Regents.Products.Health}
      )

      ensure_process!(RegentsWeb.Endpoint, {RegentsWeb.Endpoint, server: false})

      ensure_repo!()

      if is_nil(Oban.Registry.whereis(Oban)) do
        ensure_child!({Oban, name: Oban, repo: Repo, prefix: "regents_app", testing: :manual})
      end

      :ok
    end)
  end

  defp ensure_supervisor! do
    case Process.whereis(@sup_name) do
      nil ->
        case DynamicSupervisor.start_link(strategy: :one_for_one, name: @sup_name) do
          {:ok, pid} ->
            Process.unlink(pid)
            :ok

          {:error, {:already_started, _pid}} ->
            :ok
        end

      _pid ->
        :ok
    end
  end

  defp ensure_process!(name, child_spec) do
    if is_nil(Process.whereis(name)) do
      ensure_child!(child_spec)
    else
      :ok
    end
  end

  defp ensure_child!(child_spec) do
    case DynamicSupervisor.start_child(@sup_name, child_spec) do
      {:ok, _pid} -> :ok
      {:ok, _pid, _info} -> :ok
      {:error, {:already_started, _pid}} -> :ok
      {:error, :already_present} -> :ok
      {:error, reason} -> raise "Failed to start #{inspect(child_spec)}: #{inspect(reason)}"
    end
  end

  defp ensure_repo! do
    if is_nil(Process.whereis(Repo)) do
      db_name = Elixir.System.get_env("REGENTS_TEST_DB", "regents_golden_paths_test")

      user =
        Elixir.System.get_env("REGENTS_TEST_DB_USER") || Elixir.System.get_env("USER") ||
          "postgres"

      password = Elixir.System.get_env("REGENTS_TEST_DB_PASSWORD")
      host = Elixir.System.get_env("PGHOST", "127.0.0.1")
      port = String.to_integer(Elixir.System.get_env("PGPORT", "5432"))

      repo_opts = [
        username: user,
        password: password,
        hostname: host,
        port: port,
        database: db_name,
        pool: Ecto.Adapters.SQL.Sandbox,
        pool_size: 10
      ]

      case Ecto.Adapters.Postgres.storage_up(repo_opts) do
        :ok -> :ok
        {:error, :already_up} -> :ok
        {:error, reason} -> raise "Failed to create test database #{db_name}: #{inspect(reason)}"
      end

      Application.put_env(:regents, Repo, repo_opts)
      ensure_child!({Repo, repo_opts})
      Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)
    end

    unless :persistent_term.get({__MODULE__, :db_prepared}, false) do
      Regents.Release.prepare_database!(Repo)
      Enum.each(@extra_names_ddl, &Repo.query!/1)
      :persistent_term.put({__MODULE__, :db_prepared}, true)
    end

    :ok
  end

  @doc "Runs a function inside an isolated Ecto Sandbox rollback transaction (supporting nested Ash savepoints)."
  def in_rollback(fun) when is_function(fun, 0) do
    Ecto.Adapters.SQL.Sandbox.checkin(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, :manual)
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo, sandbox: true)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

    try do
      fun.()
    after
      Ecto.Adapters.SQL.Sandbox.checkin(Repo)
      Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)
    end
  end

  @doc "Generates a unique deterministic lowercase EVM address for tests."
  def unique_wallet(prefix \\ "a") do
    n = System.unique_integer([:positive, :monotonic])
    hex = n |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(38, "0")
    "0x" <> String.slice(prefix <> "0", 0, 2) <> hex
  end

  @doc "Seeds a real `HumanAccount` row in `regent_names.platform_human_users`."
  def seed_human_account(opts \\ []) do
    privy_id = Keyword.get(opts, :privy_user_id, "did:privy:gp_#{Ecto.UUID.generate()}")
    wallet = Keyword.get(opts, :wallet_address, unique_wallet("1a"))
    wallets = Keyword.get(opts, :wallet_addresses, [wallet])

    {:ok, account} =
      Accounts.register_verified(privy_id, wallet, wallets, %{}, actor: @sys)

    account
  end

  @doc """
  Writes recorded real-execution state transitions as JSONL and verifies them
  against the golden path's TLA+ specification via `formal/check.sh --conform`.
  """
  def assert_trace_conforms!(path_id, trace_steps)
      when is_binary(path_id) and is_list(trace_steps) do
    repo_root = Path.expand("../../..", __DIR__)

    tmp_path =
      Path.join(
        System.tmp_dir!(),
        "gp_trace_#{path_id}_#{System.unique_integer([:positive])}.jsonl"
      )

    lines = Enum.map_join(trace_steps, "\n", &Jason.encode!/1) <> "\n"
    File.write!(tmp_path, lines)

    try do
      {output, status} =
        System.cmd("sh", ["formal/check.sh", "--conform", path_id, tmp_path],
          cd: repo_root,
          stderr_to_stdout: true
        )

      if status != 0 do
        raise """
        Live trace conformance failed for golden path `#{path_id}` (exit #{status}):
        #{output}
        Trace:
        #{lines}
        """
      end

      :ok
    after
      File.rm(tmp_path)
    end
  end
end
