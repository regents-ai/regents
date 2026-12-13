defmodule Regents.Chain.SignerPolicy do
  @moduledoc """
  Centralized fail-closed transaction and signature policy guardrails for all
  backend operational hot keys in the Regents web/Oban VM.

  Every operational EOA signing path must call `authorize!/2` (or
  `authorize_typed_data!/2` / `authorize_countersign!/2` for non-transaction
  signers) immediately before invoking a local private key. No hot key may ever
  sign an arbitrary ETH transfer, an unapproved destination contract, an
  unapproved function selector, or a transaction on an unapproved chain.
  """

  alias RegentPayments.USDC
  alias Regents.Chain.Address

  defmodule ViolationError do
    @moduledoc "Raised when a backend signing request violates its hot-key role policy."
    defexception [:role, :reason, :message]

    @impl true
    def exception(opts) do
      role = Keyword.fetch!(opts, :role)
      reason = Keyword.fetch!(opts, :reason)
      detail = Keyword.get(opts, :detail)

      message =
        case detail do
          nil -> "SignerPolicy rejected #{role}: #{inspect(reason)}"
          text -> "SignerPolicy rejected #{role} (#{inspect(reason)}): #{text}"
        end

      %__MODULE__{role: role, reason: reason, message: message}
    end
  end

  @base_chain_id 8453
  @robinhood_chain_id 4663
  @robinhood_testnet_chain_id 46_630
  @local_test_chain_ids [31_337, 31_338]
  @digest_pattern ~r/\Asha256:[0-9a-f]{64}\z/

  # 4-byte ABI function selectors (keccak256(signature)[0..3], lowercase hex).
  # credit(bytes32,address,uint96)
  @selector_credit "efca28f9"
  # release(bytes32,address)
  @selector_release "1bbdcfd3"
  # refund(bytes32)
  @selector_refund "7249fbb6"
  # pushRevenue()
  @selector_push_revenue "04edfd1f"
  # approve(address,uint256)
  @selector_erc20_approve "095ea7b3"
  # depositUSDC(uint256,bytes32,bytes32)
  @selector_deposit_usdc "7dc6bb98"
  # migrate(address)
  @selector_migrate_address "ce5494bb"
  # migrate(uint256)
  @selector_migrate_uint256 "454b0608"
  # present(uint256[])
  @selector_present "7d10accd"

  @escrow_selectors MapSet.new([
                      @selector_credit,
                      @selector_release,
                      @selector_refund,
                      @selector_push_revenue
                    ])

  @autolaunch_selectors MapSet.new([
                          @selector_migrate_address,
                          @selector_migrate_uint256
                        ])

  @presence_selectors MapSet.new([@selector_present])

  @type role ::
          :patchbay_escrow
          | :patchbay_fee_forward
          | :autolaunch_finisher
          | :keyfleet_presence_timer
          | :patchbay_offers_publisher
          | :techtree_network

  @type tx_params :: %{
          required(:chain_id) => integer(),
          required(:to) => String.t(),
          required(:data) => binary(),
          optional(:value) => integer() | nil,
          optional(:allowed_targets) => [String.t()],
          optional(:staking_contract) => String.t() | nil,
          optional(:allow_local_testnets) => boolean()
        }

  @doc """
  Validates a backend EVM transaction against `role`'s explicit policy.
  Returns `:ok` or `{:error, reason}`.
  """
  @spec authorize(role(), tx_params()) :: :ok | {:error, atom()}
  def authorize(role, tx) when is_atom(role) and is_map(tx) do
    with {:ok, spec} <- policy_spec(role, tx),
         :ok <- check_chain_id(tx[:chain_id], spec.allowed_chain_ids),
         :ok <- check_value(Map.get(tx, :value, 0), spec.max_value_wei),
         {:ok, to} <- normalize_target(tx[:to]),
         {:ok, calldata} <- decode_calldata(tx[:data]),
         {:ok, selector} <- extract_selector(calldata),
         :ok <- check_target_and_selector(to, selector, spec) do
      check_calldata_args(to, selector, calldata, spec)
    end
  end

  def authorize(_, _), do: {:error, :invalid_request}

  @doc """
  Same as `authorize/2`, raising `Regents.Chain.SignerPolicy.ViolationError` on denial.
  """
  @spec authorize!(role(), tx_params()) :: :ok
  def authorize!(role, tx) do
    case authorize(role, tx) do
      :ok ->
        :ok

      {:error, reason} ->
        raise ViolationError, role: role, reason: reason
    end
  end

  @doc """
  Validates EIP-712 typed data before signing with an operational key
  (e.g. `PATCHBAY_OFFERS_PUBLISHER_KEY`).
  """
  @spec authorize_typed_data(:patchbay_offers_publisher, map(), keyword()) ::
          :ok | {:error, atom()}
  def authorize_typed_data(:patchbay_offers_publisher, typed_data, opts \\ [])
      when is_map(typed_data) do
    settings = Application.get_env(:regents, Regents.Patchbay.Offers, [])
    allowed_chain_id = Keyword.get(opts, :chain_id, settings[:chain_id] || @base_chain_id)
    configured_market = Keyword.get(opts, :verifying_contract, settings[:market_address])

    domain = Map.get(typed_data, "domain")
    primary_type = Map.get(typed_data, "primaryType")

    with "EligibilityPermit" <- primary_type,
         %{"name" => "AgentOfferMarket", "version" => "1", "chainId" => chain_id} <- domain,
         true <- chain_id == allowed_chain_id || {:error, :disallowed_chain_id},
         {:ok, expected_market} <- normalize_target(configured_market),
         {:ok, verifying_contract} <- normalize_target(domain["verifyingContract"]),
         true <- verifying_contract == expected_market || {:error, :disallowed_target} do
      :ok
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :disallowed_typed_data}
    end
  end

  @doc """
  Same as `authorize_typed_data/3`, raising `ViolationError` on denial.
  """
  @spec authorize_typed_data!(:patchbay_offers_publisher, map(), keyword()) :: :ok
  def authorize_typed_data!(role, typed_data, opts \\ []) do
    case authorize_typed_data(role, typed_data, opts) do
      :ok -> :ok
      {:error, reason} -> raise ViolationError, role: role, reason: reason
    end
  end

  @doc """
  Validates an Ed25519 countersignature digest for `TECHTREE_NETWORK_SIGNING_KEY`.
  """
  @spec authorize_countersign(:techtree_network, term()) :: :ok | {:error, atom()}
  def authorize_countersign(:techtree_network, digest) when is_binary(digest) do
    if Regex.match?(@digest_pattern, digest), do: :ok, else: {:error, :invalid_digest}
  end

  def authorize_countersign(:techtree_network, _), do: {:error, :invalid_digest}
  def authorize_countersign(_, _), do: {:error, :unknown_role}

  @doc """
  Same as `authorize_countersign/2`, raising `ViolationError` on denial.
  """
  @spec authorize_countersign!(:techtree_network, term()) :: :ok
  def authorize_countersign!(role, digest) do
    case authorize_countersign(role, digest) do
      :ok -> :ok
      {:error, reason} -> raise ViolationError, role: role, reason: reason
    end
  end

  @doc "Computes the lowercase 8-char hex 4-byte selector for a canonical ABI signature."
  @spec selector(String.t()) :: String.t()
  def selector(signature) when is_binary(signature) do
    <<sel::binary-size(4), _::binary>> = ExKeccak.hash_256(signature)
    Base.encode16(sel, case: :lower)
  end

  # --- Per-role policies ---

  defp policy_spec(:patchbay_escrow, tx) do
    configured = Application.get_env(:regents, :escrow, [])[:contract_address]

    with {:ok, targets} <- resolve_escrow_targets(configured, Map.get(tx, :allowed_targets)) do
      {:ok,
       %{
         allowed_chain_ids: [@base_chain_id],
         max_value_wei: 0,
         rules: Enum.map(targets, &{&1, @escrow_selectors})
       }}
    end
  end

  defp policy_spec(:patchbay_fee_forward, tx) do
    configured_staking = Application.get_env(:regents, :assist, [])[:staking_contract_address]
    base_usdc = String.downcase(USDC.asset())

    with {:ok, staking} <-
           resolve_pinned_target(configured_staking, Map.get(tx, :staking_contract)) do
      {:ok,
       %{
         allowed_chain_ids: [@base_chain_id],
         max_value_wei: 0,
         approve_spender: staking,
         rules: [
           {base_usdc, MapSet.new([@selector_erc20_approve])},
           {staking, MapSet.new([@selector_deposit_usdc])}
         ]
       }}
    end
  end

  defp policy_spec(:autolaunch_finisher, tx) do
    chain_ids =
      if Map.get(tx, :allow_local_testnets, false) do
        [@base_chain_id, @robinhood_chain_id, @robinhood_testnet_chain_id | @local_test_chain_ids]
      else
        [@base_chain_id, @robinhood_chain_id, @robinhood_testnet_chain_id]
      end

    with {:ok, targets} <- normalize_target_list(Map.get(tx, :allowed_targets, [])) do
      {:ok,
       %{
         allowed_chain_ids: chain_ids,
         max_value_wei: 0,
         rules: Enum.map(targets, &{&1, @autolaunch_selectors})
       }}
    end
  end

  defp policy_spec(:keyfleet_presence_timer, tx) do
    configured_chains =
      :regents
      |> Application.get_env(:keyfleet_wallet_chains, %{@base_chain_id => %{}})
      |> Map.keys()

    allowed_chain_ids = if configured_chains == [], do: [@base_chain_id], else: configured_chains

    with {:ok, targets} <- normalize_target_list(Map.get(tx, :allowed_targets, [])) do
      {:ok,
       %{
         allowed_chain_ids: allowed_chain_ids,
         max_value_wei: 0,
         rules: Enum.map(targets, &{&1, @presence_selectors})
       }}
    end
  end

  defp policy_spec(_unknown, _tx), do: {:error, :unknown_role}

  # --- Validation helpers ---

  defp check_chain_id(chain_id, allowed) when is_integer(chain_id) do
    if chain_id in allowed, do: :ok, else: {:error, :disallowed_chain_id}
  end

  defp check_chain_id(_, _), do: {:error, :disallowed_chain_id}

  defp check_value(nil, _max), do: :ok

  defp check_value(value, max) when is_integer(value) and value >= 0 do
    if value <= max, do: :ok, else: {:error, :value_exceeds_cap}
  end

  defp check_value(_, _), do: {:error, :value_exceeds_cap}

  defp normalize_target(address) when is_binary(address) do
    case Address.normalize(address) do
      {:ok, normalized} -> {:ok, normalized}
      _ -> {:error, :invalid_target}
    end
  end

  defp normalize_target(_), do: {:error, :invalid_target}

  defp normalize_target_list(targets) when is_list(targets) and targets != [] do
    normalized =
      Enum.reduce_while(targets, [], fn addr, acc ->
        case normalize_target(addr) do
          {:ok, norm} -> {:cont, [norm | acc]}
          {:error, _} -> {:halt, :error}
        end
      end)

    case normalized do
      :error -> {:error, :unconfigured_target}
      list -> {:ok, Enum.uniq(list)}
    end
  end

  defp normalize_target_list(_), do: {:error, :unconfigured_target}

  defp resolve_escrow_targets(configured, override)
       when is_binary(configured) and configured != "" do
    case normalize_target(configured) do
      {:ok, pinned} -> match_pinned_escrow_targets(pinned, override)
      _ -> {:error, :unconfigured_target}
    end
  end

  defp resolve_escrow_targets(_unconfigured, override), do: normalize_target_list(override)

  defp match_pinned_escrow_targets(pinned, nil), do: {:ok, [pinned]}

  defp match_pinned_escrow_targets(pinned, list) when is_list(list) do
    case normalize_target_list(list) do
      {:ok, targets} ->
        if Enum.all?(targets, &(&1 == pinned)),
          do: {:ok, [pinned]},
          else: {:error, :disallowed_target}

      error ->
        error
    end
  end

  defp match_pinned_escrow_targets(_pinned, _override), do: {:error, :disallowed_target}

  defp resolve_pinned_target(configured, override)
       when is_binary(configured) and configured != "" do
    case normalize_target(configured) do
      {:ok, pinned} -> match_pinned_target(pinned, override)
      _ -> {:error, :unconfigured_target}
    end
  end

  defp resolve_pinned_target(_unconfigured, override) do
    case normalize_target(override) do
      {:ok, target} -> {:ok, target}
      {:error, _} -> {:error, :unconfigured_target}
    end
  end

  defp match_pinned_target(pinned, nil), do: {:ok, pinned}

  defp match_pinned_target(pinned, raw) do
    case normalize_target(raw) do
      {:ok, ^pinned} -> {:ok, pinned}
      _ -> {:error, :disallowed_target}
    end
  end

  defp decode_calldata("0x" <> hex) when byte_size(hex) >= 8 and rem(byte_size(hex), 2) == 0 do
    case Base.decode16(hex, case: :mixed) do
      {:ok, bytes} -> {:ok, bytes}
      :error -> {:error, :invalid_calldata}
    end
  end

  defp decode_calldata(bytes) when is_binary(bytes) and byte_size(bytes) >= 4 do
    if String.starts_with?(bytes, "0x"), do: {:error, :invalid_calldata}, else: {:ok, bytes}
  end

  defp decode_calldata(_), do: {:error, :invalid_calldata}

  defp extract_selector(<<sel::binary-size(4), _rest::binary>>) do
    {:ok, Base.encode16(sel, case: :lower)}
  end

  defp extract_selector(_), do: {:error, :invalid_calldata}

  defp check_target_and_selector(to, selector, %{rules: rules}) do
    case Enum.find(rules, fn {allowed_to, _selectors} -> allowed_to == to end) do
      nil ->
        {:error, :disallowed_target}

      {_allowed_to, allowed_selectors} ->
        if MapSet.member?(allowed_selectors, selector),
          do: :ok,
          else: {:error, :disallowed_selector}
    end
  end

  # Verify ERC-20 approve(address spender, uint256 value) targets the exact pinned
  # staking contract (allowing any appended Base Builder Code suffix after the 68-byte ABI payload).
  defp check_calldata_args(_to, @selector_erc20_approve, calldata, %{
         approve_spender: expected_spender
       }) do
    case calldata do
      <<_sel::binary-size(4), 0::96, spender_bytes::binary-size(20), _amount::binary-size(32),
        _builder_suffix::binary>> ->
        spender = "0x" <> Base.encode16(spender_bytes, case: :lower)
        if spender == expected_spender, do: :ok, else: {:error, :disallowed_spender}

      _ ->
        {:error, :invalid_calldata}
    end
  end

  defp check_calldata_args(_to, _selector, _calldata, _spec), do: :ok
end
