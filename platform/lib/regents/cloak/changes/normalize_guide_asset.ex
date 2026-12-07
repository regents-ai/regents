defmodule Regents.Cloak.Changes.NormalizeGuideAsset do
  @moduledoc """
  Keeps the selected Privacy Pools v2 asset aligned with the active network.

  Base Privacy Pools v2 supports ETH and USDC (ppETH / ppUSDC), while Ethereum
  and Sepolia also support USDT. Selecting Base while USDT is active normalizes
  the asset to `:usdc` so guide commands and deposit minimums stay valid.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    network = Ash.Changeset.get_attribute(changeset, :network)
    asset = Ash.Changeset.get_attribute(changeset, :asset)

    if network == :base and asset == :usdt do
      Ash.Changeset.force_change_attribute(changeset, :asset, :usdc)
    else
      changeset
    end
  end
end
