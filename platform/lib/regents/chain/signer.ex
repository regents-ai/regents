defmodule Regents.Chain.Signer do
  @moduledoc """
  Pluggable operational EVM signer behaviour and fail-closed dispatch layer.

  Supports two backends per operational role:
    * `:local` — `Regents.Chain.Signer.Local` (existing secp256k1 private key signing)
    * `:cdp` — `Regents.Chain.Signer.CdpServerWallet` (Coinbase CDP Server Wallet v2 TEE)

  Every call to `sign_transaction/3` and `sign_typed_data/3` enforces
  `Regents.Chain.SignerPolicy` FIRST before inspecting backend credentials or
  invoking either signer backend. No backend ever receives an unauthorized
  transaction or typed-data payload.
  """

  alias Regents.Chain.Signer.{CdpServerWallet, Local}
  alias Regents.Chain.SignerPolicy

  @operational_evm_roles [
    :autolaunch_finisher,
    :keyfleet_presence_timer,
    :patchbay_escrow,
    :patchbay_fee_forward,
    :patchbay_offers_publisher
  ]

  @type mode :: :local | :cdp
  @type config :: keyword() | map()

  @type role_posture :: %{
          mode: mode(),
          configured?: boolean(),
          address: String.t() | nil,
          policy_enforced?: true
        }

  @type tx_request :: %{
          required(:chain_id) => pos_integer(),
          required(:nonce) => non_neg_integer(),
          required(:max_priority_fee_per_gas) => non_neg_integer(),
          required(:max_fee_per_gas) => non_neg_integer(),
          required(:gas) => pos_integer(),
          required(:to) => String.t(),
          required(:data) => binary(),
          optional(:value) => non_neg_integer() | nil,
          optional(:allowed_targets) => [String.t()],
          optional(:staking_contract) => String.t() | nil,
          optional(:allow_local_testnets) => boolean()
        }

  @type signed_tx :: %{raw: String.t(), hash: String.t()}

  @callback address(config()) :: {:ok, String.t()} | {:error, term()}
  @callback sign_transaction(SignerPolicy.role(), map(), config()) ::
              {:ok, signed_tx()} | {:error, term()}
  @callback sign_typed_data(SignerPolicy.role(), map(), config()) ::
              {:ok, String.t()} | {:error, term()}

  @doc """
  Returns the configured signer mode (`:local` or `:cdp`) for `role`.
  Defaults cleanly to `:local` when unset.
  """
  @spec mode(SignerPolicy.role(), config() | nil) :: mode()
  def mode(role, overrides \\ nil) when is_atom(role) do
    override_mode = get_opt(overrides, :mode)

    case override_mode || get_opt(raw_role_config(role), :mode) do
      :cdp -> :cdp
      "cdp" -> :cdp
      _other -> :local
    end
  end

  @doc """
  Returns the backend module implementing `Regents.Chain.Signer` for `mode_or_config`.
  """
  @spec backend(mode() | config()) :: module()
  def backend(:cdp), do: CdpServerWallet
  def backend(:local), do: Local

  def backend(config) when is_list(config) or is_map(config) do
    case get_opt(config, :backend) do
      mod when is_atom(mod) and not is_nil(mod) ->
        mod

      _none ->
        case get_opt(config, :mode) do
          :cdp -> CdpServerWallet
          "cdp" -> CdpServerWallet
          _other -> Local
        end
    end
  end

  @doc """
  Resolves the effective runtime configuration for `role`, merging shared CDP
  credentials (when in `:cdp` mode), per-role config from
  `Application.get_env(:regents, Regents.Chain.Signer, [])`, and caller `overrides`.
  """
  @spec role_config(SignerPolicy.role(), config()) :: keyword()
  def role_config(role, overrides \\ []) when is_atom(role) do
    overrides_kw = to_keyword(overrides)
    role_kw = raw_role_config(role)
    effective_mode = mode(role, overrides_kw)

    base =
      if effective_mode == :cdp do
        global_cdp_config()
      else
        local_default_config(role)
      end

    base
    |> Keyword.merge(role_kw)
    |> Keyword.merge(overrides_kw)
    |> Keyword.put(:mode, effective_mode)
  end

  @doc """
  Returns the ordered list of all operational EVM signer roles managed by
  `Regents.Chain.Signer`.
  """
  @spec operational_roles() :: [SignerPolicy.role()]
  def operational_roles, do: @operational_evm_roles

  @doc """
  Returns a strictly public, zero-secret security posture map across all
  operational EVM signer roles.

  Each role entry contains only:
    * `:mode` — `:local` or `:cdp`
    * `:configured?` — whether valid credentials/keys and a valid address are present
    * `:address` — public lowercase `0x` EVM address or `nil`
    * `:policy_enforced?` — always `true`

  Never returns private keys, API secrets, wallet secrets, or tokens.
  """
  @spec posture() :: %{SignerPolicy.role() => role_posture()}
  def posture do
    Map.new(@operational_evm_roles, fn role ->
      {role, role_posture(role)}
    end)
  end

  @doc """
  Returns the public, zero-secret posture map for a single operational EVM role.
  """
  @spec role_posture(SignerPolicy.role()) :: role_posture()
  def role_posture(role) when role in @operational_evm_roles do
    config = role_config(role)
    role_mode = Keyword.fetch!(config, :mode)

    case role_mode do
      :cdp ->
        {address, addr_ok?} =
          case CdpServerWallet.address(config) do
            {:ok, addr} -> {addr, true}
            {:error, _reason} -> {nil, false}
          end

        creds_ok? = match?({:ok, _creds}, CdpServerWallet.validate_credentials(config))

        %{
          mode: :cdp,
          configured?: addr_ok? and creds_ok?,
          address: address,
          policy_enforced?: true
        }

      :local ->
        case Local.address(config) do
          {:ok, addr} ->
            %{mode: :local, configured?: true, address: addr, policy_enforced?: true}

          {:error, _reason} ->
            %{mode: :local, configured?: false, address: nil, policy_enforced?: true}
        end
    end
  end

  @doc """
  Returns the lowercase `0x`-prefixed EVM address for `role` using its configured
  signer backend (or explicit `overrides`).
  """
  @spec address(SignerPolicy.role(), config()) :: {:ok, String.t()} | {:error, term()}
  def address(role, overrides \\ []) when is_atom(role) do
    config = role_config(role, overrides)
    backend(config).address(config)
  end

  @doc """
  Authorizes `tx` against `Regents.Chain.SignerPolicy.authorize!/2` for `role`
  and then signs it with the configured backend (`:local` or `:cdp`).

  Raises `Regents.Chain.SignerPolicy.ViolationError` immediately on policy
  denial, BEFORE touching credentials or making any network call.
  """
  @spec sign_transaction(SignerPolicy.role(), map(), config()) ::
          {:ok, signed_tx()} | {:error, term()}
  def sign_transaction(role, tx, overrides \\ []) when is_atom(role) and is_map(tx) do
    SignerPolicy.authorize!(role, policy_tx_params(tx, overrides))
    config = role_config(role, overrides)
    backend(config).sign_transaction(role, normalize_tx_fields(tx), config)
  end

  @doc """
  Authorizes `typed_data` against `Regents.Chain.SignerPolicy.authorize_typed_data!/3`
  for `role` and then signs it with the configured backend (`:local` or `:cdp`).

  Raises `Regents.Chain.SignerPolicy.ViolationError` immediately on policy
  denial, BEFORE touching credentials or making any network call.
  """
  @spec sign_typed_data(SignerPolicy.role(), map(), config()) ::
          {:ok, String.t()} | {:error, term()}
  def sign_typed_data(role, typed_data, overrides \\ [])
      when is_atom(role) and is_map(typed_data) do
    policy_opts =
      overrides
      |> to_keyword()
      |> Keyword.take([:chain_id, :verifying_contract])

    SignerPolicy.authorize_typed_data!(role, typed_data, policy_opts)
    config = role_config(role, overrides)
    backend(config).sign_typed_data(role, typed_data, config)
  end

  # --- Internal helpers ---

  defp global_cdp_config do
    :regents
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:cdp, [])
    |> to_keyword()
  end

  defp local_default_config(:autolaunch_finisher) do
    maybe_private_key_opt(Application.get_env(:regents, :auction_finisher_key))
  end

  defp local_default_config(:keyfleet_presence_timer) do
    key =
      :regents
      |> Application.get_env(:"Elixir.Regents.Keyfleet.Keys.PresenceTimer", [])
      |> get_opt(:key)

    maybe_private_key_opt(key)
  end

  defp local_default_config(role) when role in [:patchbay_escrow, :patchbay_fee_forward] do
    key =
      :regents
      |> Application.get_env(:escrow, [])
      |> get_opt(:operator_private_key)

    maybe_private_key_opt(key)
  end

  defp local_default_config(:patchbay_offers_publisher) do
    key =
      :regents
      |> Application.get_env(:"Elixir.Regents.Patchbay.Offers", [])
      |> get_opt(:publisher_private_key)

    maybe_private_key_opt(key)
  end

  defp local_default_config(_role), do: []

  defp maybe_private_key_opt(key) when is_binary(key) and key != "", do: [private_key: key]
  defp maybe_private_key_opt(_unset), do: []

  defp raw_role_config(role) do
    roles =
      :regents
      |> Application.get_env(__MODULE__, [])
      |> Keyword.get(:roles, %{})

    role_entry =
      case fetch_role_entry(roles, role) do
        nil when role == :patchbay_fee_forward ->
          # Fee forwarding shares the Patchbay operator wallet with :patchbay_escrow
          # unless an explicit :patchbay_fee_forward override is configured.
          fetch_role_entry(roles, :patchbay_escrow)

        entry ->
          entry
      end

    to_keyword(role_entry || [])
  end

  defp fetch_role_entry(roles, role) when is_map(roles), do: Map.get(roles, role)
  defp fetch_role_entry(roles, role) when is_list(roles), do: Keyword.get(roles, role)
  defp fetch_role_entry(_roles, _role), do: nil

  defp policy_tx_params(tx, overrides) do
    policy_overrides = get_opt(overrides, :policy) || %{}

    base = %{
      chain_id: Map.get(tx, :chain_id),
      to: Map.get(tx, :to),
      data: Map.get(tx, :data),
      value: Map.get(tx, :value, 0)
    }

    extra_from_tx =
      Map.take(tx, [:allowed_targets, :staking_contract, :allow_local_testnets])

    extra_from_opts =
      policy_overrides
      |> Enum.into(%{})
      |> Map.take([:allowed_targets, :staking_contract, :allow_local_testnets])

    base
    |> Map.merge(extra_from_tx)
    |> Map.merge(extra_from_opts)
  end

  defp normalize_tx_fields(tx) do
    %{
      chain_id: Map.get(tx, :chain_id),
      nonce: Map.get(tx, :nonce),
      max_priority_fee_per_gas:
        Map.get(tx, :max_priority_fee_per_gas) || Map.get(tx, :max_priority_fee),
      max_fee_per_gas: Map.get(tx, :max_fee_per_gas) || Map.get(tx, :max_fee),
      gas: Map.get(tx, :gas) || Map.get(tx, :gas_limit),
      to: Map.get(tx, :to),
      value: Map.get(tx, :value) || 0,
      data: encode_hex_data(Map.get(tx, :data))
    }
  end

  defp encode_hex_data("0x" <> _ = hex), do: hex

  defp encode_hex_data(bytes) when is_binary(bytes),
    do: "0x" <> Base.encode16(bytes, case: :lower)

  defp encode_hex_data(other), do: other

  defp to_keyword(nil), do: []
  defp to_keyword(kw) when is_list(kw), do: kw
  defp to_keyword(map) when is_map(map), do: Map.to_list(map)

  defp get_opt(nil, _key), do: nil
  defp get_opt(kw, key) when is_list(kw), do: Keyword.get(kw, key)
  defp get_opt(map, key) when is_map(map), do: Map.get(map, key)
end
