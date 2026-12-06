defmodule Regents.Redeem do
  @moduledoc "Canonical domain boundary for Animata redemption on Base."
  use Boundary, top_level?: true, deps: [Regents, Regents.Chain], exports: [Steps]

  use Ash.Domain
  import Regents.AshDomain

  resources do
    register_resource(Regents.Redeem.Snapshot)
  end

  # A display-only projection of the last reading from Base, used for the page's
  # stepper and its hint copy; the wallet steps never consult it.
  defdelegate next_step(facts, signer), to: Regents.Redeem.Actions

  @doc """
  Always `:ok`: Redeem keeps no reading on this site (each page reads Base when it
  opens), and a health read buys no chain read. Base answering for regents.sh is
  Stake's stored reading (`Regents.Stake.health/0`).
  """
  def health, do: :ok

  delegate_interface(Regents.Redeem.Snapshot, [
    {:account_for_wallet, 3},
    {:account_for_wallet, 4},
    {:account_for_wallet, 5},
    {:account_for_wallet!, 3},
    {:account_for_wallet!, 4},
    {:account_for_wallet!, 5},
    {:can_account_for_wallet, 4},
    {:can_account_for_wallet, 5},
    {:can_account_for_wallet, 6},
    {:can_account_for_wallet?, 4},
    {:can_account_for_wallet?, 5},
    {:can_account_for_wallet?, 6},
    {:can_overview, 1},
    {:can_overview, 2},
    {:can_overview, 3},
    {:can_overview?, 1},
    {:can_overview?, 2},
    {:can_overview?, 3},
    {:overview, 0},
    {:overview, 1},
    {:overview, 2},
    {:overview!, 0},
    {:overview!, 1},
    {:overview!, 2}
  ])
end
