defmodule Regents.Patchbay.Escrow.Signer do
  @moduledoc """
  The operator account that signs Patchbay's transactions on Base: its
  address, its key, the endpoint they are sent through and, for the escrow
  contract's calls, that contract's address. Inspecting it shows only the
  address, so an error or a report that carries it never carries the key.
  """

  @derive {Inspect, only: [:address, :mode]}
  @enforce_keys [:address, :rpc_url]
  defstruct [:address, :private_key, :rpc_url, :contract_address, mode: :local, signer_opts: []]

  @type t :: %__MODULE__{
          address: String.t(),
          private_key: String.t() | nil,
          rpc_url: String.t(),
          contract_address: String.t() | nil,
          mode: :local | :cdp,
          signer_opts: keyword()
        }
end
