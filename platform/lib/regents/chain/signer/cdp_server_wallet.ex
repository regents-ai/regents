defmodule Regents.Chain.Signer.CdpServerWallet do
  @moduledoc """
  Coinbase CDP Server Wallet v2 REST API signer backend (`mode: :cdp`).

  Delegates transaction and EIP-712 typed-data signing to a TEE-backed EVM
  account managed in Coinbase Developer Platform:

    * `POST https://api.cdp.coinbase.com/platform/v2/evm/accounts/{address}/sign/transaction`
    * `POST https://api.cdp.coinbase.com/platform/v2/evm/accounts/{address}/sign/typed-data`

  Every request is authenticated with two independent short-lived JWTs:
    1. `Authorization: Bearer <api_jwt>` signed by `CDP_API_KEY_SECRET`
       (Ed25519 base64 `EdDSA` or ECDSA P-256 PEM/DER `ES256`), bound to the
       request `uris` claim.
    2. `X-Wallet-Auth: <wallet_jwt>` signed by `CDP_WALLET_SECRET` (ECDSA P-256
       PKCS#8 DER base64 / PEM `ES256`, or Ed25519 `EdDSA`), bound to `uris`,
       `jti`, and `reqHash` (lowercase hex SHA-256 of the recursively key-sorted
       canonical JSON request body).

  Fails closed on missing credentials, invalid address, non-200 HTTP status,
  transport error, or malformed response. Never logs secrets, headers, or keys.
  """

  @behaviour Regents.Chain.Signer

  alias Ethers.Transaction.Eip1559
  alias Ethers.Transaction.Signed, as: SignedTx
  alias RegentChain.Typed
  alias Regents.Chain.Address

  @default_base_url "https://api.cdp.coinbase.com"
  @jwt_ttl_seconds 120
  @default_receive_timeout 10_000
  @default_connect_timeout 5_000
  @secp256r1_oid {1, 2, 840, 10_045, 3, 1, 7}
  @eip1559_type_byte <<2>>
  @max_js_safe_int 9_007_199_254_740_991
  @secp256k1_n 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
  @secp256k1_half_n div(@secp256k1_n, 2)

  @impl true
  def address(config) do
    raw = get_opt(config, :cdp_address) || get_opt(config, :address)

    case Address.normalize(raw) do
      {:ok, normalized} -> {:ok, normalized}
      :error -> {:error, :invalid_cdp_address}
    end
  end

  @impl true
  def sign_transaction(_role, tx, config) when is_map(tx) do
    with {:ok, addr} <- address(config),
         {:ok, creds} <- validate_credentials(config),
         {:ok, unsigned_hex} <- serialize_unsigned_eip1559(tx),
         path = "/platform/v2/evm/accounts/#{addr}/sign/transaction",
         body_map = %{"transaction" => unsigned_hex},
         {:ok, response_body} <- post_signed(creds, path, body_map, config),
         {:ok, signed_tx} <- parse_signed_transaction(response_body, tx, addr) do
      {:ok, signed_tx}
    end
  end

  @impl true
  def sign_typed_data(_role, typed_data, config) when is_map(typed_data) do
    with {:ok, addr} <- address(config),
         {:ok, creds} <- validate_credentials(config),
         {:ok, _digest} <- validate_typed_data(typed_data),
         path = "/platform/v2/evm/accounts/#{addr}/sign/typed-data",
         body_map = typed_data_payload(typed_data),
         {:ok, response_body} <- post_signed(creds, path, body_map, config),
         {:ok, signature} <- parse_typed_data_signature(response_body, typed_data, addr) do
      {:ok, signature}
    end
  end

  @doc """
  Read-only connectivity and account verification against CDP Server Wallet v2:
  `GET /platform/v2/evm/accounts/{address}` using only `Authorization: Bearer <API JWT>`.

  Never signs or submits transactions and never logs secrets.
  """
  @spec account_status(keyword() | map()) ::
          {:ok,
           %{
             address: String.t(),
             name: String.t() | nil,
             policies: [String.t()],
             created_at: String.t() | nil,
             updated_at: String.t() | nil
           }}
          | {:error, term()}
  def account_status(config) do
    with {:ok, addr} <- address(config),
         {:ok, api_creds} <- validate_api_credentials(config),
         path = "/platform/v2/evm/accounts/#{addr}",
         {:ok, response_body} <- get_authed(api_creds, path, config),
         {:ok, status} <- parse_account_status(response_body, addr) do
      {:ok, status}
    end
  end

  @doc """
  Recursively sorts all map keys alphabetically and encodes `term` as compact
  canonical JSON matching Coinbase CDP's `reqHash` canonicalization.
  """
  @spec canonical_json(term()) :: String.t()
  def canonical_json(term) do
    term
    |> canonicalize()
    |> Jason.encode!()
  end

  @doc """
  Computes the lowercase hex SHA-256 `reqHash` of a canonical JSON body string
  (or map, which is canonicalized first).
  """
  @spec request_hash(String.t() | map()) :: String.t()
  def request_hash(body) when is_binary(body) do
    :crypto.hash(:sha256, body) |> Base.encode16(case: :lower)
  end

  def request_hash(body) when is_map(body), do: body |> canonical_json() |> request_hash()

  @doc """
  Builds the CDP v2 `Authorization` Bearer JWT and `X-Wallet-Auth` Wallet JWT
  headers for `method`, `host`, `path`, and canonical JSON `canonical_body`.
  """
  @spec build_auth_headers(map(), String.t(), String.t(), String.t(), String.t(), keyword()) ::
          {:ok, [{String.t(), String.t()}]} | {:error, term()}
  def build_auth_headers(creds, method, host, path, canonical_body, opts \\ []) do
    now = Keyword.get(opts, :now, System.os_time(:second))
    uri = "#{String.upcase(method)} #{host}#{path}"
    req_hash = request_hash(canonical_body)

    with {:ok, api_jwt} <- sign_api_jwt(creds, uri, now),
         {:ok, wallet_jwt} <- sign_wallet_jwt(creds, uri, req_hash, now) do
      {:ok,
       [
         {"authorization", "Bearer " <> api_jwt},
         {"x-wallet-auth", wallet_jwt},
         {"content-type", "application/json"},
         {"accept", "application/json"}
       ]}
    end
  end

  @doc """
  Serializes an unsigned EIP-1559 (type 2) transaction map into the `0x02...`
  RLP hex string expected by CDP's `sign/transaction` endpoint.
  """
  @spec serialize_unsigned_eip1559(map()) :: {:ok, String.t()} | {:error, :invalid_transaction}
  def serialize_unsigned_eip1559(%{
        chain_id: chain_id,
        nonce: nonce,
        max_priority_fee_per_gas: max_priority_fee_per_gas,
        max_fee_per_gas: max_fee_per_gas,
        gas: gas,
        to: to,
        value: value,
        data: data
      })
      when is_integer(chain_id) and chain_id > 0 and is_integer(gas) and gas > 0 and
             is_integer(nonce) and nonce >= 0 and
             is_integer(max_priority_fee_per_gas) and max_priority_fee_per_gas >= 0 and
             is_integer(max_fee_per_gas) and max_fee_per_gas >= 0 and
             is_integer(value) and value >= 0 do
    with {:ok, to_bytes} <- Address.decode(to),
         {:ok, data_bytes} <- decode_data_bytes(data) do
      rlp =
        [
          chain_id,
          nonce,
          max_priority_fee_per_gas,
          max_fee_per_gas,
          gas,
          to_bytes,
          value,
          data_bytes,
          []
        ]
        |> ExRLP.encode()

      {:ok, "0x" <> Base.encode16(@eip1559_type_byte <> rlp, case: :lower)}
    else
      _invalid -> {:error, :invalid_transaction}
    end
  end

  def serialize_unsigned_eip1559(_other), do: {:error, :invalid_transaction}

  # --- HTTP transport (fail-closed, zero secret logging) ---

  defp get_authed(api_creds, path, config) do
    base_url = normalized_base_url(config)
    uri = URI.parse(base_url)

    with true <- (is_binary(uri.host) and uri.host != "") || {:error, :invalid_base_url},
         now = System.os_time(:second),
         {:ok, api_jwt} <- sign_api_jwt(api_creds, "GET #{uri.host}#{path}", now) do
      req_opts =
        [
          headers: [
            {"authorization", "Bearer " <> api_jwt},
            {"accept", "application/json"}
          ],
          receive_timeout: @default_receive_timeout,
          connect_options: [timeout: @default_connect_timeout],
          retry: false
        ]
        |> Keyword.merge(get_opt(config, :req_options) || [])

      case RegentHttp.get(base_url <> path, req_opts) do
        {:ok, %Req.Response{status: 200, body: body}} ->
          decode_response_body(body)

        {:ok, %Req.Response{status: status}} ->
          {:error, {:cdp_http_error, status}}

        {:error, reason} ->
          {:error, {:cdp_request_failed, sanitize_transport_reason(reason)}}
      end
    end
  end

  defp post_signed(creds, path, body_map, config) do
    base_url = normalized_base_url(config)
    uri = URI.parse(base_url)

    with true <- (is_binary(uri.host) and uri.host != "") || {:error, :invalid_base_url},
         canonical_body = canonical_json(body_map),
         {:ok, headers} <- build_auth_headers(creds, "POST", uri.host, path, canonical_body) do
      req_opts =
        [
          headers: headers,
          body: canonical_body,
          receive_timeout: @default_receive_timeout,
          connect_options: [timeout: @default_connect_timeout],
          retry: false
        ]
        |> Keyword.merge(get_opt(config, :req_options) || [])

      case RegentHttp.post(base_url <> path, req_opts) do
        {:ok, %Req.Response{status: 200, body: body}} ->
          decode_response_body(body)

        {:ok, %Req.Response{status: status}} ->
          {:error, {:cdp_http_error, status}}

        {:error, reason} ->
          {:error, {:cdp_request_failed, sanitize_transport_reason(reason)}}
      end
    end
  end

  defp normalized_base_url(config) do
    (get_opt(config, :base_url) || @default_base_url)
    |> String.trim()
    |> String.trim_trailing("/")
  end

  defp decode_response_body(body) when is_map(body), do: {:ok, body}

  defp decode_response_body(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, decoded} when is_map(decoded) -> {:ok, decoded}
      _invalid -> {:error, :malformed_cdp_response}
    end
  end

  defp decode_response_body(_other), do: {:error, :malformed_cdp_response}

  defp parse_account_status(%{"address" => resp_address} = body, expected_addr)
       when is_binary(resp_address) do
    if Address.equal?(resp_address, expected_addr) do
      policies =
        case Map.get(body, "policies") do
          list when is_list(list) -> Enum.filter(list, &is_binary/1)
          _other -> []
        end

      {:ok,
       %{
         address: expected_addr,
         name: if(is_binary(body["name"]), do: body["name"]),
         policies: policies,
         created_at: if(is_binary(body["createdAt"]), do: body["createdAt"]),
         updated_at: if(is_binary(body["updatedAt"]), do: body["updatedAt"])
       }}
    else
      {:error, :cdp_address_mismatch}
    end
  end

  defp parse_account_status(_other, _expected_addr), do: {:error, :malformed_cdp_response}

  defp parse_signed_transaction(
         %{"signedTransaction" => "0x" <> hex},
         expected_tx,
         expected_addr
       )
       when byte_size(hex) >= 4 and rem(byte_size(hex), 2) == 0 do
    with {:ok, <<2, _rest::binary>> = raw_bytes} <- Base.decode16(hex, case: :mixed),
         {:ok, %SignedTx{payload: %Eip1559{} = payload} = signed} <- safe_decode_tx(raw_bytes),
         :ok <- verify_signed_payload_matches(payload, expected_tx),
         :ok <- verify_signed_tx_signature(signed, expected_addr) do
      hash = "0x" <> Base.encode16(ExKeccak.hash_256(raw_bytes), case: :lower)
      {:ok, %{raw: "0x" <> String.downcase(hex), hash: hash}}
    else
      {:error, reason}
      when reason in [:cdp_transaction_mismatch, :cdp_signer_mismatch, :high_s_signature] ->
        {:error, reason}

      _invalid ->
        {:error, :malformed_cdp_response}
    end
  end

  defp parse_signed_transaction(_other, _expected_tx, _expected_addr),
    do: {:error, :malformed_cdp_response}

  defp safe_decode_tx(raw_bytes) do
    Ethers.Transaction.decode(raw_bytes)
  rescue
    _exception -> {:error, :malformed_cdp_response}
  end

  defp verify_signed_payload_matches(%Eip1559{} = payload, expected_tx) do
    with {:ok, expected_data} <- decode_data_bytes(expected_tx.data),
         true <- payload.chain_id == expected_tx.chain_id,
         true <- payload.nonce == expected_tx.nonce,
         true <- payload.max_priority_fee_per_gas == expected_tx.max_priority_fee_per_gas,
         true <- payload.max_fee_per_gas == expected_tx.max_fee_per_gas,
         true <- payload.gas == expected_tx.gas,
         true <- payload.value == expected_tx.value,
         true <- Address.equal?(payload.to, expected_tx.to),
         true <- payload.input == expected_data do
      :ok
    else
      _mismatch -> {:error, :cdp_transaction_mismatch}
    end
  end

  defp verify_signed_tx_signature(
         %SignedTx{
           payload: payload,
           signature_r: r,
           signature_s: s,
           signature_y_parity_or_v: v
         },
         expected_addr
       )
       when is_binary(r) and is_binary(s) and v in [0, 1] do
    with {:ok, r32} <- normalize_sig_component(r),
         {:ok, s32} <- normalize_sig_component(s),
         :ok <- check_canonical_rs(r32, s32),
         digest = payload |> Ethers.Transaction.encode() |> ExKeccak.hash_256(),
         {:ok, recovered} <- recover_evm_address(digest, r32 <> s32, v) do
      if recovered == expected_addr, do: :ok, else: {:error, :cdp_signer_mismatch}
    end
  end

  defp verify_signed_tx_signature(_other, _expected_addr), do: {:error, :malformed_cdp_response}

  defp parse_typed_data_signature(%{"signature" => sig}, typed_data, expected_addr)
       when is_binary(sig) do
    with {:ok, normalized} <- Typed.signature(sig),
         "0x" <> hex = normalized,
         {:ok, <<r::binary-size(32), s::binary-size(32), _v>>} <-
           Base.decode16(hex, case: :mixed),
         :ok <- check_canonical_rs(r, s),
         {:ok, recovered} <- Typed.signer(typed_data, normalized) do
      if recovered == expected_addr,
        do: {:ok, normalized},
        else: {:error, :cdp_signer_mismatch}
    else
      {:error, :high_s_signature} -> {:error, :high_s_signature}
      _invalid -> {:error, :malformed_cdp_response}
    end
  end

  defp parse_typed_data_signature(_other, _typed_data, _expected_addr),
    do: {:error, :malformed_cdp_response}

  defp normalize_sig_component(bin) when is_binary(bin) and byte_size(bin) > 0 do
    case trim_leading_zeros(bin) do
      nil -> {:error, :malformed_cdp_response}
      trimmed when byte_size(trimmed) <= 32 -> {:ok, pad_left(trimmed, 32)}
      _too_large -> {:error, :malformed_cdp_response}
    end
  end

  defp normalize_sig_component(_other), do: {:error, :malformed_cdp_response}

  defp check_canonical_rs(<<r_int::256>>, <<s_int::256>>) do
    cond do
      r_int <= 0 or r_int >= @secp256k1_n -> {:error, :malformed_cdp_response}
      s_int <= 0 or s_int >= @secp256k1_n -> {:error, :malformed_cdp_response}
      s_int > @secp256k1_half_n -> {:error, :high_s_signature}
      true -> :ok
    end
  end

  defp recover_evm_address(digest, compact_rs, v) do
    case ExSecp256k1.recover_compact(digest, compact_rs, v) do
      {:ok, <<4, pub::binary-size(64)>>} ->
        addr_bytes = pub |> ExKeccak.hash_256() |> binary_part(12, 20)
        {:ok, Address.canonical(addr_bytes)}

      _error ->
        {:error, :malformed_cdp_response}
    end
  end

  defp validate_typed_data(typed_data) do
    case Typed.digest(typed_data) do
      {:ok, digest} -> {:ok, digest}
      :error -> {:error, :invalid_typed_data}
    end
  end

  defp typed_data_payload(typed_data) do
    %{
      "domain" => Map.fetch!(typed_data, "domain"),
      "types" => Map.fetch!(typed_data, "types"),
      "primaryType" => Map.fetch!(typed_data, "primaryType"),
      "message" => stringify_large_ints(Map.fetch!(typed_data, "message"))
    }
  end

  defp stringify_large_ints(map) when is_map(map) and not is_struct(map) do
    Map.new(map, fn {k, v} -> {k, stringify_large_ints(v)} end)
  end

  defp stringify_large_ints(list) when is_list(list), do: Enum.map(list, &stringify_large_ints/1)

  defp stringify_large_ints(n) when is_integer(n) and abs(n) > @max_js_safe_int,
    do: Integer.to_string(n)

  defp stringify_large_ints(other), do: other

  # --- Credentials & key parsing ---

  @doc false
  def validate_api_credentials(config) do
    with {:ok, api_key_id} <-
           require_non_empty(get_opt(config, :api_key_id), :missing_cdp_api_key_id),
         {:ok, api_key_secret} <-
           require_non_empty(get_opt(config, :api_key_secret), :missing_cdp_api_key_secret),
         {:ok, api_key} <- parse_signing_key(api_key_secret, :invalid_cdp_api_key_secret) do
      {:ok, %{api_key_id: api_key_id, api_key: api_key}}
    end
  end

  @doc false
  def validate_credentials(config) do
    with {:ok, %{api_key_id: api_key_id, api_key: api_key}} <- validate_api_credentials(config),
         {:ok, wallet_secret} <-
           require_non_empty(get_opt(config, :wallet_secret), :missing_cdp_wallet_secret),
         {:ok, wallet_key} <- parse_signing_key(wallet_secret, :invalid_cdp_wallet_secret) do
      {:ok,
       %{
         api_key_id: api_key_id,
         api_key: api_key,
         wallet_key: wallet_key
       }}
    end
  end

  defp require_non_empty(value, err) when is_binary(value) do
    case String.trim(value) do
      "" -> {:error, err}
      trimmed -> {:ok, trimmed}
    end
  end

  defp require_non_empty(_value, err), do: {:error, err}

  # Parses Ed25519 (base64 64-byte keypair) or ECDSA P-256 (PEM SEC1 / PEM PKCS#8 /
  # raw base64 PKCS#8 DER — the exact format Coinbase CDP Portal emits for Wallet Secrets).
  defp parse_signing_key(raw, error_tag) when is_binary(raw) do
    normalized = raw |> String.trim() |> String.replace("\\n", "\n")

    cond do
      String.starts_with?(normalized, "-----BEGIN") ->
        parse_pem_key(normalized, error_tag)

      true ->
        parse_base64_key(normalized, error_tag)
    end
  end

  defp parse_pem_key(pem, error_tag) do
    with [entry] <- :public_key.pem_decode(pem),
         decoded <- :public_key.pem_entry_decode(entry),
         {:ok, parsed} <- extract_decoded_key(decoded) do
      {:ok, parsed}
    else
      _invalid -> {:error, error_tag}
    end
  rescue
    _exception -> {:error, error_tag}
  end

  defp parse_base64_key(b64, error_tag) do
    case b64 |> String.replace(~r/\s+/, "") |> Base.decode64() do
      {:ok, <<seed::binary-size(32), _pub::binary-size(32)>>} ->
        {:ok, {:ed25519, seed}}

      {:ok, der} when byte_size(der) > 32 ->
        parse_der_key(der, error_tag)

      _invalid ->
        {:error, error_tag}
    end
  end

  defp parse_der_key(der, error_tag) do
    with {:error, _} <- decode_der_type(:PrivateKeyInfo, der),
         {:error, _} <- decode_der_type(:ECPrivateKey, der) do
      {:error, error_tag}
    end
  end

  defp decode_der_type(asn1_type, der) do
    decoded = :public_key.der_decode(asn1_type, der)
    extract_decoded_key(decoded)
  rescue
    _exception -> {:error, :der_decode_failed}
  end

  # OTP 29 returns 6-tuple :ECPrivateKey directly for both SEC1 and PKCS#8 EC keys;
  # also support 5-tuple and wrapped :PrivateKeyInfo for cross-OTP resilience.
  defp extract_decoded_key({:ECPrivateKey, _v, d, {:namedCurve, @secp256r1_oid}, _pub, _attrs}) do
    normalize_p256_scalar(d)
  end

  defp extract_decoded_key({:ECPrivateKey, _v, d, {:namedCurve, @secp256r1_oid}, _pub}) do
    normalize_p256_scalar(d)
  end

  defp extract_decoded_key({:PrivateKeyInfo, _v, _alg, inner_der, _attrs})
       when is_binary(inner_der) do
    decode_der_type(:ECPrivateKey, inner_der)
  end

  defp extract_decoded_key(
         {:ECPrivateKey, _v, seed, {:namedCurve, {1, 3, 101, 112}}, _pub, _attrs}
       )
       when is_binary(seed) and byte_size(seed) == 32 do
    {:ok, {:ed25519, seed}}
  end

  defp extract_decoded_key(_other), do: {:error, :unsupported_key}

  defp normalize_p256_scalar(d) when is_binary(d) do
    case trim_leading_zeros(d) do
      nil -> {:error, :invalid_scalar}
      trimmed when byte_size(trimmed) <= 32 -> {:ok, {:ecdsa_p256, pad_left(trimmed, 32)}}
      _too_large -> {:error, :invalid_scalar}
    end
  end

  defp normalize_p256_scalar(d) when is_integer(d) and d > 0 do
    normalize_p256_scalar(:binary.encode_unsigned(d))
  end

  defp normalize_p256_scalar(_other), do: {:error, :invalid_scalar}

  defp trim_leading_zeros(<<0, rest::binary>>), do: trim_leading_zeros(rest)
  defp trim_leading_zeros(""), do: nil
  defp trim_leading_zeros(bin), do: bin

  defp pad_left(bin, width) when byte_size(bin) < width,
    do: <<0::size((width - byte_size(bin)) * 8)>> <> bin

  defp pad_left(bin, _width), do: bin

  # --- JWT signing ---

  defp sign_api_jwt(%{api_key_id: kid, api_key: {alg_type, _} = key}, uri, now) do
    header = %{
      "alg" => jwt_alg(alg_type),
      "kid" => kid,
      "typ" => "JWT",
      "nonce" => random_hex(16)
    }

    claims = %{
      "sub" => kid,
      "iss" => "cdp",
      "uris" => [uri],
      "iat" => now,
      "nbf" => now,
      "exp" => now + @jwt_ttl_seconds
    }

    {:ok, encode_and_sign_jwt(header, claims, key)}
  end

  defp sign_wallet_jwt(%{wallet_key: {alg_type, _} = key}, uri, req_hash, now) do
    header = %{
      "alg" => jwt_alg(alg_type),
      "typ" => "JWT"
    }

    claims = %{
      "iat" => now,
      "nbf" => now,
      "exp" => now + @jwt_ttl_seconds,
      "jti" => uuid_v4(),
      "uris" => [uri],
      "reqHash" => req_hash
    }

    {:ok, encode_and_sign_jwt(header, claims, key)}
  end

  defp encode_and_sign_jwt(header, claims, key) do
    signing_input = encode_jwt_part(header) <> "." <> encode_jwt_part(claims)
    signature = sign_jwt_bytes(key, signing_input)
    signing_input <> "." <> Base.url_encode64(signature, padding: false)
  end

  defp encode_jwt_part(map) do
    map
    |> canonical_json()
    |> Base.url_encode64(padding: false)
  end

  defp sign_jwt_bytes({:ed25519, seed}, signing_input) do
    :crypto.sign(:eddsa, :none, signing_input, [seed, :ed25519])
  end

  defp sign_jwt_bytes({:ecdsa_p256, d}, signing_input) do
    der = :crypto.sign(:ecdsa, :sha256, signing_input, [d, :secp256r1])
    der_to_raw32(der)
  end

  defp der_to_raw32(
         <<48, _length, 2, r_len, r::binary-size(r_len), 2, s_len, s::binary-size(s_len)>>
       ) do
    to_raw32(r) <> to_raw32(s)
  end

  defp to_raw32(<<0, rest::binary>>) when byte_size(rest) <= 32, do: to_raw32(rest)

  defp to_raw32(bin) when byte_size(bin) < 32,
    do: <<0::size((32 - byte_size(bin)) * 8)>> <> bin

  defp to_raw32(bin) when byte_size(bin) == 32, do: bin

  defp jwt_alg(:ed25519), do: "EdDSA"
  defp jwt_alg(:ecdsa_p256), do: "ES256"

  defp random_hex(bytes), do: :crypto.strong_rand_bytes(bytes) |> Base.encode16(case: :lower)

  defp uuid_v4 do
    <<a::48, _::4, b::12, _::2, c::62>> = :crypto.strong_rand_bytes(16)
    bytes = <<a::48, 4::4, b::12, 2::2, c::62>>
    hex = Base.encode16(bytes, case: :lower)

    <<p1::binary-size(8), p2::binary-size(4), p3::binary-size(4), p4::binary-size(4),
      p5::binary-size(12)>> = hex

    "#{p1}-#{p2}-#{p3}-#{p4}-#{p5}"
  end

  # --- Canonical JSON & misc helpers ---

  defp canonicalize(map) when is_map(map) and not is_struct(map) do
    map
    |> Enum.map(fn {k, v} -> {to_string(k), canonicalize(v)} end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Jason.OrderedObject.new()
  end

  defp canonicalize(list) when is_list(list), do: Enum.map(list, &canonicalize/1)
  defp canonicalize(other), do: other

  defp decode_data_bytes("0x" <> hex) when rem(byte_size(hex), 2) == 0 do
    Base.decode16(hex, case: :mixed)
  end

  defp decode_data_bytes(bytes) when is_binary(bytes) do
    if String.starts_with?(bytes, "0x"), do: :error, else: {:ok, bytes}
  end

  defp decode_data_bytes(_other), do: :error

  defp sanitize_transport_reason(%Req.TransportError{reason: reason}), do: reason
  defp sanitize_transport_reason(reason) when is_atom(reason), do: reason
  defp sanitize_transport_reason(_other), do: :transport_error

  defp get_opt(kw, key) when is_list(kw), do: Keyword.get(kw, key)
  defp get_opt(map, key) when is_map(map), do: Map.get(map, key)
  defp get_opt(_, _), do: nil
end
