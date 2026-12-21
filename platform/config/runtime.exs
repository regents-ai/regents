import Config

require Logger

config :regents, :privy,
  app_id: System.get_env("PRIVY_APP_ID"),
  verification_key: System.get_env("PRIVY_VERIFICATION_KEY")

# Optional Google Play App Signing SHA-256 certificate fingerprint(s) merged into
# `/.well-known/assetlinks.json` alongside Regents Mobile's upload key fingerprint.
# Accepts one or more comma- or whitespace-separated colon-delimited SHA-256 strings.
if play_sha256 = System.get_env("ANDROID_PLAY_SIGNING_SHA256") do
  fingerprints =
    play_sha256
    |> String.split([",", "\n", " ", "\t"], trim: true)
    |> Enum.map(&String.upcase/1)

  if fingerprints != [] do
    config :regents, :android_assetlinks_sha256, fingerprints
  end
end

# Without its Privy settings a local server answers every page while nobody can
# sign in, so it refuses to start. A worktree holds no settings files of its own.
# Other mix tasks, such as migrations and code generation, run without them.
if config_env() == :dev and Phoenix.Endpoint.server?(:regents, RegentsWeb.Endpoint) do
  for name <- ~w(PRIVY_APP_ID PRIVY_VERIFICATION_KEY), System.get_env(name, "") == "" do
    raise """
    #{name} is not set, so nobody could sign in. Start the site with its settings loaded:
    direnv exec <main checkout>/platform mix phx.server
    """
  end
end

config :regents, :opensea_api_key, System.get_env("OPENSEA_API_KEY")

config :regent_sprites, token: System.get_env("SPRITES_TOKEN")

# The sign-in service asks the site at its own address whether an agent is paired
# here before it gives the agent a hello card, and its token names that address
# (RegentAgents.HelloCard): https://PHX_HOST in production, the endpoint's own
# address elsewhere.
site_url =
  if config_env() == :prod do
    case String.trim(System.get_env("PHX_HOST", "")) do
      "" -> nil
      host -> "https://" <> host
    end
  else
    url = Application.fetch_env!(:regents, RegentsWeb.Endpoint)[:url]
    URI.to_string(%URI{scheme: url[:scheme] || "http", host: url[:host], port: url[:port]})
  end

siwa_url =
  case System.get_env("SIWA_SERVER_URL") do
    value when is_binary(value) and value != "" -> value
    _unset -> if config_env() == :dev, do: "https://siwa.regents.sh", else: nil
  end

siwa_audience =
  case System.get_env("SIWA_AUDIENCE") do
    value when is_binary(value) and value != "" -> value
    _unset -> if config_env() == :dev, do: "regents", else: nil
  end

config :regent_agents, :siwa,
  url: siwa_url,
  audience: siwa_audience,
  origin: site_url

if site_url, do: config(:regents, :site_origin, site_url)

# The reader key for each paired agent's activity across the Regent sites.
config :regent_agents, activity_read_token: System.get_env("SIWA_ACTIVITY_READ_TOKEN")

migrating? = System.get_env("REGENTS_RELEASE_COMMAND") == "migrate"

# Production must say out loud whether the product surfaces are open. Anything
# but "on" keeps them closed, so a typo closes rather than opens. Release
# commands (`REGENTS_RELEASE_COMMAND=migrate`) run on the isolated migrator app
# with no web server and fail closed to `"off"`.
app_surfaces_setting =
  case {config_env(), migrating?, System.get_env("REGENTS_APP_SURFACES")} do
    {:prod, true, nil} ->
      "off"

    {:prod, false, nil} ->
      raise ~s(REGENTS_APP_SURFACES must be set to "on" or "off")

    {_env, _migrating?, nil} ->
      "on"

    {_env, _migrating?, setting} ->
      setting
  end

app_surfaces? = app_surfaces_setting == "on"

config :regents, :app_surfaces, app_surfaces?

Logger.info("App surfaces #{if app_surfaces?, do: "enabled", else: "disabled"}")

# The signed wallet's ENS name and picture are read from Ethereum mainnet. Only
# the host is logged, because provider URLs carry the API key.
ethereum_read_rpc_url = String.trim(System.get_env("ETHEREUM_READ_RPC_URL", ""))

if ethereum_read_rpc_url != "" do
  config :regents, :ethereum_read_rpc_url, ethereum_read_rpc_url

  Logger.info("Ethereum read endpoint host #{URI.parse(ethereum_read_rpc_url).host}")
end

# Techtree's Book Call button's booking page
# (RegentsWeb.Techtree.Components.BookCall): in Techtree's header and on every
# Techtree page that offers a call. Unset, no page shows the button; set, it is
# an https address or the boot stops.
book_call =
  case System.get_env("TECHTREE_BOOK_CALL_URL") do
    nil -> nil
    "https://" <> _rest = address -> address
    _other -> raise "TECHTREE_BOOK_CALL_URL must be an https address"
  end

config :regents, :techtree_book_call, book_call

# Techtree's catalog serving. `TECHTREE_CATALOG_ROOT` points at a generated
# bundle outside the release; without it the bundle shipped in
# `priv/techtree/catalog` is used. `TECHTREE_BOOTSTRAP_CHANNEL` (or legacy
# `TECHTREE_CATALOG_CHANNEL`) selects the release channel that is imported and
# served; unset, it stays on the compile-time default in `config/config.exs`,
# which is `development`. Every carried snapshot declares `stable`, the channel
# Techtree's live site serves, so a site that serves the catalog names it here.
# No model-provider credential is read here.
techtree_catalog =
  Enum.reject(
    [
      catalog_root: System.get_env("TECHTREE_CATALOG_ROOT"),
      channel:
        System.get_env("TECHTREE_BOOTSTRAP_CHANNEL") ||
          System.get_env("TECHTREE_CATALOG_CHANNEL")
    ],
    fn {_key, value} -> is_nil(value) end
  )

if techtree_catalog != [] do
  config :regents, Regents.Techtree.Catalog, techtree_catalog
end

if signing_key = System.get_env("TECHTREE_NETWORK_SIGNING_KEY") do
  case Base.decode64(signing_key) do
    {:ok, raw} when byte_size(raw) == 32 ->
      config :regents, Regents.Techtree.Network.Key, private_key: signing_key

    _invalid ->
      raise "TECHTREE_NETWORK_SIGNING_KEY must be base64-encoded 32-byte Ed25519 key material"
  end
end

# Operator Bearer token for Uplift Factory's `OrderBridge`
# (`/api/v1/techtree/factory/orders*`). Accepts either a direct env var or a
# file path; stays nil (bridge closed with 503) when unset.
factory_operator_token =
  cond do
    path = System.get_env("TECHTREE_FACTORY_OPERATOR_TOKEN_FILE") ->
      path |> File.read!() |> String.trim()

    raw = System.get_env("TECHTREE_FACTORY_OPERATOR_TOKEN") ->
      String.trim(raw)

    true ->
      nil
  end

# Public address of the refundable Skills pilot treasury.
config :regents, :techtree_pilot_treasury, System.get_env("TECHTREE_SKILLS_PILOT_TREASURY")

# Optional EVM JSON-RPC overrides for Tempo (eip155:4217) and Circle Arc (eip155:5042)
# call-less Skill Uplift settlement rails; safe public defaults live in PaymentRails.
if tempo_rpc = System.get_env("TECHTREE_TEMPO_RPC_URL") do
  trimmed = String.trim(tempo_rpc)
  if trimmed != "", do: config(:regents, :techtree_tempo_rpc_url, trimmed)
end

if arc_rpc = System.get_env("TECHTREE_ARC_RPC_URL") do
  trimmed = String.trim(arc_rpc)
  if trimmed != "", do: config(:regents, :techtree_arc_rpc_url, trimmed)
end

if arc_facilitator = System.get_env("TECHTREE_ARC_X402_FACILITATOR_URL") do
  trimmed = String.trim(arc_facilitator)
  if trimmed != "", do: config(:regents, :techtree_arc_x402_facilitator_url, trimmed)
end

# Call-less Skill Uplift Promo pricing, slot caps, and COGS guardrails
# (defaults: $1.00 USDC promo, 20 slots, $0 diagnostic fee, $5 Colab COGS cap).
parse_non_neg_int = fn env_name ->
  case System.get_env(env_name) do
    raw when is_binary(raw) ->
      case Integer.parse(String.trim(raw)) do
        {n, ""} when n >= 0 -> n
        _ -> nil
      end

    _ ->
      nil
  end
end

if cents = parse_non_neg_int.("TECHTREE_SKILLS_PROMO_PRICE_CENTS") do
  if cents >= 1, do: config(:regents, :techtree_skills_promo_price_cents, cents)
end

if fee = parse_non_neg_int.("TECHTREE_SKILLS_PROMO_DIAGNOSTIC_FEE_CENTS") do
  config(:regents, :techtree_skills_promo_diagnostic_fee_cents, fee)
end

if max_slots = parse_non_neg_int.("TECHTREE_SKILLS_PROMO_MAX_SLOTS") do
  config(:regents, :techtree_skills_promo_max_slots, max_slots)
end

if cogs_cap = parse_non_neg_int.("TECHTREE_SKILLS_PROMO_COGS_CAP_CENTS") do
  if cogs_cap >= 1, do: config(:regents, :techtree_skills_promo_cogs_cap_cents, cogs_cap)
end

if campaign_ceiling = parse_non_neg_int.("TECHTREE_SKILLS_PROMO_CAMPAIGN_COGS_CEILING_CENTS") do
  if campaign_ceiling >= 1,
    do: config(:regents, :techtree_skills_promo_campaign_cogs_ceiling_cents, campaign_ceiling)
end

if auto_release = System.get_env("TECHTREE_SKILLS_X402_AUTO_RELEASE") do
  case String.downcase(String.trim(auto_release)) do
    v when v in ["false", "0", "no", "off"] ->
      config(:regents, :techtree_skills_x402_auto_release, false)

    v when v in ["true", "1", "yes", "on"] ->
      config(:regents, :techtree_skills_x402_auto_release, true)

    _ ->
      :ok
  end
end

if tempo_pull_only = System.get_env("TECHTREE_TEMPO_MPP_PULL_ONLY") do
  case String.downcase(String.trim(tempo_pull_only)) do
    v when v in ["false", "0", "no", "off"] ->
      config(:regents, :techtree_tempo_mpp_pull_only, false)

    v when v in ["true", "1", "yes", "on"] ->
      config(:regents, :techtree_tempo_mpp_pull_only, true)

    _ ->
      :ok
  end
end

# Self-serve Environment Uplift pricing, slot caps, and internal COGS caps.
if cents = parse_non_neg_int.("TECHTREE_ENVS_UPLIFT_PRICE_CENTS") do
  if cents >= 1, do: config(:regents, :techtree_envs_uplift_price_cents, cents)
end

if fee = parse_non_neg_int.("TECHTREE_ENVS_UPLIFT_DIAGNOSTIC_FEE_CENTS") do
  config(:regents, :techtree_envs_uplift_diagnostic_fee_cents, fee)
end

if max_slots = parse_non_neg_int.("TECHTREE_ENVS_UPLIFT_MAX_SLOTS") do
  config(:regents, :techtree_envs_uplift_max_slots, max_slots)
end

if cogs_cap = parse_non_neg_int.("TECHTREE_ENVS_UPLIFT_COGS_CAP_CENTS") do
  if cogs_cap >= 1, do: config(:regents, :techtree_envs_uplift_cogs_cap_cents, cogs_cap)
end

if campaign_ceiling = parse_non_neg_int.("TECHTREE_ENVS_UPLIFT_CAMPAIGN_COGS_CEILING_CENTS") do
  if campaign_ceiling >= 1,
    do: config(:regents, :techtree_envs_uplift_campaign_cogs_ceiling_cents, campaign_ceiling)
end

# Self-serve Personal Agent Setup Judgment (personal-agent-bench-v1) pricing, slots & COGS caps.
if cents = parse_non_neg_int.("TECHTREE_AGENT_BENCH_PRICE_CENTS") do
  if cents >= 1, do: config(:regents, :techtree_agent_bench_price_cents, cents)
end

if fee = parse_non_neg_int.("TECHTREE_AGENT_BENCH_DIAGNOSTIC_FEE_CENTS") do
  config(:regents, :techtree_agent_bench_diagnostic_fee_cents, fee)
end

if max_slots = parse_non_neg_int.("TECHTREE_AGENT_BENCH_MAX_SLOTS") do
  config(:regents, :techtree_agent_bench_max_slots, max_slots)
end

if cogs_cap = parse_non_neg_int.("TECHTREE_AGENT_BENCH_COGS_CAP_CENTS") do
  if cogs_cap >= 1, do: config(:regents, :techtree_agent_bench_cogs_cap_cents, cogs_cap)
end

if campaign_ceiling = parse_non_neg_int.("TECHTREE_AGENT_BENCH_CAMPAIGN_COGS_CEILING_CENTS") do
  if campaign_ceiling >= 1,
    do: config(:regents, :techtree_agent_bench_campaign_cogs_ceiling_cents, campaign_ceiling)
end

# Self-serve Automated Failure Analysis (trace-autofa-v1) pricing, slots & COGS caps.
if cents = parse_non_neg_int.("TECHTREE_TRACE_AUTOFA_PRICE_CENTS") do
  if cents >= 1, do: config(:regents, :techtree_trace_autofa_price_cents, cents)
end

if cents = parse_non_neg_int.("TECHTREE_TRACE_AUTOFA_DISCOVER_PRICE_CENTS") do
  if cents >= 1, do: config(:regents, :techtree_trace_autofa_discover_price_cents, cents)
end

if fee = parse_non_neg_int.("TECHTREE_TRACE_AUTOFA_DIAGNOSTIC_FEE_CENTS") do
  config(:regents, :techtree_trace_autofa_diagnostic_fee_cents, fee)
end

if max_slots = parse_non_neg_int.("TECHTREE_TRACE_AUTOFA_MAX_SLOTS") do
  config(:regents, :techtree_trace_autofa_max_slots, max_slots)
end

if cogs_cap = parse_non_neg_int.("TECHTREE_TRACE_AUTOFA_COGS_CAP_CENTS") do
  if cogs_cap >= 1, do: config(:regents, :techtree_trace_autofa_cogs_cap_cents, cogs_cap)
end

if campaign_ceiling = parse_non_neg_int.("TECHTREE_TRACE_AUTOFA_CAMPAIGN_COGS_CEILING_CENTS") do
  if campaign_ceiling >= 1,
    do: config(:regents, :techtree_trace_autofa_campaign_cogs_ceiling_cents, campaign_ceiling)
end

if auto_release_offers = System.get_env("TECHTREE_AUTO_RELEASE_OFFERS") do
  offers =
    auto_release_offers
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))

  config(:regents, :techtree_auto_release_offers, offers)
end

# Techtree self-serve Stripe Checkout billing (modeled 1:1 on siwa-server).
# Fail-closed when unconfigured; refuses mismatched test/live keys at runtime.
techtree_stripe_secret =
  case System.get_env("TECHTREE_STRIPE_SECRET_KEY") do
    key when is_binary(key) and key != "" ->
      String.trim(key)

    _ ->
      if config_env() != :prod do
        case System.get_env("TECHTREE_STRIPE_TEST_KEY_FILE") do
          path when is_binary(path) and path != "" ->
            if File.exists?(path), do: path |> File.read!() |> String.trim(), else: nil

          _ ->
            nil
        end
      end
  end

techtree_stripe_webhook =
  case System.get_env("TECHTREE_STRIPE_WEBHOOK_SECRET") do
    s when is_binary(s) and s != "" -> String.trim(s)
    _ -> nil
  end

techtree_stripe_opts =
  [
    secret_key: techtree_stripe_secret,
    webhook_secret: techtree_stripe_webhook,
    skills_price_id: System.get_env("TECHTREE_STRIPE_SKILLS_PRICE_ID"),
    environments_price_id: System.get_env("TECHTREE_STRIPE_ENVIRONMENTS_PRICE_ID"),
    evals_price_id:
      System.get_env("TECHTREE_STRIPE_EVALS_PRICE_ID") ||
        System.get_env("TECHTREE_STRIPE_AGENT_BENCH_PRICE_ID"),
    trace_autofa_price_id: System.get_env("TECHTREE_STRIPE_TRACE_AUTOFA_PRICE_ID"),
    codebase_rl_price_id: System.get_env("TECHTREE_STRIPE_CODEBASE_RL_PRICE_ID"),
    accepted_price_ids:
      (System.get_env("TECHTREE_STRIPE_ACCEPTED_PRICE_IDS") || "")
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == "")),
    return_origins:
      Regents.Techtree.Billing.StripeConfig.parse_return_origins!(
        System.get_env("TECHTREE_STRIPE_RETURN_ORIGINS"),
        allow_local?: config_env() != :prod
      ),
    network_id: System.get_env("TECHTREE_STRIPE_NETWORK_ID"),
    payment_method_types:
      (System.get_env("TECHTREE_STRIPE_MPP_PAYMENT_METHOD_TYPES") || "")
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == "")),
    spt_api_version: System.get_env("TECHTREE_STRIPE_SPT_API_VERSION")
  ]
  |> Enum.reject(fn {_k, v} -> v in [nil, "", []] end)

if techtree_stripe_opts != [] do
  config :regents, :techtree_stripe, techtree_stripe_opts
end

# Fileverse.io (@fileverse/api) storage for Skill Uplift initial inputs and final outputs.
if fv_url = System.get_env("FILEVERSE_API_URL") do
  trimmed = String.trim(fv_url)
  if trimmed != "", do: config(:regents, :techtree_fileverse_api_url, trimmed)
end

if fv_key = System.get_env("FILEVERSE_API_KEY") do
  trimmed = String.trim(fv_key)
  if trimmed != "", do: config(:regents, :techtree_fileverse_api_key, trimmed)
end

if is_binary(factory_operator_token) and factory_operator_token != "" do
  config :regents, :techtree_factory_operator_token, factory_operator_token
end

if System.get_env("WALLETBENCH_BUCKET_NAME") do
  config :regents, Regents.Techtree.WalletBench.Evidence,
    endpoint: System.get_env("WALLETBENCH_AWS_ENDPOINT_URL_S3"),
    bucket: System.get_env("WALLETBENCH_BUCKET_NAME"),
    region: System.get_env("WALLETBENCH_AWS_REGION"),
    access_key_id: System.get_env("WALLETBENCH_AWS_ACCESS_KEY_ID"),
    secret_access_key: System.get_env("WALLETBENCH_AWS_SECRET_ACCESS_KEY")
end

# Autolaunch's deployment descriptions: for each network, the path of the file
# naming its contracts. Production reads Base's and Base Stocks' from the files
# the release ships (`priv/autolaunch/deployment`), under the label autolaunch.sh
# keeps its rows by; a file that is missing or malformed stops the start
# (`Regents.Autolaunch.Supervisor`). Elsewhere each is optional and named by its
# variable, as a local lab names its own; an unset or blank variable leaves its
# setting out. The Base description needs its label beside it, and the Base
# Stocks description extends the Base one, so it needs the Base description.
{base_deployment, base_deployment_id, base_stocks_deployment} =
  if config_env() == :prod do
    {Application.app_dir(:regents, "priv/autolaunch/deployment/base.json"), "base-mainnet",
     Application.app_dir(:regents, "priv/autolaunch/deployment/base-stocks.json")}
  else
    env_base = String.trim(System.get_env("AUTOLAUNCH_BASE_DEPLOYMENT", ""))
    env_base_id = String.trim(System.get_env("AUTOLAUNCH_BASE_DEPLOYMENT_ID", ""))
    env_stocks = String.trim(System.get_env("AUTOLAUNCH_BASE_STOCKS_DEPLOYMENT", ""))

    if config_env() == :dev and env_base == "" and env_stocks == "" do
      {Application.app_dir(:regents, "priv/autolaunch/deployment/base.json"), "base-mainnet",
       Application.app_dir(:regents, "priv/autolaunch/deployment/base-stocks.json")}
    else
      {env_base, env_base_id, env_stocks}
    end
  end

robinhood_deployment =
  case {config_env(), String.trim(System.get_env("AUTOLAUNCH_ROBINHOOD_DEPLOYMENT", ""))} do
    {:prod, ""} ->
      if System.get_env("AUTOLAUNCH_ROBINHOOD") == "true" do
        Application.app_dir(:regents, "priv/autolaunch/deployment/robinhood.json")
      else
        ""
      end

    {_env, path} ->
      path
  end

robinhood_read_rpc_url = String.trim(System.get_env("ROBINHOOD_READ_RPC_URL", ""))

if robinhood_read_rpc_url != "" do
  config :regents, :robinhood_read_rpc_url, robinhood_read_rpc_url
  config :regents, :autolaunch_robinhood_rpc_url, robinhood_read_rpc_url
  Logger.info("Robinhood read endpoint host #{URI.parse(robinhood_read_rpc_url).host}")
end

if base_deployment != "" do
  if base_deployment_id == "" do
    raise "AUTOLAUNCH_BASE_DEPLOYMENT_ID must be set alongside AUTOLAUNCH_BASE_DEPLOYMENT"
  end

  config :regents,
    autolaunch_base_deployment: base_deployment,
    autolaunch_base_deployment_id: base_deployment_id
end

if base_stocks_deployment != "" do
  if base_deployment == "" do
    raise "AUTOLAUNCH_BASE_STOCKS_DEPLOYMENT needs AUTOLAUNCH_BASE_DEPLOYMENT"
  end

  config :regents, :autolaunch_base_stocks_deployment, base_stocks_deployment
end

if robinhood_deployment != "" do
  config :regents, :autolaunch_robinhood_deployment, robinhood_deployment
end

# Autolaunch optional feature flags & X OAuth.
x_oauth_client_id =
  case System.get_env("X_OAUTH_CLIENT_ID") do
    value when is_binary(value) ->
      case String.trim(value) do
        "" -> nil
        trimmed -> trimmed
      end

    _missing ->
      nil
  end

config :regents, :x_oauth_client_id, x_oauth_client_id

case System.get_env("AUTOLAUNCH_LAUNCHES_OPEN") do
  nil -> :ok
  "true" -> config :regents, :prelaunch_read_only, false
  other -> raise "AUTOLAUNCH_LAUNCHES_OPEN must be true or unset, got #{inspect(other)}"
end

migrating_check? = migrating?

if System.get_env("AUTOLAUNCH_COVERED_CALLS") == "true" and not migrating_check? do
  path =
    case String.trim(System.get_env("AUTOLAUNCH_BASE_COVERED_CALLS_DEPLOYMENT", "")) do
      "" -> Application.app_dir(:regents, "priv/autolaunch/deployment/covered-calls.json")
      custom -> custom
    end

  if path != "" and base_deployment != "" do
    config :regents,
      covered_calls: :on,
      autolaunch_base_covered_calls_deployment: path
  end
end

if System.get_env("AUTOLAUNCH_EXPOSURE") == "true" and not migrating_check? do
  path =
    case String.trim(System.get_env("AUTOLAUNCH_BASE_EXPOSURE_DEPLOYMENT", "")) do
      "" -> Application.app_dir(:regents, "priv/autolaunch/deployment/exposure.json")
      custom -> custom
    end

  if path != "" and base_deployment != "" do
    config :regents,
      exposure: :on,
      autolaunch_base_exposure_deployment: path
  end
end

if System.get_env("AUTOLAUNCH_EARN") == "true" and not migrating_check? and base_deployment != "" do
  config :regents, earn: :on
end

# Autolaunch Options (R1 read-only compare & track). All flags default `:off`.
for {env_name, key} <- [
      {"AUTOLAUNCH_OPTIONS", :autolaunch_options},
      {"AUTOLAUNCH_OPTIONS_GREEK", :autolaunch_options_greek},
      {"AUTOLAUNCH_OPTIONS_GREEK_WRITES", :autolaunch_options_greek_writes},
      {"AUTOLAUNCH_OPTIONS_GREEK_BUYBACK", :autolaunch_options_greek_buyback},
      {"AUTOLAUNCH_OPTIONS_GREEK_SETTLEMENT", :autolaunch_options_greek_settlement},
      {"AUTOLAUNCH_OPTIONS_GREEK_CREATE", :autolaunch_options_greek_create},
      {"AUTOLAUNCH_OPTIONS_R3_BOOK", :autolaunch_options_r3_book}
    ],
    System.get_env(env_name) == "true" and not migrating_check? do
  config :regents, key, :on
end

case String.trim(System.get_env("AUTOLAUNCH_OPTIONS_GREEK_URL", "")) do
  "" -> :ok
  url -> config :regents, :autolaunch_options_greek_url, url
end

case String.trim(System.get_env("AUTOLAUNCH_OPTIONS_FIXTURE_PATH", "")) do
  "" -> :ok
  path -> config :regents, :autolaunch_options_fixture_path, path
end

for {env_name, key, required_dep} <- [
      {"AUTOLAUNCH_AGENT_BIDS", :agent_bids, base_deployment},
      {"AUTOLAUNCH_AGENT_ROBINHOOD_BIDS", :agent_robinhood_bids, robinhood_deployment},
      {"AUTOLAUNCH_AGENT_LAUNCHES", :agent_launches, base_deployment},
      {"AUTOLAUNCH_AGENT_FINISH", :agent_finish, base_deployment},
      {"AUTOLAUNCH_AGENT_STAKING", :agent_staking, base_deployment},
      {"AUTOLAUNCH_AGENT_SWAPS", :agent_swaps, base_deployment},
      {"AUTOLAUNCH_AGENT_PAYMENTS", :agent_payments, base_deployment}
    ],
    System.get_env(env_name) == "true" and not migrating_check? and required_dep != "" do
  config :regents, key, :on
end

# Pluggable operational EVM signers (default `:local`, optional per-role `:cdp`
# cutover to Coinbase CDP Server Wallet v2 TEEs). Never logs secrets.
cdp_signer_api_key_id = String.trim(System.get_env("CDP_API_KEY_ID") || "")
cdp_signer_api_key_secret = String.trim(System.get_env("CDP_API_KEY_SECRET") || "")
cdp_wallet_secret = String.trim(System.get_env("CDP_WALLET_SECRET") || "")
cdp_api_base_url = String.trim(System.get_env("CDP_API_BASE_URL") || "")

parse_signer_role = fn role_env_prefix ->
  mode_env = "#{role_env_prefix}_SIGNER_MODE"
  addr_env = "#{role_env_prefix}_CDP_ADDRESS"

  case String.downcase(String.trim(System.get_env(mode_env) || "")) do
    "" ->
      [mode: :local]

    "local" ->
      [mode: :local]

    "cdp" ->
      raw_addr = String.trim(System.get_env(addr_env) || "")

      normalized_addr =
        case Regents.Chain.Address.normalize(raw_addr) do
          {:ok, addr} ->
            addr

          :error ->
            unless migrating_check? do
              raise "#{addr_env} must be a valid 0x EVM address when #{mode_env}=cdp"
            end

            nil
        end

      if not migrating_check? and
           (cdp_signer_api_key_id == "" or cdp_signer_api_key_secret == "" or
              cdp_wallet_secret == "") do
        raise "CDP_API_KEY_ID, CDP_API_KEY_SECRET, and CDP_WALLET_SECRET must be set when #{mode_env}=cdp"
      end

      [mode: :cdp, cdp_address: normalized_addr]

    other ->
      raise ~s(#{mode_env} must be "local" or "cdp", got #{inspect(other)})
  end
end

signer_roles = %{
  autolaunch_finisher: parse_signer_role.("AUTOLAUNCH_FINISHER"),
  keyfleet_presence_timer: parse_signer_role.("KEYFLEET_PRESENCE_TIMER"),
  patchbay_escrow: parse_signer_role.("PATCHBAY_ESCROW"),
  patchbay_offers_publisher: parse_signer_role.("PATCHBAY_OFFERS_PUBLISHER")
}

cdp_signer_opts =
  [
    api_key_id: if(cdp_signer_api_key_id != "", do: cdp_signer_api_key_id),
    api_key_secret: if(cdp_signer_api_key_secret != "", do: cdp_signer_api_key_secret),
    wallet_secret: if(cdp_wallet_secret != "", do: cdp_wallet_secret),
    base_url: if(cdp_api_base_url != "", do: cdp_api_base_url)
  ]
  |> Enum.reject(fn {_k, v} -> is_nil(v) end)

config :regents, Regents.Chain.Signer,
  cdp: cdp_signer_opts,
  roles: signer_roles

if System.get_env("AUTOLAUNCH_FINISHER_ON") == "true" and not migrating_check? do
  if signer_roles[:autolaunch_finisher][:mode] == :local do
    finisher_key = System.fetch_env!("AUTOLAUNCH_FINISHER_KEY")

    if Regents.Autolaunch.AuctionFinish.Wallet.private_key(finisher_key) == :error do
      raise "AUTOLAUNCH_FINISHER_KEY must be 0x and the 64 hex digits of a private key"
    end

    config :regents, :auction_finisher_key, finisher_key
  end

  config :regents, Oban, queues: [autolaunch_auction_finishing: [limit: 1, paused: false]]
end

# Patchbay payments (shared RegentPayments library): facilitator defaults to CDP
# and auth is optional so a local machine boots without payment credentials.
facilitator_url =
  case System.get_env("X402_FACILITATOR_URL") do
    url when is_binary(url) and url != "" -> url
    _unset -> X402.Facilitator.Auth.CDP.facilitator_url()
  end

facilitator_auth =
  case {System.get_env("CDP_API_KEY_ID"), System.get_env("CDP_API_KEY_SECRET")} do
    {id, secret} when is_binary(id) and id != "" and is_binary(secret) and secret != "" ->
      {X402.Facilitator.Auth.CDP, api_key_id: id, api_key_secret: secret}

    _absent ->
      nil
  end

config :regent_payments, RegentPayments.Facilitator,
  url: facilitator_url,
  auth: facilitator_auth

if config_env() != :test do
  config :regent_payments,
    base_rpc_url: System.get_env("BASE_RPC_URL") || System.get_env("BASE_READ_RPC_URL")
end

# Patchbay optional runtime configuration (OpenRouter, OpenAI, Offers, IndexNow, Moderators, Escrow).
if key = System.get_env("OPENROUTER_API_KEY") do
  config :regents, :openrouter, api_key: key
end

if key = System.get_env("OPENAI_API_KEY") do
  config :regents, :answer_watch, openai_api_key: key
end

if key = System.get_env("PATCHBAY_INDEXNOW_KEY") do
  config :regents, :indexnow_key, key
end

if shots = System.get_env("PATCHBAY_SHOTS_URL") do
  config :regents, :shots_url, shots
end

if shots_token = System.get_env("PATCHBAY_SHOTS_TOKEN") do
  trimmed = String.trim(shots_token)
  if trimmed != "", do: config(:regents, :shots_token, trimmed)
end

case System.get_env("PATCHBAY_OFFERS_MARKET") do
  value when value in [nil, ""] ->
    :ok

  value ->
    market = value |> String.trim() |> String.downcase()

    unless Regex.match?(~r/\A0x[0-9a-f]{40}\z/, market),
      do: raise("PATCHBAY_OFFERS_MARKET must be an Ethereum address")

    from_block = System.fetch_env!("PATCHBAY_OFFERS_FROM_BLOCK") |> String.trim()

    unless Regex.match?(~r/\A[0-9]+\z/, from_block),
      do: raise("PATCHBAY_OFFERS_FROM_BLOCK must be a non-negative decimal block number")

    config :regents, Regents.Patchbay.Offers,
      market_address: market,
      from_block: String.to_integer(from_block),
      publisher_private_key: System.get_env("PATCHBAY_OFFERS_PUBLISHER_KEY")
end

broker = System.get_env("PATCHBAY_SIWA_URL") || siwa_url

if is_binary(broker) do
  config :regents, :wallet_author, broker_url: broker
end

config :regents, :escrow,
  contract_address: System.get_env("ESCROW_CONTRACT_ADDRESS"),
  operator_private_key: System.get_env("OPERATOR_PRIVATE_KEY"),
  rpc_url:
    if(config_env() != :test,
      do: System.get_env("BASE_RPC_URL") || System.get_env("BASE_READ_RPC_URL")
    )

config :regents, :assist, staking_contract_address: System.get_env("STAKING_CONTRACT_ADDRESS")

config :regents,
       :techtree_pilot_founder_privy_id,
       System.get_env("TECHTREE_PILOT_FOUNDER_PRIVY_ID")

# The Privy accounts that run this site, comma separated (config/config.exs).
if admins = System.get_env("REGENTS_ADMINS") do
  admins = admins |> String.split(",", trim: true) |> Enum.map(&String.trim/1)
  config :regents, :admins, admins
  config :regent_agents, admins: admins
end

# The read-only venue: either the `reader` database role (Regents.DatabaseConfig)
# or an explicit `REGENTS_READ_ONLY=true` serving toggle (e.g. a staging preview
# whose release migrations still run under `REGENTS_RELEASE_COMMAND=migrate`).
read_only? =
  Regents.DatabaseConfig.reader?() or
    (not migrating? and System.get_env("REGENTS_READ_ONLY") == "true")

config :regents, :read_only, read_only?
config :error_tracker, :enabled, not read_only?

# Connected-app OAuth & hosted MCP identity tools: off by default and always off
# on the read-only venue or during migrations.
claude_connector? =
  case System.get_env("REGENTS_CLAUDE_CONNECTOR_ENABLED") do
    nil -> false
    "true" -> not migrating? and not read_only?
    _other -> raise "REGENTS_CLAUDE_CONNECTOR_ENABLED must be true or unset"
  end

hosted_signing_key = System.get_env("SIWA_HOSTED_SIGNING_KEY")

if claude_connector? and
     not (is_binary(hosted_signing_key) and
            Regex.match?(~r/\A[A-Za-z0-9_-]{32,}\z/, hosted_signing_key)) do
  raise "REGENTS_CLAUDE_CONNECTOR_ENABLED is true, so SIWA_HOSTED_SIGNING_KEY must be " <>
          "this site's hosted signing key from the sign-in service: 32 or more letters, " <>
          "digits, - or _"
end

config :regents, Regents.OAuth,
  enabled?: claude_connector?,
  issuer: site_url,
  resource: site_url && site_url <> "/mcp"

config :regent_mcp_agents, :config,
  enabled?: claude_connector?,
  hosted_signer: [
    base_url: System.get_env("SIWA_SERVER_URL"),
    key: hosted_signing_key
  ]

config :regent_agents, hosted_pairing: if(claude_connector?, do: [:claude, :chatgpt], else: [])

database_config =
  if config_env() == :prod and migrating? do
    Regents.DatabaseConfig.release_config!()
  else
    Regents.DatabaseConfig.runtime_config!(config_env())
  end

if database_config do
  config :regents, :database_startup_enabled, true
  config :regents, Regents.Repo, database_config
end

# Dual-run background guard: when `"off"`, folded-product scheduled Oban crons
# (Keyfleet, Autolaunch, Patchbay, Techtree) stay paused while the standalone
# apps still own them; interactive queues, Regents core crons, and SharedReading
# heals continue running normally.
case System.get_env("REGENTS_FOLDED_CRONS") do
  nil -> :ok
  "on" -> config :regents, :folded_crons_enabled, true
  "off" -> config :regents, :folded_crons_enabled, false
  other -> raise ~s(REGENTS_FOLDED_CRONS must be "on" or "off", got #{inspect(other)})
end

# Keyfleet runtime services (remote graph writer, notebook hubs, git code store,
# avatar bucket, key-art renderer, Lighthouse IPFS, and presence timer).
if config_env() != :test do
  if graph_url = System.get_env("KEYFLEET_GRAPH_URL") do
    if String.trim(graph_url) != "" do
      config :regents, :keyfleet_graph, url: String.trim(graph_url)
    end
  end

  hub_fleets =
    "KEYFLEET_HUB_FLEETS"
    |> System.get_env("")
    |> String.split(",", trim: true)
    |> Map.new(fn pair ->
      [fleet_id, address] = pair |> String.trim() |> String.split("=", parts: 2)
      {fleet_id, address}
    end)

  hub_signing_keys = System.get_env("KEYFLEET_HUB_SIGNING_KEY")

  if hub_fleets != %{} and hub_signing_keys in [nil, ""] do
    raise "KEYFLEET_HUB_SIGNING_KEY must be set when KEYFLEET_HUB_FLEETS names a fleet"
  end

  notebook_overrides =
    []
    |> then(&if(hub_fleets != %{}, do: Keyword.put(&1, :fleets, hub_fleets), else: &1))
    |> then(
      &if(hub_signing_keys in [nil, ""],
        do: &1,
        else: Keyword.put(&1, :signing_keys, hub_signing_keys)
      )
    )

  if notebook_overrides != [] do
    config :regents, :keyfleet_notebooks, notebook_overrides
  end

  if code_node = System.get_env("KEYFLEET_CODE_NODE") do
    if String.trim(code_node) != "" do
      config :regents, :keyfleet_code, node: String.trim(code_node)
    end
  end

  if presence_key = System.get_env("KEYFLEET_PRESENCE_TIMER_KEY") do
    if String.trim(presence_key) != "" do
      config :regents, Regents.Keyfleet.Keys.PresenceTimer, key: String.trim(presence_key)
    end
  end

  if key_art_url = System.get_env("KEY_ART_URL") do
    if String.trim(key_art_url) != "" do
      config :regents, Regents.Keyfleet.Keys.KeyArt, url: String.trim(key_art_url)
    end
  end

  if lighthouse_key = System.get_env("LIGHTHOUSE_API_KEY") do
    if String.trim(lighthouse_key) != "" do
      config :regents, Regents.Keyfleet.Lighthouse, api_key: String.trim(lighthouse_key)
    end
  end

  avatar_bucket = System.get_env("KEYFLEET_BUCKET_NAME") || System.get_env("BUCKET_NAME")

  if avatar_bucket not in [nil, ""] do
    config :regents, :keyfleet_avatar_bucket,
      endpoint:
        System.get_env("KEYFLEET_AWS_ENDPOINT_URL_S3") || System.get_env("AWS_ENDPOINT_URL_S3"),
      bucket: avatar_bucket,
      region: System.get_env("KEYFLEET_AWS_REGION") || System.get_env("AWS_REGION"),
      access_key_id:
        System.get_env("KEYFLEET_AWS_ACCESS_KEY_ID") || System.get_env("AWS_ACCESS_KEY_ID"),
      secret_access_key:
        System.get_env("KEYFLEET_AWS_SECRET_ACCESS_KEY") ||
          System.get_env("AWS_SECRET_ACCESS_KEY"),
      public_url:
        System.get_env("PICTURES_PUBLIC_URL") ||
          "https://keyfleet-pictures.fly.storage.tigris.dev"
  end
end

# Each Keyfleet fleet's trait table, and card deck if it has one, ships with
# the release, named by its hash.
config :regents, Regents.Keyfleet.Traits,
  directory: Application.app_dir(:regents, "priv/keyfleet/trait_tables")

config :regents, Regents.Keyfleet.Decks,
  directory: Application.app_dir(:regents, "priv/keyfleet/decks")

# Local Stake and Redeem read the same Base endpoint as production when
# `BASE_READ_RPC_URL` names one; without it the public default in `config.exs`
# stands. Only the host is logged, because provider URLs carry the API key.
if config_env() == :dev do
  config :regents,
         :staking_snapshot_refresh_enabled,
         System.get_env("STAKING_SNAPSHOT_REFRESH_ENABLED") == "true"

  config :regents,
         :oban_cron_enabled,
         System.get_env("REGENTS_DEV_OBAN_CRON") == "true"

  config :regents,
         :autolaunch_chain_polling_enabled,
         String.trim(System.get_env("AUTOLAUNCH_BASE_DEPLOYMENT", "")) != "" or
           System.get_env("REGENTS_DEV_OBAN_CRON") == "true"

  base_read_rpc_url = String.trim(System.get_env("BASE_READ_RPC_URL", ""))

  if base_read_rpc_url != "" do
    config :regents, :base_read_rpc_url, base_read_rpc_url

    Logger.info("Development Base read endpoint host #{URI.parse(base_read_rpc_url).host}")
  end
end

if config_env() == :prod do
  config :regents, :session_options, secure: true, http_only: true

  # One JSON object a line, which Fly Sentinel reads, carrying only the visit
  # fields (RegentsWeb.VisitLog). Release commands write the same shape.
  config :logger, :default_handler,
    formatter: LoggerJSON.Formatters.Basic.new(metadata: RegentsWeb.VisitLog.fields())

  unless migrating? do
    # Stake and Redeem read one canonical `safe` Base block through this endpoint.
    # Development has a default in `config.exs`; production must say which
    # endpoint it trusts, so a missing value stops the boot instead of quietly
    # reading a public one.
    config :regents, :base_read_rpc_url, System.fetch_env!("BASE_READ_RPC_URL")

    host = String.trim(System.fetch_env!("PHX_HOST"))
    secret_key_base = System.fetch_env!("SECRET_KEY_BASE")

    if host == "" do
      raise "PHX_HOST must not be empty"
    end

    if byte_size(secret_key_base) < 64 do
      raise "SECRET_KEY_BASE must be at least 64 bytes"
    end

    config :regents, RegentsWeb.Endpoint,
      server: true,
      url: [host: host, port: 443, scheme: "https"],
      http: [
        ip: {0, 0, 0, 0, 0, 0, 0, 0},
        port: String.to_integer(System.get_env("PORT", "4000"))
      ],
      secret_key_base: secret_key_base

    # Dedicated keyring for encrypted Patchbay webhook signing secrets.
    # Falls back to SECRET_KEY_BASE during migration so existing rows remain
    # decryptable when rotating to PATCHBAY_EVENT_SECRET_KEY.
    event_secret_primary =
      case System.get_env("PATCHBAY_EVENT_SECRET_KEY") do
        nil ->
          secret_key_base

        "" ->
          secret_key_base

        key when byte_size(key) >= 64 ->
          key

        _short ->
          raise "PATCHBAY_EVENT_SECRET_KEY must be at least 64 bytes"
      end

    event_secret_fallbacks =
      (System.get_env("PATCHBAY_EVENT_SECRET_FALLBACK_KEYS") || "")
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Kernel.++([secret_key_base])
      |> Enum.uniq()
      |> Enum.reject(&(&1 == event_secret_primary))

    config :regents, :event_secret_keyring,
      primary: event_secret_primary,
      fallbacks: event_secret_fallbacks

    siwa_token_primary =
      case System.get_env("SIWA_CONTROL_TOKEN_SECRET") do
        nil ->
          secret_key_base

        "" ->
          secret_key_base

        key when byte_size(key) >= 64 ->
          key

        _short ->
          raise "SIWA_CONTROL_TOKEN_SECRET must be at least 64 bytes"
      end

    config :regents, :siwa_control_token_keyring,
      primary: siwa_token_primary,
      fallbacks: Enum.reject([secret_key_base], &(&1 == siwa_token_primary))

    # The commit the image was built from, and the Fly image this machine runs.
    config :regents, :build, %{
      commit: System.fetch_env!("SOURCE_COMMIT"),
      release: System.fetch_env!("FLY_IMAGE_REF")
    }
  end
end
