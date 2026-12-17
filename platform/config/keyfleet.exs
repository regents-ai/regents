import Config

# Loaded only by the independent Keyfleet release. Migrations belong to the site.
config :regents, Regents.Repo, Regents.DatabaseConfig.runtime_config!(:prod)
config :regents, :database_startup_enabled, true
config :regents, :keyfleet_notebooks, signing_keys: System.fetch_env!("KEYFLEET_HUB_SIGNING_KEY")

ip = {0, 0, 0, 0, 0, 0, 0, 0}

case System.fetch_env!("KEYFLEET_PROCESS") do
  "graph" ->
    config :regents, :keyfleet_service, :graph
    config :regents, :keyfleet_graph_listener, ip: ip, port: 4400

    config :regents, :keyfleet_graph,
      enabled: true,
      data_dir: "/data/graph",
      python: "/opt/graph_host/.venv/bin/python"

  "gateway" ->
    host = System.fetch_env!("PHX_HOST")
    config :regents, :privy, app_id: System.fetch_env!("PRIVY_APP_ID")

    fleets =
      System.get_env("KEYFLEET_HUB_FLEETS", "")
      |> String.split(",", trim: true)
      |> Map.new(fn pair ->
        [id, address] = String.split(String.trim(pair), "=", parts: 2)
        {id, address}
      end)

    config :regents, :keyfleet_service, :gateway

    config :regents, :keyfleet_gateway_listener,
      ip: ip,
      port: String.to_integer(System.get_env("PORT", "4000"))

    config :regents, :keyfleet_notebooks, fleets: fleets
    config :regents, :keyfleet_code, node: System.fetch_env!("KEYFLEET_CODE_NODE")

    config :regents, RegentsWeb.Endpoint,
      server: false,
      url: [scheme: "https", host: host, port: 443],
      secret_key_base: System.fetch_env!("SECRET_KEY_BASE")

    config :regent_agents, :siwa,
      url: System.fetch_env!("SIWA_SERVER_URL"),
      audience: "regents",
      origin: "https://" <> host
end
