defmodule RegentPayments.ReceiptVerifier do
  @moduledoc """
  Independently verifies that an x402 facilitator's claimed settlement
  transaction actually succeeded on-chain (`status == "0x1"`) and emitted a
  matching ERC-20 `Transfer(address indexed from, address indexed to, uint256 value)`
  event log from the expected USDC contract for at least `amount_atomic`.

  Production defaults to `RegentPayments.ReceiptVerifier.Rpc`. Tests can inject
  a stub module implementing this behaviour via:

      config :regent_payments, :receipt_verifier, MyVerifierStub
  """

  alias RegentPayments.USDC

  # keccak256("Transfer(address,address,uint256)")
  @transfer_topic "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
  @tx_hash_pattern ~r/\A0x[0-9a-fA-F]{64}\z/
  @address_pattern ~r/\A0x[0-9a-fA-F]{40}\z/
  @topic_address_pattern ~r/\A0x0{24}([0-9a-fA-F]{40})\z/

  @known_assets %{
    "eip155:8453" => String.downcase(USDC.asset()),
    "eip155:5042" => "0x3600000000000000000000000000000000000000"
  }

  @type verification_request :: %{
          required(:tx_hash) => term(),
          required(:network) => String.t(),
          required(:asset) => String.t(),
          required(:payer) => String.t(),
          required(:pay_to) => String.t(),
          required(:amount_atomic) => pos_integer(),
          optional(:rpc_url) => String.t() | nil,
          optional(:rpc_client) => module() | (String.t(), String.t(), list() -> term()),
          optional(:poll_attempts) => pos_integer(),
          optional(:poll_interval_ms) => non_neg_integer()
        }

  @callback verify_transfer(verification_request()) :: :ok | {:error, term()}

  @doc "Delegates to the configured receipt verifier (defaults to live JSON-RPC)."
  @spec verify_transfer(verification_request()) :: :ok | {:error, term()}
  def verify_transfer(request) when is_map(request) do
    verifier =
      Application.get_env(:regent_payments, :receipt_verifier, RegentPayments.ReceiptVerifier.Rpc)

    verifier.verify_transfer(request)
  end

  @doc """
  Validates and normalizes a transaction hash to lowercase `0x` + 64 hex chars.
  """
  @spec normalize_tx_hash(term()) :: {:ok, String.t()} | {:error, :invalid_transaction_hash}
  def normalize_tx_hash(hash) when is_binary(hash) do
    trimmed = String.trim(hash)

    if Regex.match?(@tx_hash_pattern, trimmed),
      do: {:ok, String.downcase(trimmed)},
      else: {:error, :invalid_transaction_hash}
  end

  def normalize_tx_hash(_), do: {:error, :invalid_transaction_hash}

  @doc "Whether `hash` is a valid 0x-prefixed 32-byte hex transaction hash."
  @spec valid_tx_hash?(term()) :: boolean()
  def valid_tx_hash?(hash), do: match?({:ok, _}, normalize_tx_hash(hash))

  @doc "The canonical USDC contract address (lowercase) for a supported CAIP-2 network."
  @spec expected_asset(String.t()) :: {:ok, String.t()} | {:error, :unsupported_network}
  def expected_asset(network) when is_binary(network) do
    case Map.fetch(@known_assets, network) do
      {:ok, asset} -> {:ok, asset}
      :error -> {:error, :unsupported_network}
    end
  end

  def expected_asset(_), do: {:error, :unsupported_network}

  @doc """
  Verifies a decoded JSON-RPC `eth_getTransactionReceipt` map against the
  expected settlement parameters.
  """
  @spec verify_receipt(map(), verification_request()) :: :ok | {:error, atom()}
  def verify_receipt(receipt, request) when is_map(receipt) and is_map(request) do
    with {:ok, tx_hash} <- normalize_tx_hash(request[:tx_hash]),
         {:ok, expected_contract} <- expected_asset(request[:network]),
         {:ok, asset} <- normalize_address(request[:asset]),
         true <- asset == expected_contract || {:error, :asset_mismatch},
         {:ok, payer} <- normalize_address(request[:payer]),
         {:ok, pay_to} <- normalize_address(request[:pay_to]),
         amount when is_integer(amount) and amount > 0 <-
           request[:amount_atomic] || {:error, :invalid_amount},
         :ok <- verify_status(receipt, tx_hash),
         :ok <- verify_transfer_log(receipt["logs"], expected_contract, payer, pay_to, amount) do
      :ok
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :invalid_request}
    end
  end

  def verify_receipt(_, _), do: {:error, :invalid_receipt}

  defp verify_status(%{"status" => "0x1"} = receipt, expected_tx_hash) do
    case receipt["transactionHash"] do
      nil ->
        :ok

      hash when is_binary(hash) ->
        if String.downcase(hash) == expected_tx_hash,
          do: :ok,
          else: {:error, :transaction_hash_mismatch}

      _ ->
        {:error, :invalid_receipt}
    end
  end

  defp verify_status(%{"status" => "0x0"}, _expected_tx_hash), do: {:error, :transaction_reverted}
  defp verify_status(_, _expected_tx_hash), do: {:error, :invalid_receipt}

  defp verify_transfer_log(logs, expected_contract, expected_payer, expected_pay_to, min_amount)
       when is_list(logs) do
    matched? =
      Enum.any?(logs, fn log ->
        matching_transfer_log?(
          log,
          expected_contract,
          expected_payer,
          expected_pay_to,
          min_amount
        )
      end)

    if matched?, do: :ok, else: {:error, :transfer_mismatch}
  end

  defp verify_transfer_log(_, _, _, _, _), do: {:error, :transfer_mismatch}

  defp matching_transfer_log?(
         %{"address" => addr, "topics" => [topic0, topic_from, topic_to], "data" => data} = log,
         expected_contract,
         expected_payer,
         expected_pay_to,
         min_amount
       ) do
    with false <- Map.get(log, "removed") == true,
         true <- is_binary(addr) and String.downcase(addr) == expected_contract,
         true <- is_binary(topic0) and String.downcase(topic0) == @transfer_topic,
         {:ok, from} <- decode_topic_address(topic_from),
         {:ok, to} <- decode_topic_address(topic_to),
         true <- from == expected_payer and to == expected_pay_to,
         {:ok, value} <- parse_hex_uint(data),
         true <- value >= min_amount do
      true
    else
      _ -> false
    end
  end

  defp matching_transfer_log?(_, _, _, _, _), do: false

  defp normalize_address(addr) when is_binary(addr) do
    trimmed = String.trim(addr)

    if Regex.match?(@address_pattern, trimmed),
      do: {:ok, String.downcase(trimmed)},
      else: {:error, :invalid_address}
  end

  defp normalize_address(_), do: {:error, :invalid_address}

  defp decode_topic_address(topic) when is_binary(topic) do
    case Regex.run(@topic_address_pattern, topic) do
      [_, hex] -> {:ok, "0x" <> String.downcase(hex)}
      _ -> :error
    end
  end

  defp decode_topic_address(_), do: :error

  defp parse_hex_uint("0x" <> hex) when byte_size(hex) in 1..64 do
    case Integer.parse(hex, 16) do
      {n, ""} when n >= 0 -> {:ok, n}
      _ -> :error
    end
  end

  defp parse_hex_uint(_), do: :error
end

defmodule RegentPayments.ReceiptVerifier.Rpc do
  @moduledoc """
  Default JSON-RPC implementation of `RegentPayments.ReceiptVerifier`.

  Fetches `eth_getTransactionReceipt` from the chain's RPC endpoint (polling
  briefly in case the facilitator broadcasted moments before the RPC indexed
  the block) and verifies status `0x1` plus a matching USDC `Transfer` log.
  """

  @behaviour RegentPayments.ReceiptVerifier

  alias RegentPayments.ReceiptVerifier

  @default_base_rpc_url "https://mainnet.base.org"
  @default_arc_rpc_url "https://rpc.mainnet.arc.io"
  @default_poll_attempts 3
  @default_poll_interval_ms 1_000
  @receive_timeout_ms 8_000

  @impl true
  def verify_transfer(request) when is_map(request) do
    with {:ok, tx_hash} <- ReceiptVerifier.normalize_tx_hash(request[:tx_hash]),
         {:ok, _asset} <- ReceiptVerifier.expected_asset(request[:network]),
         {:ok, rpc_url} <- resolve_rpc_url(request[:network], request[:rpc_url]),
         {:ok, receipt} <- fetch_receipt_with_poll(rpc_url, tx_hash, request) do
      ReceiptVerifier.verify_receipt(receipt, Map.put(request, :tx_hash, tx_hash))
    end
  end

  defp resolve_rpc_url(_network, url) when is_binary(url) do
    if valid_http_url?(url), do: {:ok, url}, else: {:error, :rpc_not_configured}
  end

  defp resolve_rpc_url("eip155:8453", _nil) do
    url =
      Application.get_env(:regent_payments, :base_rpc_url) ||
        get_in(Application.get_env(:regent_payments, :payment_chain, %{}), [:rpc_url]) ||
        @default_base_rpc_url

    if valid_http_url?(url), do: {:ok, url}, else: {:error, :rpc_not_configured}
  end

  defp resolve_rpc_url("eip155:5042", _nil) do
    url = Application.get_env(:regent_payments, :arc_rpc_url) || @default_arc_rpc_url
    if valid_http_url?(url), do: {:ok, url}, else: {:error, :rpc_not_configured}
  end

  defp resolve_rpc_url(_, _), do: {:error, :unsupported_network}

  defp valid_http_url?(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: scheme, host: host}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        true

      _ ->
        false
    end
  end

  defp valid_http_url?(_), do: false

  defp fetch_receipt_with_poll(rpc_url, tx_hash, request) do
    attempts =
      Map.get(
        request,
        :poll_attempts,
        Application.get_env(:regent_payments, :receipt_poll_attempts, @default_poll_attempts)
      )

    interval_ms =
      Map.get(
        request,
        :poll_interval_ms,
        Application.get_env(
          :regent_payments,
          :receipt_poll_interval_ms,
          @default_poll_interval_ms
        )
      )

    rpc_client = Map.get(request, :rpc_client)
    poll(rpc_url, tx_hash, max(attempts, 1), max(interval_ms, 0), rpc_client)
  end

  defp poll(rpc_url, tx_hash, attempts, interval_ms, rpc_client) do
    case call_rpc(rpc_client, rpc_url, "eth_getTransactionReceipt", [tx_hash]) do
      {:ok, %{} = receipt} ->
        {:ok, receipt}

      {:ok, nil} when attempts > 1 ->
        if interval_ms > 0, do: Process.sleep(interval_ms)
        poll(rpc_url, tx_hash, attempts - 1, interval_ms, rpc_client)

      {:ok, nil} ->
        {:error, :receipt_not_found}

      {:error, reason} ->
        {:error, reason}

      _ ->
        {:error, :rpc_unavailable}
    end
  end

  defp call_rpc(fun, url, method, params) when is_function(fun, 3), do: fun.(url, method, params)

  defp call_rpc(mod, url, method, params) when is_atom(mod) and not is_nil(mod),
    do: mod.call(url, method, params)

  defp call_rpc(nil, url, method, params) do
    case Req.post(url,
           json: %{jsonrpc: "2.0", id: 1, method: method, params: params},
           receive_timeout: @receive_timeout_ms,
           retry: false
         ) do
      {:ok, %Req.Response{status: 200, body: %{"result" => result}}} ->
        {:ok, result}

      {:ok, %Req.Response{status: 200, body: %{"error" => _error}}} ->
        {:error, :rpc_unavailable}

      _ ->
        {:error, :rpc_unavailable}
    end
  rescue
    _ -> {:error, :rpc_unavailable}
  end
end
