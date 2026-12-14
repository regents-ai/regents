defmodule Regents.Chain do
  @moduledoc """
  Shared chain reading, EVM name resolution, Base DeFi spender registries, formatting,
  and wallet-step plumbing across Regents apps.
  """
  use Boundary,
    top_level?: true,
    exports: [
      Abi,
      Address,
      BaseSpenders,
      Client,
      Format,
      NameResolver,
      Refresh,
      Rpc,
      Signer,
      Signer.CdpServerWallet,
      Signer.EthersAdapter,
      Signer.Local,
      SignerPolicy
    ]
end
