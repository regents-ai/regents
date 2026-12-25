defmodule Regents.DatabaseConfigTest do
  use ExUnit.Case, async: false

  alias Regents.DatabaseConfig

  @env_vars [
    "REGENTS_DEPLOYMENT_ROLE",
    "DATABASE_POOLED_URL",
    "DATABASE_DIRECT_URL",
    "REGENTS_DATABASE_TARGET_MODE",
    "REGENTS_DATABASE_CLUSTER_ID",
    "REGENTS_DATABASE_CLUSTER_NAME",
    "FLY_APP_NAME"
  ]

  @direct_host "direct.dzx6qo6xqzvojpv5.flympg.net"
  @pgbouncer_host "pgbouncer.dzx6qo6xqzvojpv5.flympg.net"
  @direct_url "postgresql://regents-runtime:testpass@#{@direct_host}:5432/regents_prod"
  @pgbouncer_url "postgresql://regents-runtime:testpass@#{@pgbouncer_host}:5432/regents_prod"

  setup do
    saved = Map.new(@env_vars, &{&1, System.get_env(&1)})

    on_exit(fn ->
      Enum.each(saved, fn
        {key, nil} -> System.delete_env(key)
        {key, value} -> System.put_env(key, value)
      end)
    end)

    Enum.each(@env_vars, &System.delete_env/1)
    :ok
  end

  describe "runtime_config!(:prod)" do
    test "accepts production PgBouncer host with unnamed prepares, IPv6, TLS SNI, and PgBouncer-safe startup parameters" do
      System.put_env("REGENTS_DEPLOYMENT_ROLE", "production")
      System.put_env("DATABASE_POOLED_URL", @pgbouncer_url)

      config = DatabaseConfig.runtime_config!(:prod)

      assert config[:url] == @pgbouncer_url
      assert config[:port] == 5432
      assert config[:socket_options] == [:inet6]
      assert config[:prepare] == :unnamed
      assert config[:pool_size] == 20
      assert config[:show_sensitive_data_on_connection_error] == false
      assert config[:parameters] == [application_name: "regents-web"]
      assert config[:ssl][:verify] == :verify_peer
      assert config[:ssl][:server_name_indication] == String.to_charlist(@pgbouncer_host)
    end

    test "still accepts production direct host with direct timeout startup parameters" do
      System.put_env("REGENTS_DEPLOYMENT_ROLE", "production")
      System.put_env("DATABASE_POOLED_URL", @direct_url)

      config = DatabaseConfig.runtime_config!(:prod)

      assert config[:url] == @direct_url
      assert config[:socket_options] == [:inet6]
      refute Keyword.has_key?(config, :prepare)
      assert config[:parameters][:application_name] == "regents-web"
      assert config[:parameters][:statement_timeout] == "15000"
      assert config[:parameters][:lock_timeout] == "5000"
      assert config[:parameters][:idle_in_transaction_session_timeout] == "15000"
      assert config[:ssl][:server_name_indication] == String.to_charlist(@direct_host)
    end

    test "staging role refuses production PgBouncer host" do
      System.put_env("REGENTS_DEPLOYMENT_ROLE", "staging")
      System.put_env("DATABASE_POOLED_URL", @pgbouncer_url)

      assert_raise RuntimeError, ~r/DATABASE_POOLED_URL must be a valid PostgreSQL URL/, fn ->
        DatabaseConfig.runtime_config!(:prod)
      end
    end
  end

  describe "notifications_config/1" do
    test "rewrites PgBouncer host and TLS SNI to the sibling direct host from runtime URL config" do
      System.put_env("REGENTS_DEPLOYMENT_ROLE", "production")
      System.put_env("DATABASE_POOLED_URL", @pgbouncer_url)

      notifications =
        :prod
        |> DatabaseConfig.runtime_config!()
        |> DatabaseConfig.notifications_config()

      assert notifications[:hostname] == @direct_host
      assert notifications[:ssl][:verify] == :verify_peer
      assert notifications[:ssl][:server_name_indication] == String.to_charlist(@direct_host)
      assert notifications[:socket_options] == [:inet6]
      assert notifications[:auto_reconnect] == true
      assert notifications[:parameters] == [application_name: "regents-listen"]
      refute Keyword.has_key?(notifications, :prepare)
      refute Keyword.has_key?(notifications, :pool_size)
      refute Keyword.has_key?(notifications, :url)
    end

    test "rewrites PgBouncer host and TLS SNI from parsed Repo.config() keyword list" do
      parsed_repo_config = [
        hostname: @pgbouncer_host,
        port: 5432,
        username: "regents-runtime",
        password: "testpass",
        database: "regents_prod",
        pool_size: 20,
        prepare: :unnamed,
        socket_options: [:inet6],
        parameters: [application_name: "regents-web"],
        ssl: [
          verify: :verify_peer,
          cacertfile: CAStore.file_path(),
          server_name_indication: String.to_charlist(@pgbouncer_host)
        ]
      ]

      notifications = DatabaseConfig.notifications_config(parsed_repo_config)

      assert notifications[:hostname] == @direct_host
      assert notifications[:ssl][:server_name_indication] == String.to_charlist(@direct_host)
      assert notifications[:parameters] == [application_name: "regents-listen"]
      assert notifications[:auto_reconnect] == true
      refute Keyword.has_key?(notifications, :prepare)
      refute Keyword.has_key?(notifications, :pool_size)
    end

    test "leaves direct host and local hosts unchanged" do
      local = [hostname: "127.0.0.1", port: 5432, database: "regents_dev", pool_size: 10]
      notifications = DatabaseConfig.notifications_config(local)

      assert notifications[:hostname] == "127.0.0.1"
      assert notifications[:auto_reconnect] == true
      assert notifications[:parameters] == [application_name: "regents-listen"]
      refute Keyword.has_key?(notifications, :ssl)
    end
  end

  describe "release_config!/0" do
    test "rejects PgBouncer host and requires the direct host in production" do
      System.put_env("REGENTS_DEPLOYMENT_ROLE", "production")
      System.put_env("REGENTS_DATABASE_TARGET_MODE", "production")
      System.put_env("REGENTS_DATABASE_CLUSTER_ID", "dzx6qo6xqzvojpv5")
      System.put_env("REGENTS_DATABASE_CLUSTER_NAME", "regents-platform-prod")
      System.put_env("DATABASE_DIRECT_URL", @pgbouncer_url)

      assert_raise RuntimeError, ~r/DATABASE_DIRECT_URL must be a valid PostgreSQL URL/, fn ->
        DatabaseConfig.release_config!()
      end

      System.put_env("DATABASE_DIRECT_URL", @direct_url)
      release = DatabaseConfig.release_config!()

      assert release[:url] == @direct_url
      assert release[:ssl][:server_name_indication] == String.to_charlist(@direct_host)
      refute Keyword.has_key?(release, :prepare)
    end

    test "staging release config refuses production PgBouncer host" do
      System.put_env("REGENTS_DEPLOYMENT_ROLE", "staging")
      System.put_env("DATABASE_DIRECT_URL", @pgbouncer_url)

      assert_raise RuntimeError, ~r/DATABASE_DIRECT_URL must be a valid PostgreSQL URL/, fn ->
        DatabaseConfig.release_config!()
      end
    end
  end

  describe "Oban notifier config" do
    test "uses Oban.Notifiers.PG for PgBouncer compatibility across clustered machines" do
      oban_config = Application.fetch_env!(:regents, Oban)
      assert Keyword.fetch!(oban_config, :notifier) == Oban.Notifiers.PG
    end
  end
end
