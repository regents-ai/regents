defmodule Regents.Patchbay.Offers.Publisher do
  @moduledoc """
  The publisher account that admits purchases in Patchbay's market: its
  address and signer configuration, from `Regents.Chain.Signer` (`:cdp` mode)
  or `config :regents, Regents.Patchbay.Offers` (`publisher_private_key`,
  `:local` mode). Inspecting it shows only the address and mode, so an error
  or a report that carries it never carries any secret.
  """

  alias Regents.Chain.Signer

  @derive {Inspect, only: [:address, :mode]}
  @enforce_keys [:address]
  defstruct [:address, :private_key, mode: :local, signer_opts: []]

  @type t :: %__MODULE__{
          address: String.t(),
          private_key: String.t() | nil,
          mode: :local | :cdp,
          signer_opts: keyword()
        }

  @private_key ~r/\A(?:0x)?[0-9a-fA-F]{64}\z/

  @doc "The publisher account, or `{:error, :closed}` while no valid signer is set."
  @spec signer() :: {:ok, t()} | {:error, :closed}
  def signer do
    case Signer.mode(:patchbay_offers_publisher) do
      :cdp ->
        case Signer.address(:patchbay_offers_publisher) do
          {:ok, address} -> {:ok, %__MODULE__{address: address, mode: :cdp}}
          {:error, _reason} -> {:error, :closed}
        end

      :local ->
        with key when is_binary(key) <- Regents.Patchbay.Offers.settings()[:publisher_private_key],
             key = String.trim(key),
             true <- Regex.match?(@private_key, key),
             {:ok, address} <-
               Signer.address(:patchbay_offers_publisher, mode: :local, private_key: key) do
          {:ok, %__MODULE__{address: address, private_key: key, mode: :local}}
        else
          _missing -> {:error, :closed}
        end
    end
  end

  @doc "True while buying is open: a publisher signer is configured."
  @spec open?() :: boolean()
  def open?, do: match?({:ok, _publisher}, signer())

  @doc """
  Signs an EIP-712 typed-data payload through `Regents.Chain.Signer`, enforcing
  `Regents.Chain.SignerPolicy.authorize_typed_data!/3` before invoking either
  the local or CDP Server Wallet backend.
  """
  @spec sign_typed_data(t(), map(), keyword()) :: {:ok, String.t()} | {:error, term()}
  def sign_typed_data(
        %__MODULE__{mode: mode, private_key: key, signer_opts: extra_opts},
        typed_data,
        policy_opts \\ []
      )
      when is_map(typed_data) do
    opts =
      policy_opts
      |> Keyword.merge(extra_opts)
      |> Keyword.put(:mode, mode)
      |> then(&if(mode == :local, do: Keyword.put(&1, :private_key, key), else: &1))

    Signer.sign_typed_data(:patchbay_offers_publisher, typed_data, opts)
  end

  @doc "The 65-byte signature of `digest`, as `0x` hex ending in 27 or 28 (local mode only)."
  @spec sign(t(), <<_::256>>) :: String.t()
  def sign(%__MODULE__{mode: :local, private_key: key}, <<_::256>> = digest)
      when is_binary(key) do
    {:ok, {r, s, recovery}} = ExSecp256k1.sign(digest, private_key(key))
    "0x" <> Base.encode16(r <> s <> <<recovery + 27>>, case: :lower)
  end

  defp private_key("0x" <> hex), do: Base.decode16!(hex, case: :mixed)
  defp private_key(hex), do: Base.decode16!(hex, case: :mixed)
end
