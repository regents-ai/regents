defmodule Regents.Techtree.Factory.PaymentRails do
  @moduledoc """
  Multi-rail settlement configuration, MPP HMAC-bound challenge/credential
  helpers, and EVM JSON-RPC verification for Techtree's call-less $149 Skill
  Uplift service across:

  1. Base Mainnet (`eip155:8453`) — x402 v2 `USDC` (`0x8335...2913`, 6 decimals)
  2. Tempo Mainnet (`eip155:4217`) — MPP `USDC.e` (`0x20c0...8b50`, 6 decimals)
  3. Circle Arc Mainnet (`eip155:5042`, domain `26`) — `USDC`
     (`0x3600...0000`, 6-decimal ERC-20 / 18-decimal native gas) via x402 v2 or
     direct on-chain proof / MPP `method="arc"`.
  """

  alias RegentPayments.{CanonicalJSON, USDC}
  alias Regents.Chain.Address
  alias Regents.Techtree.Billing.Stripe
  alias Regents.Techtree.Factory.SkillsX402Promo

  @tempo_chain_id 4217
  @tempo_network "eip155:4217"
  @tempo_asset "0x20c000000000000000000000b9537d11c60e8b50"
  @default_tempo_rpc_url "https://rpc.tempo.xyz"

  @arc_chain_id 5042
  @arc_network "eip155:5042"
  @arc_circle_domain 26
  @arc_asset "0x3600000000000000000000000000000000000000"
  @arc_signing_domain %{"name" => "USDC", "version" => "2"}
  @default_arc_rpc_url "https://rpc.mainnet.arc.io"

  @realm "regents.sh"
  @mpp_hmac_prefix "techtree-skills-mpp-v1"
  @default_ttl_seconds 300
  @max_block_age_seconds 86_400
  @max_future_skew_seconds 300
  @max_raw_tx_hex_bytes 131_072
  @max_credential_bytes 16_384

  # keccak256("Transfer(address,address,uint256)")
  @transfer_topic "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
  # keccak256("TransferWithMemo(address,address,uint256,bytes32)") (Tempo TIP-20)
  @transfer_with_memo_topic "0x57bc7354aa85aed339e000bccffabbc529466af35f0772c8f8ee1145927de7f0"
  @zero_address "0x" <> String.duplicate("0", 40)
  @tx_hash_pattern ~r/\A0x[0-9a-fA-F]{64}\z/
  @memo_pattern ~r/\A0x[0-9a-fA-F]{64}\z/
  @sha256_pattern ~r/\A[0-9a-fA-F]{64}\z/
  @raw_tx_pattern ~r/\A0x(?:[0-9a-fA-F]{2})+\z/
  @topic_addr_pattern ~r/\A0x0{24}([0-9a-fA-F]{40})\z/

  defmodule HTTPRpc do
    @moduledoc false

    @timeout_ms 8_000

    @spec call(String.t(), String.t(), list()) :: {:ok, term()} | {:error, term()}
    def call(url, method, params) when is_binary(url) and is_binary(method) and is_list(params) do
      case Req.post(url,
             json: %{jsonrpc: "2.0", id: 1, method: method, params: params},
             finch: [pool_timeout: 3_000, conn_opts: [transport_opts: [timeout: 3_000]]],
             receive_timeout: @timeout_ms,
             retry: false
           ) do
        {:ok, %{status: 200, body: %{"result" => result}}} ->
          {:ok, result}

        {:ok, %{status: 200, body: %{"error" => error}}} ->
          {:error, {:rpc_error, error}}

        {:ok, %{status: status}} ->
          {:error, {:rpc_http_status, status}}

        {:error, _reason} ->
          {:error, :rpc_unavailable}
      end
    rescue
      _ -> {:error, :rpc_unavailable}
    end
  end

  # --- Constants & config (reads live promo price dynamically from SkillsX402Promo) ---

  def price_cents, do: SkillsX402Promo.price_cents()
  def price_usdc(cents \\ price_cents()), do: SkillsX402Promo.price_usdc(cents)
  def price_atomic(cents \\ price_cents()), do: SkillsX402Promo.price_atomic(cents)
  def price_atomic_int(cents \\ price_cents()), do: SkillsX402Promo.price_atomic_int(cents)
  def arc_native_wei(cents \\ price_cents()), do: SkillsX402Promo.arc_native_wei(cents)

  def base_network, do: USDC.network()
  def base_chain_id, do: USDC.chain_id()
  def base_asset, do: USDC.asset()
  def base_signing_domain, do: USDC.signing_domain()

  def tempo_network, do: @tempo_network
  def tempo_chain_id, do: @tempo_chain_id
  def tempo_asset, do: @tempo_asset

  def tempo_rpc_url do
    case Application.get_env(:regents, :techtree_tempo_rpc_url) do
      url when is_binary(url) and url != "" -> url
      _ -> @default_tempo_rpc_url
    end
  end

  def arc_network, do: @arc_network
  def arc_chain_id, do: @arc_chain_id
  def arc_circle_domain, do: @arc_circle_domain
  def arc_asset, do: @arc_asset
  def arc_signing_domain, do: @arc_signing_domain

  def arc_rpc_url do
    case Application.get_env(:regents, :techtree_arc_rpc_url) do
      url when is_binary(url) and url != "" -> url
      _ -> @default_arc_rpc_url
    end
  end

  def evm_rpc_module do
    Application.get_env(:regents, :techtree_evm_rpc, HTTPRpc)
  end

  # --- Discovery & x402 terms ---

  @spec discovery_rails(String.t() | nil, pos_integer(), keyword()) :: [map()]
  def discovery_rails(treasury, cents \\ price_cents(), opts \\ []) do
    usdc = price_usdc(cents)
    atomic = price_atomic(cents)
    native_wei = Integer.to_string(arc_native_wei(cents))
    stripe_enabled? = Keyword.get(opts, :stripe_configured, false)
    stripe_endpoint = Keyword.get(opts, :stripe_endpoint)
    stripe_mpp = Keyword.get(opts, :stripe_mpp)

    crypto_rails = [
      %{
        id: "base_x402",
        label: "Base Mainnet USDC (x402 v2)",
        protocol: "x402",
        x402_version: 2,
        scheme: "exact",
        network: base_network(),
        chain_id: base_chain_id(),
        asset: base_asset(),
        symbol: "USDC",
        decimals: 6,
        price_usdc: usdc,
        price_atomic: atomic,
        pay_to: treasury,
        signing_domain: base_signing_domain(),
        request_headers: ["PAYMENT-SIGNATURE", "X-PAYMENT"],
        response_headers: ["PAYMENT-REQUIRED", "PAYMENT-RESPONSE"]
      },
      %{
        id: "tempo_mpp",
        label: "Tempo Mainnet USDC.e (MPP charge)",
        protocol: "mpp",
        method: "tempo",
        intent: "charge",
        network: @tempo_network,
        chain_id: @tempo_chain_id,
        asset: @tempo_asset,
        symbol: "USDC.e",
        decimals: 6,
        price_usdc: usdc,
        price_atomic: atomic,
        pay_to: treasury,
        payload_types:
          if(SkillsX402Promo.tempo_pull_only?(),
            do: ["transaction"],
            else: ["hash", "transaction"]
          ),
        supported_modes:
          if(SkillsX402Promo.tempo_pull_only?(), do: ["pull"], else: ["pull", "push"]),
        request_headers: ["Authorization: Payment <base64url-credential>"],
        response_headers: ["WWW-Authenticate", "Payment-Receipt"]
      },
      %{
        id: "arc_usdc",
        label: "Circle Arc Mainnet USDC (x402 v2 & MPP / direct on-chain)",
        protocol: "x402+mpp",
        protocols: ["x402", "mpp", "direct_tx"],
        x402_version: 2,
        scheme: "exact",
        method: "arc",
        intent: "charge",
        network: @arc_network,
        chain_id: @arc_chain_id,
        circle_domain: @arc_circle_domain,
        asset: @arc_asset,
        symbol: "USDC",
        decimals: 6,
        native_decimals: 18,
        price_usdc: usdc,
        price_atomic: atomic,
        price_native_wei: native_wei,
        pay_to: treasury,
        signing_domain: @arc_signing_domain,
        payload_types: ["hash", "transaction"],
        request_headers: [
          "PAYMENT-SIGNATURE",
          "Authorization: Payment <base64url-credential>",
          "X-Arc-Tx-Hash"
        ],
        response_headers: [
          "PAYMENT-REQUIRED",
          "PAYMENT-RESPONSE",
          "WWW-Authenticate",
          "Payment-Receipt"
        ]
      }
    ]

    stripe_mpp_rails =
      case stripe_mpp do
        %{network_id: network_id} = cfg when is_binary(network_id) ->
          [
            %{
              id: "stripe_mpp",
              label: "Stripe Machine Payments (MPP method=\"stripe\", Shared Payment Token)",
              protocol: "mpp",
              method: "stripe",
              intent: "charge",
              currency: "usd",
              decimals: 2,
              price_usd: usdc,
              amount_minor: Integer.to_string(cents),
              network_id: network_id,
              payment_method_types: cfg[:payment_method_types] || ["card"],
              request_headers: ["Authorization: Payment <base64url-credential>"],
              response_headers: ["WWW-Authenticate", "Payment-Receipt"],
              auto_refund: true
            }
          ]

        _ ->
          []
      end

    stripe_checkout_rails =
      if stripe_enabled? do
        [
          %{
            id: "stripe_checkout",
            label: "Stripe Checkout (USD card / Apple Pay / Link)",
            protocol: "stripe",
            mode: "payment",
            currency: "usd",
            price_usd: usdc,
            endpoint: stripe_endpoint,
            auto_refund: true
          }
        ]
      else
        []
      end

    crypto_rails ++ stripe_mpp_rails ++ stripe_checkout_rails
  end

  @spec x402_requirements(String.t(), pos_integer(), pos_integer(), keyword()) :: [map()]
  def x402_requirements(
        treasury,
        max_timeout_seconds \\ @default_ttl_seconds,
        cents \\ price_cents(),
        opts \\ []
      ) do
    networks = Keyword.get(opts, :networks, [:base, :arc])

    []
    |> then(fn acc ->
      if :base in networks,
        do: acc ++ [base_x402_requirement(treasury, max_timeout_seconds, cents)],
        else: acc
    end)
    |> then(fn acc ->
      if :arc in networks,
        do: acc ++ [arc_x402_requirement(treasury, max_timeout_seconds, cents)],
        else: acc
    end)
  end

  @spec base_x402_requirement(String.t(), pos_integer(), pos_integer()) :: map()
  def base_x402_requirement(
        treasury,
        max_timeout_seconds \\ @default_ttl_seconds,
        cents \\ price_cents()
      ) do
    %{
      "scheme" => "exact",
      "network" => base_network(),
      "amount" => price_atomic(cents),
      "asset" => base_asset(),
      "payTo" => treasury,
      "maxTimeoutSeconds" => max_timeout_seconds,
      "extra" => base_signing_domain()
    }
  end

  @spec arc_x402_requirement(String.t(), pos_integer(), pos_integer()) :: map()
  def arc_x402_requirement(
        treasury,
        max_timeout_seconds \\ @default_ttl_seconds,
        cents \\ price_cents()
      ) do
    %{
      "scheme" => "exact",
      "network" => @arc_network,
      "amount" => price_atomic(cents),
      "asset" => @arc_asset,
      "payTo" => treasury,
      "maxTimeoutSeconds" => max_timeout_seconds,
      "extra" => @arc_signing_domain
    }
  end

  # --- Payment references & rail decoding ---

  @spec payment_reference(:base_x402 | :tempo_mpp | :arc_x402 | :arc_usdc, String.t()) ::
          String.t()
  def payment_reference(:base_x402, tx_hash), do: "base:x402:usdc:" <> String.downcase(tx_hash)
  def payment_reference(:tempo_mpp, tx_hash), do: "tempo:mpp:usdc_e:" <> String.downcase(tx_hash)
  def payment_reference(:arc_x402, tx_hash), do: "arc:x402:usdc:" <> String.downcase(tx_hash)
  def payment_reference(:arc_usdc, tx_hash), do: "arc:usdc:" <> String.downcase(tx_hash)

  @spec parse_rail_from_reference(String.t() | nil) ::
          {:stripe, map()} | {:tempo, map()} | {:arc, map()} | :base
  def parse_rail_from_reference("stripe:" <> _rest) do
    {:stripe,
     %{
       rail: "stripe_checkout",
       network: "stripe",
       chain_id: nil,
       asset: "USD"
     }}
  end

  def parse_rail_from_reference("tempo:mpp:usdc_e:" <> _tx) do
    {:tempo,
     %{
       rail: "tempo_mpp",
       network: @tempo_network,
       chain_id: @tempo_chain_id,
       asset: @tempo_asset
     }}
  end

  def parse_rail_from_reference("arc:x402:usdc:" <> _tx) do
    {:arc,
     %{
       rail: "arc_x402",
       network: @arc_network,
       chain_id: @arc_chain_id,
       asset: @arc_asset
     }}
  end

  def parse_rail_from_reference("arc:usdc:" <> _tx) do
    {:arc,
     %{
       rail: "arc_usdc",
       network: @arc_network,
       chain_id: @arc_chain_id,
       asset: @arc_asset
     }}
  end

  def parse_rail_from_reference(_other), do: :base

  # --- MPP Challenge generation & credential verification ---

  @doc "Event topic0 for Tempo TIP-20 TransferWithMemo(address,address,uint256,bytes32)."
  @spec transfer_with_memo_topic() :: String.t()
  def transfer_with_memo_topic, do: @transfer_with_memo_topic

  @doc "32-byte hex memo binding an on-chain Tempo or Arc payment to a Skill archive digest."
  @spec material_memo(String.t() | nil) :: String.t() | nil
  def material_memo(sha256) when is_binary(sha256) do
    trimmed = String.downcase(String.trim(sha256))
    if Regex.match?(@sha256_pattern, trimmed), do: "0x" <> trimmed, else: nil
  end

  def material_memo(_), do: nil

  @spec build_mpp_challenges(String.t() | nil, String.t(), keyword()) :: [map()]
  def build_mpp_challenges(treasury, secret, opts \\ [])
      when (is_binary(treasury) or is_nil(treasury)) and is_binary(secret) do
    cents = Keyword.get(opts, :price_cents, price_cents())
    atomic = price_atomic(cents)
    now = Keyword.get(opts, :now) || DateTime.utc_now()
    ttl = Keyword.get(opts, :ttl_seconds, @default_ttl_seconds)
    description = Keyword.get(opts, :description, SkillsX402Promo.description(cents))
    material_sha256 = normalize_sha256(Keyword.get(opts, :material_sha256))
    memo = material_memo(material_sha256)
    stripe_mpp = Keyword.get(opts, :stripe_mpp)

    expires =
      now |> DateTime.add(ttl, :second) |> DateTime.truncate(:second) |> DateTime.to_iso8601()

    methods = Keyword.get(opts, :methods, ["tempo", "arc"])

    []
    |> maybe_append_tempo_challenge(
      "tempo" in methods and is_binary(treasury),
      treasury,
      atomic,
      description,
      memo,
      expires,
      secret
    )
    |> maybe_append_arc_challenge(
      "arc" in methods and is_binary(treasury),
      treasury,
      atomic,
      description,
      memo,
      expires,
      secret
    )
    |> maybe_append_stripe_challenge(
      "stripe" in methods,
      stripe_mpp,
      cents,
      description,
      material_sha256,
      expires,
      secret
    )
  end

  defp maybe_append_tempo_challenge(acc, false, _, _, _, _, _, _), do: acc

  defp maybe_append_tempo_challenge(
         acc,
         true,
         treasury,
         atomic,
         description,
         memo,
         expires,
         secret
       ) do
    tempo_details =
      %{"chainId" => @tempo_chain_id, "feePayer" => false}
      |> maybe_put_memo(memo)
      |> maybe_put_tempo_supported_modes(memo)

    tempo_request = %{
      "amount" => atomic,
      "currency" => @tempo_asset,
      "decimals" => 6,
      "recipient" => treasury,
      "network" => @tempo_network,
      "description" => description,
      "methodDetails" => tempo_details
    }

    acc ++ [sign_mpp_challenge("tempo", "charge", expires, tempo_request, secret)]
  end

  defp maybe_append_arc_challenge(acc, false, _, _, _, _, _, _), do: acc

  defp maybe_append_arc_challenge(
         acc,
         true,
         treasury,
         atomic,
         description,
         memo,
         expires,
         secret
       ) do
    arc_details =
      %{
        "chainId" => @arc_chain_id,
        "feePayer" => false,
        "nativeDecimals" => 18,
        "erc20Decimals" => 6
      }
      |> maybe_put_memo(memo)

    arc_request = %{
      "amount" => atomic,
      "currency" => @arc_asset,
      "decimals" => 6,
      "recipient" => treasury,
      "network" => @arc_network,
      "description" => description,
      "methodDetails" => arc_details
    }

    acc ++ [sign_mpp_challenge("arc", "charge", expires, arc_request, secret)]
  end

  defp maybe_append_stripe_challenge(
         acc,
         true,
         %{network_id: network_id} = stripe_mpp,
         cents,
         description,
         material_sha256,
         expires,
         secret
       )
       when is_binary(network_id) and network_id != "" do
    stripe_details =
      %{
        "networkId" => network_id,
        "paymentMethodTypes" => stripe_mpp[:payment_method_types] || ["card"]
      }
      |> maybe_put_stripe_metadata(material_sha256)

    stripe_request = %{
      "amount" => Integer.to_string(cents),
      "currency" => "usd",
      "decimals" => 2,
      "description" => description,
      "methodDetails" => stripe_details
    }

    acc ++ [sign_mpp_challenge("stripe", "charge", expires, stripe_request, secret)]
  end

  defp maybe_append_stripe_challenge(acc, _, _, _, _, _, _, _), do: acc

  defp sign_mpp_challenge(method, intent, expires, request_map, secret) do
    request_b64 = request_map |> CanonicalJSON.encode() |> Base.url_encode64(padding: false)
    id = compute_challenge_id(secret, method, intent, expires, request_b64)

    header =
      ~s(Payment id="#{id}", realm="#{@realm}", method="#{method}", intent="#{intent}", expires="#{expires}", request="#{request_b64}")

    %{
      id: id,
      realm: @realm,
      method: method,
      intent: intent,
      expires: expires,
      request_b64: request_b64,
      request: request_map,
      header: header
    }
  end

  @spec compute_challenge_id(String.t(), String.t(), String.t(), String.t(), String.t()) ::
          String.t()
  def compute_challenge_id(secret, method, intent, expires, request_b64) do
    data = "#{@mpp_hmac_prefix}|#{method}|#{intent}|#{expires}|#{request_b64}"
    mac = :crypto.mac(:hmac, :sha256, secret, data)
    "mpp_" <> Base.url_encode64(mac, padding: false)
  end

  @spec decode_and_verify_mpp_credential(String.t(), String.t() | nil, String.t(), keyword()) ::
          {:ok, map()} | {:error, String.t()}
  def decode_and_verify_mpp_credential(raw_token, treasury, secret, opts \\ [])

  def decode_and_verify_mpp_credential(raw_token, treasury, secret, opts)
      when is_binary(raw_token) and (is_binary(treasury) or is_nil(treasury)) and
             is_binary(secret) do
    cents = Keyword.get(opts, :price_cents, price_cents())
    now = Keyword.get(opts, :now) || DateTime.utc_now()
    stripe_mpp = Keyword.get(opts, :stripe_mpp)
    trimmed = String.trim(raw_token)

    with :ok <- check_credential_size(trimmed),
         {:ok, decoded} <- decode_b64_json(trimmed),
         {:ok, challenge} <- extract_mpp_challenge(decoded),
         {:ok, method, expected_network, expected_currency} <- validate_mpp_method(challenge),
         :ok <- verify_challenge_hmac(challenge, secret),
         :ok <- verify_challenge_not_expired(challenge["expires"], now),
         {:ok, req} <- decode_b64_json(challenge["request"]),
         :ok <-
           verify_challenge_request(
             method,
             req,
             treasury,
             stripe_mpp,
             expected_network,
             expected_currency,
             cents
           ),
         {:ok, payload} <- validate_mpp_payload(method, decoded["payload"]) do
      {:ok,
       Map.merge(payload, %{
         method: method,
         challenge_id: challenge["id"],
         challenge_memo: normalize_memo(get_in(req, ["methodDetails", "memo"])),
         challenge_material_sha256:
           normalize_sha256(get_in(req, ["methodDetails", "metadata", "material_sha256"])),
         supported_modes: get_in(req, ["methodDetails", "supportedModes"]),
         network: expected_network,
         asset: expected_currency
       })}
    end
  end

  def decode_and_verify_mpp_credential(_, _, _, _),
    do: {:error, "Malformed MPP Authorization: Payment credential."}

  defp check_credential_size(token) when byte_size(token) in 1..@max_credential_bytes, do: :ok
  defp check_credential_size(_), do: {:error, "MPP Payment credential is empty or too large."}

  defp extract_mpp_challenge(decoded) when is_map(decoded) do
    ch = if is_map(decoded["challenge"]), do: decoded["challenge"], else: %{}

    merged = %{
      "id" => challenge_field(ch, decoded, "id"),
      "method" => challenge_field(ch, decoded, "method"),
      "intent" => challenge_field(ch, decoded, "intent"),
      "expires" => challenge_field(ch, decoded, "expires"),
      "request" => encode_mpp_request(challenge_field(ch, decoded, "request"))
    }

    if Enum.all?(~w(id method intent expires request), &non_empty_binary?(merged[&1])) do
      {:ok, merged}
    else
      {:error, "MPP credential must include challenge id, method, intent, expires, and request."}
    end
  end

  defp challenge_field(ch, decoded, key), do: ch[key] || decoded[key]

  defp encode_mpp_request(raw) when is_binary(raw) and raw != "", do: raw

  defp encode_mpp_request(raw) when is_map(raw) and map_size(raw) > 0,
    do: raw |> CanonicalJSON.encode() |> Base.url_encode64(padding: false)

  defp encode_mpp_request(_raw), do: nil

  defp non_empty_binary?(val), do: is_binary(val) and val != ""

  defp validate_mpp_method(%{"method" => "tempo", "intent" => "charge"}),
    do: {:ok, "tempo", @tempo_network, @tempo_asset}

  defp validate_mpp_method(%{"method" => "arc", "intent" => "charge"}),
    do: {:ok, "arc", @arc_network, @arc_asset}

  defp validate_mpp_method(%{"method" => "stripe", "intent" => "charge"}),
    do: {:ok, "stripe", "stripe", "usd"}

  defp validate_mpp_method(%{"intent" => intent}) when intent != "charge",
    do: {:error, "Unsupported MPP intent; only intent=\"charge\" is accepted."}

  defp validate_mpp_method(_),
    do: {:error, "Unsupported MPP method; expected \"tempo\", \"arc\", or \"stripe\"."}

  defp verify_challenge_hmac(challenge, secret) do
    expected =
      compute_challenge_id(
        secret,
        challenge["method"],
        challenge["intent"],
        challenge["expires"],
        challenge["request"]
      )

    if byte_size(challenge["id"]) == byte_size(expected) and
         Plug.Crypto.secure_compare(challenge["id"], expected) do
      :ok
    else
      {:error, "Invalid or tampered MPP challenge id."}
    end
  end

  defp verify_challenge_not_expired(expires, now) do
    case DateTime.from_iso8601(expires) do
      {:ok, exp_dt, _offset} ->
        if DateTime.diff(exp_dt, now, :second) > 0,
          do: :ok,
          else: {:error, "MPP payment challenge has expired."}

      _ ->
        {:error, "MPP challenge expires timestamp is not valid ISO-8601."}
    end
  end

  defp verify_challenge_request(
         "stripe",
         req,
         _treasury,
         %{network_id: expected_network_id},
         _expected_network,
         "usd",
         cents
       )
       when is_map(req) and is_binary(expected_network_id) do
    expected_cents = Integer.to_string(cents)

    with true <- req["amount"] == expected_cents,
         currency when is_binary(currency) <- req["currency"],
         true <- String.downcase(String.trim(currency)) == "usd",
         true <- req["decimals"] == 2,
         true <- get_in(req, ["methodDetails", "networkId"]) == expected_network_id do
      :ok
    else
      _ ->
        {:error,
         "Stripe MPP challenge request does not match current $#{price_usdc(cents)} USD payment terms."}
    end
  end

  defp verify_challenge_request("stripe", _req, _treasury, _stripe_mpp, _, _, _),
    do: {:error, "Stripe MPP is not configured on this host."}

  defp verify_challenge_request(
         _evm_method,
         req,
         treasury,
         _stripe_mpp,
         expected_network,
         expected_currency,
         cents
       )
       when is_map(req) and is_binary(treasury) do
    expected_atomic = price_atomic(cents)

    expected_chain_id =
      if expected_network == @tempo_network, do: @tempo_chain_id, else: @arc_chain_id

    network_ok? =
      req["network"] == expected_network or
        (is_nil(req["network"]) and get_in(req, ["methodDetails", "chainId"]) == expected_chain_id)

    with true <- req["amount"] == expected_atomic,
         currency when is_binary(currency) <- req["currency"],
         true <- String.downcase(String.trim(currency)) == expected_currency,
         {:ok, recipient} <- Address.normalize(req["recipient"]),
         true <- recipient == treasury,
         true <- network_ok? do
      :ok
    else
      _ ->
        {:error,
         "MPP challenge request does not match current $#{price_usdc(cents)} payment terms."}
    end
  end

  defp verify_challenge_request(_evm_method, _req, nil, _stripe_mpp, _, _, _),
    do: {:error, "On-chain MPP treasury is not configured on this host."}

  defp validate_mpp_payload("stripe", %{"spt" => spt} = payload) when is_binary(spt) do
    trimmed = String.trim(spt)

    if Stripe.valid_spt?(trimmed) do
      external_id =
        case payload["externalId"] do
          v when is_binary(v) and byte_size(v) in 1..128 -> String.trim(v)
          _ -> nil
        end

      {:ok, %{payload_type: :spt, spt: trimmed, external_id: external_id}}
    else
      {:error, "Stripe MPP payload must carry a valid Shared Payment Token (spt_...)."}
    end
  end

  defp validate_mpp_payload("stripe", _),
    do: {:error, "Stripe MPP payload must carry a Shared Payment Token in payload.spt."}

  defp validate_mpp_payload(_evm_method, %{"type" => "hash", "hash" => hash}) do
    if valid_tx_hash?(hash) do
      {:ok, %{payload_type: :hash, tx_hash: String.downcase(hash)}}
    else
      {:error, "MPP hash payload must carry a 0x-prefixed 32-byte transaction hash."}
    end
  end

  defp validate_mpp_payload(_evm_method, %{"type" => "transaction"} = payload) do
    raw_tx = payload["signature"] || payload["transaction"]

    if valid_raw_tx?(raw_tx) do
      {:ok, %{payload_type: :transaction, raw_tx: raw_tx}}
    else
      {:error, "MPP transaction payload must carry a 0x-prefixed signed raw transaction."}
    end
  end

  defp validate_mpp_payload(_evm_method, _),
    do: {:error, "MPP payload must have type \"hash\" or \"transaction\"."}

  # --- On-chain RPC verification (Tempo & Arc) ---

  @spec broadcast_and_fetch_receipt(String.t(), pos_integer(), String.t(), keyword()) ::
          {:ok, String.t(), map()} | {:error, atom() | tuple()}
  def broadcast_and_fetch_receipt(rpc_url, expected_chain_id, raw_tx, opts \\ []) do
    rpc = Keyword.get(opts, :rpc, evm_rpc_module())

    poll_attempts =
      Keyword.get(
        opts,
        :poll_attempts,
        Application.get_env(:regents, :techtree_rpc_poll_attempts, 20)
      )

    poll_interval_ms =
      Keyword.get(
        opts,
        :poll_interval_ms,
        Application.get_env(:regents, :techtree_rpc_poll_interval_ms, 500)
      )

    on_broadcast = Keyword.get(opts, :on_broadcast)

    with :ok <- verify_chain_id(rpc, rpc_url, expected_chain_id),
         {:ok, tx_hash} <- send_raw_transaction(rpc, rpc_url, raw_tx) do
      if is_function(on_broadcast, 1), do: on_broadcast.(tx_hash)

      case poll_receipt(rpc, rpc_url, tx_hash, poll_attempts, poll_interval_ms) do
        {:ok, receipt} -> {:ok, tx_hash, receipt}
        {:error, :receipt_timeout} -> {:error, {:receipt_timeout, tx_hash}}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  @spec verify_tempo_hash(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, atom() | tuple()}
  def verify_tempo_hash(tx_hash, treasury, opts \\ []) do
    rpc = Keyword.get(opts, :rpc, evm_rpc_module())
    rpc_url = Keyword.get(opts, :rpc_url, tempo_rpc_url())

    with {:ok, normalized_hash} <- normalize_tx_hash(tx_hash),
         :ok <- verify_chain_id(rpc, rpc_url, @tempo_chain_id),
         {:ok, receipt} <- fetch_receipt(rpc, rpc_url, normalized_hash) do
      verify_tempo_receipt(
        normalized_hash,
        receipt,
        treasury,
        Keyword.merge(opts, rpc: rpc, rpc_url: rpc_url)
      )
    end
  end

  @spec verify_tempo_receipt(String.t(), map(), String.t(), keyword()) ::
          {:ok, map()} | {:error, atom() | tuple()}
  def verify_tempo_receipt(tx_hash, receipt, treasury, opts \\ []) do
    rpc = Keyword.get(opts, :rpc, evm_rpc_module())
    rpc_url = Keyword.get(opts, :rpc_url, tempo_rpc_url())
    now = Keyword.get(opts, :now, System.system_time(:second))
    cents = Keyword.get(opts, :price_cents, price_cents())
    min_atomic = price_atomic_int(cents)

    with {:ok, normalized_hash} <- normalize_tx_hash(tx_hash),
         :ok <- verify_receipt_status(receipt, normalized_hash),
         :ok <- verify_block_recency(rpc, rpc_url, receipt["blockNumber"], now),
         {:ok, %{payer: payer, log_index: log_index, amount_atomic: amount, memo: memo}} <-
           find_erc20_transfer(receipt["logs"], @tempo_asset, treasury, min_atomic) do
      {:ok,
       %{
         rail: :tempo_mpp,
         method: "tempo",
         network: @tempo_network,
         asset: @tempo_asset,
         tx_hash: normalized_hash,
         log_index: log_index,
         payer: payer,
         amount_atomic: amount,
         memo: memo,
         payment_reference: payment_reference(:tempo_mpp, normalized_hash)
       }}
    end
  end

  @spec verify_arc_hash(String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, atom() | tuple()}
  def verify_arc_hash(tx_hash, treasury, opts \\ []) do
    rpc = Keyword.get(opts, :rpc, evm_rpc_module())
    rpc_url = Keyword.get(opts, :rpc_url, arc_rpc_url())

    with {:ok, normalized_hash} <- normalize_tx_hash(tx_hash),
         :ok <- verify_chain_id(rpc, rpc_url, @arc_chain_id),
         {:ok, receipt} <- fetch_receipt(rpc, rpc_url, normalized_hash) do
      verify_arc_receipt(
        normalized_hash,
        receipt,
        treasury,
        Keyword.merge(opts, rpc: rpc, rpc_url: rpc_url)
      )
    end
  end

  @spec verify_arc_receipt(String.t(), map(), String.t(), keyword()) ::
          {:ok, map()} | {:error, atom() | tuple()}
  def verify_arc_receipt(tx_hash, receipt, treasury, opts \\ []) do
    rpc = Keyword.get(opts, :rpc, evm_rpc_module())
    rpc_url = Keyword.get(opts, :rpc_url, arc_rpc_url())
    now = Keyword.get(opts, :now, System.system_time(:second))
    cents = Keyword.get(opts, :price_cents, price_cents())

    with {:ok, normalized_hash} <- normalize_tx_hash(tx_hash),
         :ok <- verify_receipt_status(receipt, normalized_hash),
         :ok <- verify_block_recency(rpc, rpc_url, receipt["blockNumber"], now),
         {:ok, transfer} <-
           match_arc_transfer(rpc, rpc_url, normalized_hash, receipt["logs"], treasury, cents) do
      {:ok,
       %{
         rail: :arc_usdc,
         method: "arc",
         network: @arc_network,
         asset: @arc_asset,
         tx_hash: normalized_hash,
         log_index: transfer.log_index,
         payer: transfer.payer,
         amount_atomic: transfer.amount_atomic,
         memo: transfer.memo,
         transfer_kind: transfer.transfer_kind,
         payment_reference: payment_reference(:arc_usdc, normalized_hash)
       }}
    end
  end

  @doc """
  Verifies an on-chain Tempo `USDC.e` transfer matching exact `from`, `to`,
  and `>= min_atomic` (used by `PilotInvoice.verify/2` for Tempo refunds).
  """
  @spec verify_tempo_transfer_hash(String.t(), String.t(), String.t(), pos_integer(), keyword()) ::
          {:ok, %{hash: String.t(), log_index: non_neg_integer()}} | {:error, term()}
  def verify_tempo_transfer_hash(tx_hash, expected_from, expected_to, min_atomic, opts \\ []) do
    rpc = Keyword.get(opts, :rpc, evm_rpc_module())
    rpc_url = Keyword.get(opts, :rpc_url, tempo_rpc_url())
    now = Keyword.get(opts, :now, System.system_time(:second))

    with {:ok, normalized_hash} <- normalize_tx_hash(tx_hash),
         {:ok, from_addr} <- Address.normalize(expected_from),
         {:ok, to_addr} <- Address.normalize(expected_to),
         :ok <- verify_chain_id(rpc, rpc_url, @tempo_chain_id),
         {:ok, receipt} <- fetch_receipt(rpc, rpc_url, normalized_hash),
         :ok <- verify_receipt_status(receipt, normalized_hash),
         :ok <- verify_block_recency(rpc, rpc_url, receipt["blockNumber"], now),
         {:ok, %{payer: ^from_addr, log_index: log_index}} <-
           find_erc20_transfer(receipt["logs"], @tempo_asset, to_addr, min_atomic) do
      {:ok, %{hash: normalized_hash, log_index: log_index}}
    else
      {:ok, %{payer: _other}} -> {:error, :wrong_sender}
      {:error, reason} -> {:error, reason}
      _ -> {:error, :transfer_not_found}
    end
  end

  @doc """
  Verifies an on-chain Arc `USDC` (ERC-20 or native 18-decimal) transfer matching
  exact `from`, `to`, and `>= min_atomic` (used by `PilotInvoice.verify/2` for Arc refunds).
  """
  @spec verify_arc_transfer_hash(String.t(), String.t(), String.t(), pos_integer(), keyword()) ::
          {:ok, %{hash: String.t(), log_index: non_neg_integer()}} | {:error, term()}
  def verify_arc_transfer_hash(tx_hash, expected_from, expected_to, min_atomic, opts \\ []) do
    rpc = Keyword.get(opts, :rpc, evm_rpc_module())
    rpc_url = Keyword.get(opts, :rpc_url, arc_rpc_url())
    now = Keyword.get(opts, :now, System.system_time(:second))
    cents = max(div(min_atomic, 10_000), 1)

    with {:ok, normalized_hash} <- normalize_tx_hash(tx_hash),
         {:ok, from_addr} <- Address.normalize(expected_from),
         {:ok, to_addr} <- Address.normalize(expected_to),
         :ok <- verify_chain_id(rpc, rpc_url, @arc_chain_id),
         {:ok, receipt} <- fetch_receipt(rpc, rpc_url, normalized_hash),
         :ok <- verify_receipt_status(receipt, normalized_hash),
         :ok <- verify_block_recency(rpc, rpc_url, receipt["blockNumber"], now),
         {:ok, %{payer: ^from_addr, log_index: log_index}} <-
           match_arc_transfer(rpc, rpc_url, normalized_hash, receipt["logs"], to_addr, cents) do
      {:ok, %{hash: normalized_hash, log_index: log_index}}
    else
      {:ok, %{payer: _other}} -> {:error, :wrong_sender}
      {:error, reason} -> {:error, reason}
      _ -> {:error, :transfer_not_found}
    end
  end

  defp match_arc_transfer(rpc, rpc_url, tx_hash, logs, treasury, cents) do
    min_atomic = price_atomic_int(cents)

    case find_erc20_transfer(logs, @arc_asset, treasury, min_atomic) do
      {:ok, %{payer: payer, log_index: log_index, amount_atomic: amount, memo: memo}} ->
        {:ok,
         %{
           payer: payer,
           log_index: log_index,
           amount_atomic: amount,
           memo: memo,
           transfer_kind: :erc20
         }}

      {:error, :transfer_not_found} ->
        verify_arc_native_transfer(rpc, rpc_url, tx_hash, treasury, cents)
    end
  end

  defp verify_arc_native_transfer(rpc, rpc_url, tx_hash, treasury, cents) do
    min_wei = arc_native_wei(cents)
    atomic_int = price_atomic_int(cents)

    case rpc.call(rpc_url, "eth_getTransactionByHash", [tx_hash]) do
      {:ok, %{} = tx} ->
        with hash when is_binary(hash) <- tx["hash"],
             true <- String.downcase(hash) == tx_hash,
             {:ok, to} <- Address.normalize(tx["to"]),
             true <- to == treasury,
             {:ok, from} <- Address.normalize(tx["from"]),
             true <- from != @zero_address and from != treasury,
             {:ok, value_wei} <- parse_hex_quantity(tx["value"]),
             true <- value_wei >= min_wei do
          {:ok,
           %{
             payer: from,
             log_index: 0,
             amount_atomic: atomic_int,
             memo: normalize_memo(tx["input"]),
             transfer_kind: :native
           }}
        else
          _ -> {:error, :transfer_not_found}
        end

      {:ok, nil} ->
        {:error, :transfer_not_found}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # --- Payment-Receipt encoding ---

  @spec encode_payment_receipt(map()) :: String.t()
  def encode_payment_receipt(%{method: "stripe", reference: reference} = attrs)
      when is_binary(reference) and reference != "" do
    timestamp = receipt_timestamp(attrs)
    amount = Map.get(attrs, :amount) || Integer.to_string(price_cents())

    payload =
      %{
        "status" => "success",
        "method" => "stripe",
        "reference" => reference,
        "timestamp" => timestamp,
        "network" => "stripe",
        "currency" => "usd",
        "amount" => amount
      }
      |> maybe_put("challengeId", Map.get(attrs, :challenge_id))
      |> maybe_put("externalId", Map.get(attrs, :external_id))

    payload |> Jason.encode!() |> Base.url_encode64(padding: false)
  end

  def encode_payment_receipt(
        %{
          method: method,
          tx_hash: tx_hash,
          network: network,
          asset: asset,
          payer: payer
        } = attrs
      ) do
    timestamp = receipt_timestamp(attrs)
    amount = Map.get(attrs, :amount) || price_atomic()

    payload =
      %{
        "status" => "success",
        "method" => method,
        "reference" => String.downcase(tx_hash),
        "timestamp" => timestamp,
        "network" => network,
        "asset" => asset,
        "amount" => amount,
        "payer" => String.downcase(payer)
      }
      |> maybe_put("challengeId", Map.get(attrs, :challenge_id))

    payload |> Jason.encode!() |> Base.url_encode64(padding: false)
  end

  defp receipt_timestamp(attrs) do
    case Map.get(attrs, :timestamp) do
      %DateTime{} = dt -> dt |> DateTime.truncate(:second) |> DateTime.to_iso8601()
      iso when is_binary(iso) -> iso
      _ -> DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    end
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  # --- Low-level RPC & ABI helpers ---

  defp verify_chain_id(rpc, rpc_url, expected_chain_id) do
    case rpc.call(rpc_url, "eth_chainId", []) do
      {:ok, raw_chain_id} ->
        case parse_hex_quantity(raw_chain_id) do
          {:ok, ^expected_chain_id} -> :ok
          {:ok, _other} -> {:error, :wrong_chain_id}
          :error -> {:error, :invalid_rpc_response}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp send_raw_transaction(rpc, rpc_url, raw_tx) do
    case rpc.call(rpc_url, "eth_sendRawTransaction", [raw_tx]) do
      {:ok, tx_hash} ->
        case normalize_tx_hash(tx_hash) do
          {:ok, normalized} -> {:ok, normalized}
          {:error, _} -> {:error, :invalid_rpc_response}
        end

      {:error, {:rpc_error, %{"message" => msg}}} = err when is_binary(msg) ->
        lower = String.downcase(msg)

        if String.contains?(lower, ["already known", "known transaction"]) do
          derive_raw_tx_hash(raw_tx, err)
        else
          err
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc "Derives the keccak256 transaction hash from a 0x-prefixed signed raw EVM transaction."
  @spec raw_tx_hash(String.t()) :: String.t() | nil
  def raw_tx_hash(raw_tx) when is_binary(raw_tx) do
    case derive_raw_tx_hash(raw_tx, :error) do
      {:ok, tx_hash} -> tx_hash
      _ -> nil
    end
  end

  def raw_tx_hash(_), do: nil

  defp derive_raw_tx_hash("0x" <> hex, fallback_err) do
    with true <- Code.ensure_loaded?(ExKeccak),
         {:ok, bytes} <- Base.decode16(hex, case: :mixed) do
      {:ok, "0x" <> Base.encode16(ExKeccak.hash_256(bytes), case: :lower)}
    else
      _ -> fallback_err
    end
  end

  defp derive_raw_tx_hash(_raw_tx, fallback_err), do: fallback_err

  defp poll_receipt(rpc, rpc_url, tx_hash, attempts, interval_ms) when attempts >= 1 do
    case rpc.call(rpc_url, "eth_getTransactionReceipt", [tx_hash]) do
      {:ok, %{} = receipt} ->
        {:ok, receipt}

      {:ok, nil} when attempts > 1 ->
        if interval_ms > 0, do: Process.sleep(interval_ms)
        poll_receipt(rpc, rpc_url, tx_hash, attempts - 1, interval_ms)

      {:ok, nil} ->
        {:error, :receipt_timeout}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp fetch_receipt(rpc, rpc_url, tx_hash) do
    case rpc.call(rpc_url, "eth_getTransactionReceipt", [tx_hash]) do
      {:ok, %{} = receipt} -> {:ok, receipt}
      {:ok, nil} -> {:error, :tx_not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  defp verify_receipt_status(%{"status" => "0x1"} = receipt, expected_hash) do
    with tx_hash when is_binary(tx_hash) <- receipt["transactionHash"],
         true <- String.downcase(tx_hash) == expected_hash,
         {:ok, _block_num} <- parse_hex_quantity(receipt["blockNumber"]) do
      :ok
    else
      _ -> {:error, :invalid_receipt}
    end
  end

  defp verify_receipt_status(%{"status" => "0x0"}, _expected_hash), do: {:error, :tx_reverted}
  defp verify_receipt_status(_, _expected_hash), do: {:error, :invalid_receipt}

  defp verify_block_recency(rpc, rpc_url, block_number_hex, now) do
    case rpc.call(rpc_url, "eth_getBlockByNumber", [block_number_hex, false]) do
      {:ok, %{"timestamp" => ts_hex}} -> check_block_timestamp(ts_hex, now)
      {:ok, _other} -> {:error, :invalid_block_timestamp}
      {:error, reason} -> {:error, reason}
    end
  end

  defp check_block_timestamp(ts_hex, now) do
    case parse_hex_quantity(ts_hex) do
      {:ok, block_ts} when now - block_ts > @max_block_age_seconds ->
        {:error, :block_too_old}

      {:ok, block_ts} when block_ts > now + @max_future_skew_seconds ->
        {:error, :invalid_block_timestamp}

      {:ok, _block_ts} ->
        :ok

      :error ->
        {:error, :invalid_block_timestamp}
    end
  end

  defp find_erc20_transfer(logs, token_address, treasury, min_amount) when is_list(logs) do
    expected_token = String.downcase(token_address)

    # Prefer TransferWithMemo when both Transfer and TransferWithMemo appear in
    # the same TIP-20 receipt so on-chain memo binding is preserved.
    find_matching_transfer_log(logs, expected_token, treasury, min_amount, :with_memo) ||
      find_matching_transfer_log(logs, expected_token, treasury, min_amount, :plain) ||
      {:error, :transfer_not_found}
  end

  defp find_erc20_transfer(_, _, _, _), do: {:error, :transfer_not_found}

  defp find_matching_transfer_log(logs, expected_token, treasury, min_amount, :with_memo) do
    Enum.find_value(logs, fn log ->
      with %{
             "address" => addr,
             "topics" => [topic0, topic_from, topic_to, topic_memo],
             "data" => data
           } <-
             log,
           true <- is_binary(addr) and String.downcase(addr) == expected_token,
           true <- is_binary(topic0) and String.downcase(topic0) == @transfer_with_memo_topic,
           {:ok, from} <- decode_topic_address(topic_from),
           {:ok, to} <- decode_topic_address(topic_to),
           memo when is_binary(memo) <- normalize_memo(topic_memo),
           true <- to == treasury,
           true <- from != @zero_address and from != treasury,
           {:ok, value} <- parse_hex_quantity(data),
           true <- value >= min_amount,
           {:ok, log_index} <- parse_hex_quantity(log["logIndex"]) do
        {:ok, %{payer: from, log_index: log_index, amount_atomic: value, memo: memo}}
      else
        _ -> nil
      end
    end)
  end

  defp find_matching_transfer_log(logs, expected_token, treasury, min_amount, :plain) do
    Enum.find_value(logs, fn log ->
      with %{"address" => addr, "topics" => [topic0, topic_from, topic_to], "data" => data} <-
             log,
           true <- is_binary(addr) and String.downcase(addr) == expected_token,
           true <- is_binary(topic0) and String.downcase(topic0) == @transfer_topic,
           {:ok, from} <- decode_topic_address(topic_from),
           {:ok, to} <- decode_topic_address(topic_to),
           true <- to == treasury,
           true <- from != @zero_address and from != treasury,
           {:ok, value} <- parse_hex_quantity(data),
           true <- value >= min_amount,
           {:ok, log_index} <- parse_hex_quantity(log["logIndex"]) do
        {:ok, %{payer: from, log_index: log_index, amount_atomic: value, memo: nil}}
      else
        _ -> nil
      end
    end)
  end

  defp maybe_put_memo(details, memo) when is_binary(memo), do: Map.put(details, "memo", memo)
  defp maybe_put_memo(details, _nil), do: details

  defp maybe_put_stripe_metadata(details, sha) when is_binary(sha),
    do: Map.put(details, "metadata", %{"material_sha256" => sha})

  defp maybe_put_stripe_metadata(details, _nil), do: details

  defp normalize_sha256(val) when is_binary(val) do
    trimmed = String.downcase(String.trim(val))
    if Regex.match?(@sha256_pattern, trimmed), do: trimmed, else: nil
  end

  defp normalize_sha256(_), do: nil

  defp maybe_put_tempo_supported_modes(details, memo) when is_binary(memo) do
    if SkillsX402Promo.tempo_pull_only?(),
      do: Map.put(details, "supportedModes", ["pull"]),
      else: details
  end

  defp maybe_put_tempo_supported_modes(details, _nil), do: details

  defp normalize_memo(value) when is_binary(value) do
    trimmed = String.downcase(String.trim(value))
    if Regex.match?(@memo_pattern, trimmed), do: trimmed, else: nil
  end

  defp normalize_memo(_), do: nil

  defp decode_topic_address(topic) when is_binary(topic) do
    case Regex.run(@topic_addr_pattern, topic) do
      [_, addr_hex] -> Address.normalize("0x" <> addr_hex)
      _ -> :error
    end
  end

  defp decode_topic_address(_), do: :error

  defp parse_hex_quantity("0x" <> hex) when byte_size(hex) in 1..64 do
    case Integer.parse(hex, 16) do
      {n, ""} when n >= 0 -> {:ok, n}
      _ -> :error
    end
  end

  defp parse_hex_quantity(_), do: :error

  @spec valid_tx_hash?(term()) :: boolean()
  def valid_tx_hash?(hash) when is_binary(hash), do: Regex.match?(@tx_hash_pattern, hash)
  def valid_tx_hash?(_), do: false

  defp normalize_tx_hash(hash) when is_binary(hash) do
    trimmed = String.trim(hash)

    if valid_tx_hash?(trimmed),
      do: {:ok, String.downcase(trimmed)},
      else: {:error, :invalid_tx_hash}
  end

  defp normalize_tx_hash(_), do: {:error, :invalid_tx_hash}

  defp valid_raw_tx?(raw_tx)
       when is_binary(raw_tx) and byte_size(raw_tx) in 4..@max_raw_tx_hex_bytes do
    Regex.match?(@raw_tx_pattern, raw_tx)
  end

  defp valid_raw_tx?(_), do: false

  defp decode_b64_json(raw) when is_binary(raw) do
    with {:ok, bytes} <- decode_b64_any(raw),
         {:ok, decoded} when is_map(decoded) <- Jason.decode(bytes) do
      {:ok, decoded}
    else
      _ -> {:error, "Invalid base64url JSON payload."}
    end
  end

  defp decode_b64_json(_), do: {:error, "Invalid base64url JSON payload."}

  defp decode_b64_any(raw) do
    case Base.url_decode64(raw, padding: false) do
      {:ok, bytes} ->
        {:ok, bytes}

      :error ->
        case Base.url_decode64(raw) do
          {:ok, bytes} -> {:ok, bytes}
          :error -> Base.decode64(raw, ignore: :whitespace)
        end
    end
  end
end
