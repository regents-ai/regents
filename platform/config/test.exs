import Config

config :regents, RegentsWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "test-only-secret-key-base-0123456789abcdefghijklmnopqrstuvwxyzAB",
  server: false

config :regents, :event_secret_keyring,
  primary: "test-only-event-secret-key-0123456789abcdefghijklmnopqrstuvwxyzA",
  fallbacks: ["test-only-secret-key-base-0123456789abcdefghijklmnopqrstuvwxyzAB"]

config :regents, :siwa_control_token_keyring,
  primary: "test-only-siwa-control-key-0123456789abcdefghijklmnopqrstuvwxyzA",
  fallbacks: ["test-only-secret-key-base-0123456789abcdefghijklmnopqrstuvwxyzAB"]

config :phoenix, :plug_init_mode, :runtime

config :regents, Regents.Autolaunch.Stocks.Stock,
  gecko_min_interval_ms: 0,
  gecko_retry_base_ms: 0,
  gecko_cooldown_ms: 0

config :regents, Regents.Autolaunch.Stocks.StockCandidate.ListFeeds, retry_base_ms: 0
config :regents, :fleets_cache_ttl_ms, 0
config :regents, :earn_external_rewards, false
config :regents, RegentsWeb.StatusFeed, url: nil
