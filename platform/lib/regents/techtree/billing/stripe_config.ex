defmodule Regents.Techtree.Billing.StripeConfig do
  @moduledoc """
  Techtree Stripe billing configuration with secret redaction, strict test/live
  key mode parity, HTTPS return-origin allowlisting, and Checkout URL host/path
  validation (modeled 1:1 on `SiwaServer.Config.Stripe` + `ops/writing-staging-build12`).

  When any required secret (`secret_key`, `webhook_secret`) or return origin is
  missing or malformed, `get/0` returns `:error` so Stripe routes fail closed
  with HTTP 503 while x402 and MPP rails continue unaffected.
  """

  @derive {Inspect, except: [:secret_key, :webhook_secret]}
  defstruct [
    :secret_key,
    :webhook_secret,
    :skills_price_id,
    :environments_price_id,
    :evals_price_id,
    :trace_autofa_price_id,
    :codebase_rl_price_id,
    :accepted_price_ids,
    :return_origins,
    :livemode,
    :network_id,
    :payment_method_types,
    :spt_api_version
  ]

  @type t :: %__MODULE__{
          secret_key: String.t(),
          webhook_secret: String.t(),
          skills_price_id: String.t() | nil,
          environments_price_id: String.t() | nil,
          evals_price_id: String.t() | nil,
          trace_autofa_price_id: String.t() | nil,
          codebase_rl_price_id: String.t() | nil,
          accepted_price_ids: [String.t()],
          return_origins: [String.t(), ...],
          livemode: boolean(),
          network_id: String.t() | nil,
          payment_method_types: [String.t()],
          spt_api_version: String.t()
        }

  @origin_regex ~r/\Ahttps:\/\/(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)*[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?\z/
  @local_origin_regex ~r/\Ahttp:\/\/(?:localhost|127\.0\.0\.1):[1-9][0-9]{0,4}\z/
  @test_key_regex ~r/\A(?:sk|rk|rkcs)_test_[A-Za-z0-9_]{8,}\z/
  @live_key_regex ~r/\A(?:sk|rk)_live_[A-Za-z0-9_]{8,}\z/
  @whsec_regex ~r/\Awhsec_[A-Za-z0-9_]{8,}\z/
  @checkout_path_regex ~r/\A\/[cg]\/pay\/cs_(?:test|live)_[A-Za-z0-9_]+\z/
  @network_id_regex ~r/\A[A-Za-z0-9_.-]{3,128}\z/
  @default_spt_api_version "2026-09-30.preview"
  @default_mpp_payment_method_types ["card"]
  @allowed_mpp_payment_method_types ~w(card link us_bank_account)

  @doc """
  Returns `{:ok, %StripeConfig{}}` when Techtree Stripe billing is fully and
  validly configured, or `:error` otherwise.
  """
  @spec get() :: {:ok, t()} | :error
  def get do
    raw = Application.get_env(:regents, :techtree_stripe, []) |> Map.new()
    secret_key = normalize_binary(raw[:secret_key])
    webhook_secret = normalize_binary(raw[:webhook_secret])
    skills_price_id = normalize_binary(raw[:skills_price_id])
    envs_price_id = normalize_binary(raw[:environments_price_id])
    evals_price_id = normalize_binary(raw[:evals_price_id])
    trace_autofa_price_id = normalize_binary(raw[:trace_autofa_price_id])
    codebase_rl_price_id = normalize_binary(raw[:codebase_rl_price_id])

    with {:ok, livemode} <- classify_key_mode(secret_key),
         true <- valid_webhook_secret?(webhook_secret),
         {:ok, [_ | _] = origins} <-
           resolve_and_validate_return_origins(raw[:return_origins], not livemode) do
      accepted =
        ([
           skills_price_id,
           envs_price_id,
           evals_price_id,
           trace_autofa_price_id,
           codebase_rl_price_id
         ] ++
           List.wrap(raw[:accepted_price_ids]))
        |> Enum.filter(&(is_binary(&1) and String.trim(&1) != ""))
        |> Enum.map(&String.trim/1)
        |> Enum.uniq()

      {:ok,
       %__MODULE__{
         secret_key: secret_key,
         webhook_secret: webhook_secret,
         skills_price_id: skills_price_id,
         environments_price_id: envs_price_id,
         evals_price_id: evals_price_id,
         trace_autofa_price_id: trace_autofa_price_id,
         codebase_rl_price_id: codebase_rl_price_id,
         accepted_price_ids: accepted,
         return_origins: origins,
         livemode: livemode,
         network_id: parse_network_id(raw[:network_id]),
         payment_method_types: parse_payment_method_types(raw[:payment_method_types]),
         spt_api_version: normalize_binary(raw[:spt_api_version]) || @default_spt_api_version
       }}
    else
      _ -> :error
    end
  end

  @doc "True when Techtree Stripe billing is configured and ready to accept requests."
  @spec configured?() :: boolean()
  def configured?, do: match?({:ok, _}, get())

  @doc "Default Stripe-Version header for Shared Payment Token (`method=\"stripe\"`) charges."
  @spec default_spt_api_version() :: String.t()
  def default_spt_api_version, do: @default_spt_api_version

  @doc """
  Returns `{:ok, %{network_id, payment_method_types, spt_api_version, livemode}}`
  when Techtree Stripe billing AND `TECHTREE_STRIPE_NETWORK_ID` are both validly
  configured for MPP `method="stripe"` Shared Payment Token charges, or `:error`
  (fail-closed) otherwise.
  """
  @spec mpp_config() :: {:ok, map()} | :error
  def mpp_config do
    case get() do
      {:ok, %__MODULE__{network_id: network_id} = cfg} when is_binary(network_id) ->
        {:ok,
         %{
           network_id: network_id,
           payment_method_types: cfg.payment_method_types,
           spt_api_version: cfg.spt_api_version,
           livemode: cfg.livemode
         }}

      _ ->
        :error
    end
  end

  @doc "True when Stripe MPP (`method=\"stripe\"` with Shared Payment Tokens) is enabled."
  @spec mpp_enabled?() :: boolean()
  def mpp_enabled?, do: match?({:ok, _}, mpp_config())

  @doc "The configured Stripe secret key, or `nil` when unset."
  @spec secret_key() :: String.t() | nil
  def secret_key do
    case Application.get_env(:regents, :techtree_stripe, []) do
      cfg when is_list(cfg) -> normalize_binary(cfg[:secret_key])
      cfg when is_map(cfg) -> normalize_binary(cfg[:secret_key])
      _ -> nil
    end
  end

  @doc """
  Classifies a Stripe API secret/restricted key into `{:ok, livemode?}` or `:error`.
  Supports Stripe CLI restricted keys (`rkcs_test_*`), standard restricted keys
  (`rk_test_*`, `rk_live_*`), and secret keys (`sk_test_*`, `sk_live_*`).
  """
  @spec classify_key_mode(term()) :: {:ok, boolean()} | :error
  def classify_key_mode(key) when is_binary(key) do
    cond do
      Regex.match?(@live_key_regex, key) -> {:ok, true}
      Regex.match?(@test_key_regex, key) -> {:ok, false}
      true -> :error
    end
  end

  def classify_key_mode(_), do: :error

  @doc "Whether `secret` matches Stripe's `whsec_...` signing secret format."
  @spec valid_webhook_secret?(term()) :: boolean()
  def valid_webhook_secret?(secret) when is_binary(secret),
    do: Regex.match?(@whsec_regex, secret)

  def valid_webhook_secret?(_), do: false

  @doc """
  Parses comma-separated `TECHTREE_STRIPE_RETURN_ORIGINS` (strict `https://<host>`
  in production; permits `http://localhost:<port>` / `http://127.0.0.1:<port>`
  only when `allow_local?: true`).
  """
  @spec parse_return_origins!(String.t() | nil, keyword()) :: [String.t()]
  def parse_return_origins!(nil, _opts), do: []

  def parse_return_origins!(raw, opts) when is_binary(raw) do
    allow_local? = Keyword.get(opts, :allow_local?, false)

    raw
    |> String.split(",", trim: true)
    |> Enum.map(&(&1 |> String.trim() |> String.replace_suffix("/", "")))
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(fn origin ->
      unless valid_origin?(origin, allow_local?) do
        raise ArgumentError,
              "TECHTREE_STRIPE_RETURN_ORIGINS origin #{inspect(origin)} must be https:// and a lowercase host"
      end

      origin
    end)
    |> Enum.uniq()
  end

  @doc """
  Validates a buyer-supplied or server-generated return URL against the
  allowlisted `return_origins`, rejecting embedded credentials, non-HTTPS
  schemes (unless explicitly allowlisted local origin), or foreign hosts.
  """
  @spec validate_return_url(term(), [String.t()]) :: {:ok, String.t()} | {:error, String.t()}
  def validate_return_url(url, origins)
      when is_binary(url) and byte_size(url) in 1..2048 and is_list(origins) do
    trimmed = String.trim(url)

    case URI.new(trimmed) do
      {:ok, %URI{scheme: "https", userinfo: nil, host: host, port: 443}}
      when is_binary(host) ->
        if ("https://" <> String.downcase(host)) in origins,
          do: {:ok, trimmed},
          else: {:error, "return_url host is not in TECHTREE_STRIPE_RETURN_ORIGINS"}

      {:ok, %URI{scheme: "http", userinfo: nil, host: host, port: port}}
      when host in ["localhost", "127.0.0.1"] and is_integer(port) ->
        if ("http://" <> host <> ":" <> Integer.to_string(port)) in origins,
          do: {:ok, trimmed},
          else: {:error, "return_url host is not in TECHTREE_STRIPE_RETURN_ORIGINS"}

      _ ->
        {:error, "return_url must be an https address on an allowed origin"}
    end
  end

  def validate_return_url(_, _),
    do: {:error, "return_url must be a valid https URL under 2048 bytes"}

  @doc """
  Validates that a Stripe Checkout redirect URL returned by Stripe points
  strictly to `https://checkout.stripe.com:443` with `/c/pay/<cs_...>` or
  `/g/pay/<cs_...>` and no userinfo.
  """
  @spec valid_checkout_url?(term(), String.t() | nil) :: boolean()
  def valid_checkout_url?(url, expected_session_id \\ nil)

  def valid_checkout_url?(url, expected_session_id) when is_binary(url) do
    case URI.new(String.trim(url)) do
      {:ok,
       %URI{
         scheme: "https",
         host: "checkout.stripe.com",
         port: 443,
         userinfo: nil,
         path: path
       }}
      when is_binary(path) ->
        path_ok? = Regex.match?(@checkout_path_regex, path)

        id_ok? =
          is_nil(expected_session_id) or
            path in ["/c/pay/" <> expected_session_id, "/g/pay/" <> expected_session_id]

        path_ok? and id_ok?

      _ ->
        false
    end
  end

  def valid_checkout_url?(_, _), do: false

  @doc """
  Checks whether a Stripe Checkout session ID's `cs_live_` / `cs_test_` prefix
  matches the configured `livemode` boolean.
  """
  @spec session_mode_matches?(String.t(), boolean()) :: boolean()
  def session_mode_matches?("cs_live_" <> _, true), do: true
  def session_mode_matches?("cs_test_" <> _, false), do: true
  def session_mode_matches?(_, _), do: false

  @doc "Resolves the Stripe lookup key for a canonical self-serve offer SKU."
  @spec lookup_key_for_offer(String.t()) :: String.t() | nil
  def lookup_key_for_offer("skills-pilot-x402-v1"), do: "techtree_skills_uplift_v1"
  def lookup_key_for_offer("environments-uplift-v1"), do: "techtree_environments_uplift_v1"
  def lookup_key_for_offer("personal-agent-bench-v1"), do: "techtree_personal_agent_bench_v1"
  def lookup_key_for_offer("trace-autofa-v1"), do: "techtree_trace_autofa_v1"
  def lookup_key_for_offer("codebase-rl-v1"), do: "techtree_codebase_rl_v1"
  def lookup_key_for_offer(_), do: nil

  defp resolve_and_validate_return_origins(origins, allow_local?)
       when is_list(origins) and origins != [] do
    normalize_origin_list(origins, allow_local?)
  end

  defp resolve_and_validate_return_origins(origins, allow_local?) when is_binary(origins) do
    entries = String.split(origins, ",", trim: true)

    if entries == [],
      do: fallback_site_origin(allow_local?),
      else: normalize_origin_list(entries, allow_local?)
  end

  defp resolve_and_validate_return_origins(nil, allow_local?),
    do: fallback_site_origin(allow_local?)

  defp resolve_and_validate_return_origins([], allow_local?),
    do: fallback_site_origin(allow_local?)

  defp resolve_and_validate_return_origins(_invalid, _allow_local?), do: :error

  defp fallback_site_origin(allow_local?) do
    case Application.get_env(:regents, :site_origin) do
      origin when is_binary(origin) and origin != "" ->
        normalize_origin_list([origin], allow_local?)

      _ ->
        :error
    end
  end

  defp normalize_origin_list(entries, allow_local?) do
    normalized =
      Enum.reduce_while(entries, [], fn entry, acc ->
        case normalize_single_origin(entry, allow_local?) do
          {:ok, origin} -> {:cont, [origin | acc]}
          :error -> {:halt, :error}
        end
      end)

    case normalized do
      :error -> :error
      [] -> :error
      list -> {:ok, list |> Enum.reverse() |> Enum.uniq()}
    end
  end

  defp normalize_single_origin(entry, allow_local?) when is_binary(entry) do
    origin = entry |> String.trim() |> String.replace_suffix("/", "")
    if valid_origin?(origin, allow_local?), do: {:ok, origin}, else: :error
  end

  defp normalize_single_origin(_entry, _allow_local?), do: :error

  defp valid_origin?(origin, allow_local?) do
    Regex.match?(@origin_regex, origin) or
      (allow_local? and Regex.match?(@local_origin_regex, origin))
  end

  defp parse_network_id(value) do
    case normalize_binary(value) do
      id when is_binary(id) ->
        if Regex.match?(@network_id_regex, id), do: id, else: nil

      _ ->
        nil
    end
  end

  defp parse_payment_method_types(types) when is_list(types) do
    parsed =
      types
      |> Enum.map(&normalize_binary/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.map(&String.downcase/1)
      |> Enum.filter(&(&1 in @allowed_mpp_payment_method_types))
      |> Enum.uniq()

    if parsed == [], do: @default_mpp_payment_method_types, else: parsed
  end

  defp parse_payment_method_types(raw) when is_binary(raw) do
    raw
    |> String.split(",", trim: true)
    |> parse_payment_method_types()
  end

  defp parse_payment_method_types(_), do: @default_mpp_payment_method_types

  defp normalize_binary(value) when is_binary(value) do
    trimmed = String.trim(value)
    if trimmed == "", do: nil, else: trimmed
  end

  defp normalize_binary(_), do: nil
end
