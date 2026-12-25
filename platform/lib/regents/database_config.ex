defmodule Regents.DatabaseConfig do
  @moduledoc false

  @cluster_id "dzx6qo6xqzvojpv5"
  @cluster_name "regents-platform-prod"
  @production_database_host "direct.dzx6qo6xqzvojpv5.flympg.net"
  @production_pgbouncer_host "pgbouncer.dzx6qo6xqzvojpv5.flympg.net"
  # Superseded identities refused in production configuration: the legacy
  # platform application and the retired rehearsal cluster.
  @production_identities ["platform-phx", "regents-pg-test", "nvwq9ozp9ye03kl1"]
  @production_hosts [@production_database_host, @production_pgbouncer_host]
  @production_direct_hosts [@production_database_host]
  @staging_hosts ["regents-staging-db.flycast", "regents-staging-db.internal"]
  # The staging role can never reach production, so its refusals name production's
  # cluster, database hosts, and web application wherever they could appear in a
  # URL -- host, database, or credentials -- not only as the hostname the
  # allowlist already rejects. These terms are staging's alone: production runs as
  # the Fly application regents-sh-web, so refusing that name on the production
  # role would refuse production's own release commands.
  @staging_refusals [
    @cluster_id,
    @production_database_host,
    @production_pgbouncer_host,
    "regents-sh-web" | @production_identities
  ]
  # The read-only venue's one login. The live database holds it to reading a short
  # list of tables (priv/reader/grants.sql), so a site given it cannot write.
  @reader_login "regents_preview_reader"
  # Connections one running site keeps open to the shared database (serves all
  # folded products' LiveViews and Oban queues in one VM via PgBouncer).
  @server_pool_size 20
  # The read-only venue keeps fewer: with its one listening connection it holds
  # three, under the login's own limit of four (priv/reader/grants.sql).
  @reader_pool_size 2
  @deployment_role_variable "REGENTS_DEPLOYMENT_ROLE"
  @deployment_role_error ~s(REGENTS_DEPLOYMENT_ROLE must be set to "production", "staging" or "reader")
  @reader_login_error "DATABASE_POOLED_URL must sign in as #{@reader_login} in the reader role"
  @reader_migration_error "the reader role only reads: it never migrates"
  @production_target_error "database migration requires production mode for cluster dzx6qo6xqzvojpv5 named regents-platform-prod"

  def runtime_config!(:prod) do
    case deployment_role!() do
      :production ->
        "DATABASE_POOLED_URL"
        |> database_url!(@production_hosts, @production_identities)
        |> serving(@server_pool_size)

      :staging ->
        "DATABASE_POOLED_URL"
        |> database_url!(@staging_hosts, @staging_refusals)
        |> serving(@server_pool_size)

      # Production's database, through the one login that only reads it.
      :reader ->
        "DATABASE_POOLED_URL"
        |> database_url!(@production_hosts, @production_identities)
        |> reader_login!()
        |> serving(@reader_pool_size)
    end
  end

  def runtime_config!(:dev) do
    case remote_target() do
      :local -> local_config()
      :remote -> remote_config()
    end
  end

  def runtime_config!(_environment), do: nil

  @doc """
  Whether this deployment is the read-only venue, the `reader` role. The site
  then only reads (`Regents.read_only?/0`); a local run in that role signs in to
  its local database as the reader login.
  """
  def reader?, do: System.get_env(@deployment_role_variable) == "reader"

  @doc """
  The connection the site's listeners share (`Regents.SharedChanges`): the
  repository's own login and address, one connection rather than a pool, named
  in pg_stat_activity. When the repository connects through PgBouncer
  (`pgbouncer.*`), listeners connect directly to the sibling `direct.*` host
  (with matching TLS SNI) so `LISTEN`/`NOTIFY` always holds a dedicated session.
  """
  def notifications_config(repo_config) do
    repo_config
    |> Keyword.drop([:name, :pool, :pool_size, :prepare, :parameters])
    |> connection_keys()
    |> direct_notifications_host()
    |> Keyword.merge(auto_reconnect: true, parameters: [application_name: "regents-listen"])
  end

  # Postgrex.Notifications takes connection keys, not the repository's URL.
  defp connection_keys(options) do
    case Keyword.pop(options, :url) do
      {nil, options} -> options
      {url, options} -> Keyword.merge(Ecto.Repo.Supervisor.parse_url(url), options)
    end
  end

  defp direct_notifications_host(options) do
    case Keyword.get(options, :hostname) do
      hostname when is_binary(hostname) ->
        maybe_rewrite_pgbouncer_host(options, String.downcase(hostname))

      _other ->
        options
    end
  end

  defp maybe_rewrite_pgbouncer_host(options, "pgbouncer." <> rest) do
    direct_host = "direct." <> rest

    options
    |> Keyword.put(:hostname, direct_host)
    |> update_ssl_sni(direct_host)
  end

  defp maybe_rewrite_pgbouncer_host(options, _hostname), do: options

  defp update_ssl_sni(options, host) do
    case Keyword.get(options, :ssl) do
      ssl when is_list(ssl) ->
        Keyword.put(
          options,
          :ssl,
          Keyword.put(ssl, :server_name_indication, String.to_charlist(host))
        )

      _other ->
        options
    end
  end

  def release_config! do
    case deployment_role!() do
      :production ->
        require_production_target!()
        database_url!("DATABASE_DIRECT_URL", @production_direct_hosts, @production_identities)

      :staging ->
        database_url!("DATABASE_DIRECT_URL", @staging_hosts, @staging_refusals)

      :reader ->
        raise @reader_migration_error
    end
  end

  # The serving connections share one database with every other site, so each
  # names itself in pg_stat_activity and keeps connection details out of its
  # errors. Direct Postgres connections also enforce startup timeouts; Fly
  # Managed Postgres PgBouncer rejects GUC startup parameters with 08P01 while
  # forwarding `application_name`. Release commands connect with none of these.
  defp serving(options, pool_size) do
    parameters =
      if Keyword.get(options, :prepare) == :unnamed do
        [application_name: "regents-web"]
      else
        [
          application_name: "regents-web",
          statement_timeout: "15000",
          lock_timeout: "5000",
          idle_in_transaction_session_timeout: "15000"
        ]
      end

    Keyword.merge(options,
      pool_size: pool_size,
      show_sensitive_data_on_connection_error: false,
      parameters: parameters
    )
  end

  # Deployments say which venue they are. There is no default and no fallback
  # between roles: an unset or unrecognized role stops the boot before any
  # database URL is read.
  defp deployment_role! do
    case System.get_env(@deployment_role_variable) do
      "production" -> :production
      "staging" -> :staging
      "reader" -> :reader
      _unset_or_unknown -> raise @deployment_role_error
    end
  end

  # The reader signs in as its own login and no other, so it can never be handed
  # one that writes.
  defp reader_login!(config) do
    with %URI{userinfo: userinfo} when is_binary(userinfo) <- URI.parse(config[:url]),
         [username, _password] <- String.split(userinfo, ":", parts: 2),
         @reader_login <- decode(username) do
      config
    else
      _other_login -> raise @reader_login_error
    end
  end

  defp database_url!(variable, admitted_hosts \\ nil, refused_terms \\ @production_identities) do
    with value when is_binary(value) and value != "" <- System.get_env(variable),
         {:ok, %URI{scheme: scheme, host: host, path: "/" <> database, userinfo: userinfo} = uri} <-
           parse_uri(value),
         true <- scheme in ["postgres", "postgresql"],
         true <- present?(host),
         true <- present?(database),
         true <- valid_userinfo?(userinfo),
         false <- refused_identity?(uri, refused_terms),
         {:ok, admitted_host} <- admit_host(host, admitted_hosts),
         true <- safe_query?(uri),
         true <- safe_port?(uri),
         true <- valid_ecto_url?(value) do
      connection_options(canonical_url(value, uri, admitted_hosts, admitted_host), admitted_host)
    else
      nil -> raise "#{variable} is required"
      "" -> raise "#{variable} is required"
      _ -> raise "#{variable} must be a valid PostgreSQL URL for the approved target"
    end
  end

  defp admit_host(host, nil), do: {:ok, host}

  defp admit_host(host, admitted_hosts) do
    admitted_host = String.downcase(host)

    if admitted_host in admitted_hosts,
      do: {:ok, admitted_host},
      else: :error
  end

  defp canonical_url(value, _uri, nil, _admitted_host), do: value

  defp canonical_url(_value, uri, _admitted_hosts, admitted_host),
    do: URI.to_string(%{uri | host: admitted_host})

  defp parse_uri(value) do
    URI.new(value)
  rescue
    _error -> :error
  end

  defp valid_ecto_url?(value) do
    Ecto.Repo.Supervisor.parse_url(value)
    true
  rescue
    _error -> false
  end

  # Ecto turns every URL query key into an atom and merges parsed URL options
  # after the explicit Repo configuration. Allowlisted URLs therefore admit no
  # query options: even encoded or future aliases cannot weaken TLS, replace the
  # endpoint, or restore named prepares after this module's checks.
  defp safe_query?(%URI{host: host, query: query}) do
    not bound_host?(host) or query in [nil, ""]
  end

  defp safe_port?(%URI{host: host, port: port}) do
    not bound_host?(host) or port in [nil, 5432]
  end

  # Every venue an allowlist admits -- production's MPG cluster and the two
  # staging hosts -- is fixed by its hostname alone, so none of them may carry
  # query options or a port other than PostgreSQL's.
  defp bound_host?(host) when is_binary(host) do
    fly_mpg_host?(host) or String.downcase(host) in @staging_hosts
  end

  defp bound_host?(_host), do: false

  # A URL without a port connects to PostgreSQL's, never to config.exs's
  # disabled placeholder.
  defp connection_options(value, host) do
    options = [url: value, port: URI.parse(value).port || 5432, socket_options: [:inet6]]

    if fly_mpg_host?(host) do
      options =
        Keyword.put(options, :ssl,
          verify: :verify_peer,
          # Read before the application loads castore into `cacerts_get/0`.
          cacertfile: CAStore.file_path(),
          server_name_indication: String.to_charlist(host),
          customize_hostname_check: [
            match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
          ]
        )

      if fly_mpg_pgbouncer_host?(host),
        do: Keyword.put(options, :prepare, :unnamed),
        else: options
    else
      options
    end
  end

  defp fly_mpg_host?(host) when is_binary(host) do
    host = String.downcase(host)
    host != "flympg.net" and String.ends_with?(host, ".flympg.net")
  end

  defp fly_mpg_host?(_host), do: false

  defp fly_mpg_pgbouncer_host?(host) do
    host |> String.downcase() |> String.starts_with?("pgbouncer.")
  end

  defp remote_target do
    cluster_id = System.get_env("REGENTS_DATABASE_CLUSTER_ID")
    cluster_name = System.get_env("REGENTS_DATABASE_CLUSTER_NAME")
    fly_app_name = System.get_env("FLY_APP_NAME")

    cond do
      production_identity?(fly_app_name) ->
        raise remote_target_error()

      is_nil(cluster_id) and is_nil(cluster_name) ->
        :local

      cluster_id == @cluster_id and cluster_name == @cluster_name ->
        :remote

      true ->
        raise remote_target_error()
    end
  end

  defp require_production_target! do
    if System.get_env("REGENTS_DATABASE_TARGET_MODE") == "production" and
         System.get_env("REGENTS_DATABASE_CLUSTER_ID") == @cluster_id and
         System.get_env("REGENTS_DATABASE_CLUSTER_NAME") == @cluster_name and
         not production_identity?(System.get_env("FLY_APP_NAME")) do
      :ok
    else
      raise @production_target_error
    end
  end

  # A local run in the reader role signs in as the reader login, which a local
  # database holds to the same grants as the live one.
  # A local run against the shared database in the reader role is held to the
  # reader login too.
  defp remote_config do
    config = database_url!("DATABASE_POOLED_URL")
    if reader?(), do: reader_login!(config), else: config
  end

  defp local_config do
    [
      username: if(reader?(), do: @reader_login, else: System.get_env("USER")),
      password: nil,
      hostname: "127.0.0.1",
      port: String.to_integer(System.get_env("PGPORT", "5432")),
      database: System.get_env("REGENTS_DEV_DATABASE", "regents_dev"),
      pool_size: if(reader?(), do: @reader_pool_size, else: 10)
    ]
  end

  defp valid_userinfo?(userinfo) when is_binary(userinfo) do
    case String.split(userinfo, ":", parts: 2) do
      [username, password] -> present?(username) and present?(password)
      _ -> false
    end
  end

  defp valid_userinfo?(_userinfo), do: false

  defp refused_identity?(%URI{} = uri, refused_terms) do
    [uri.host, uri.path, uri.userinfo]
    |> Enum.any?(&names_any?(&1, refused_terms))
  end

  defp production_identity?(value), do: names_any?(value, @production_identities)

  defp names_any?(value, terms) when is_binary(value) do
    decoded = decode(value) |> String.downcase()
    Enum.any?(terms, &String.contains?(decoded, &1))
  end

  defp names_any?(_value, _terms), do: false

  defp decode(value) do
    URI.decode(value)
  rescue
    _error -> value
  end

  defp present?(value), do: is_binary(value) and String.trim(value) != ""

  defp remote_target_error do
    "remote database access requires cluster dzx6qo6xqzvojpv5 named regents-platform-prod"
  end
end
