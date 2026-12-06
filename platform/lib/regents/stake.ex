defmodule Regents.Stake do
  @moduledoc "Canonical domain boundary for REGENT staking on Base."
  use Boundary,
    top_level?: true,
    deps: [Regents, Regents.Chain],
    exports: [Actions, Facts, PriceClient, SnapshotCache, SnapshotRefresh, Steps]

  use Ash.Domain
  import Regents.AshDomain

  resources do
    register_resource(Regents.Stake.ProtocolReading)

    register_resource(Regents.Stake.Snapshot)
  end

  # The Stake rules the page needs, owned here so the page and the steps it
  # builds can only ever answer the same way.
  defdelegate limit_refusal(snapshot, action, amount), to: Regents.Stake.Actions
  defdelegate spendable(snapshot, action), to: Regents.Stake.Actions
  defdelegate available_claims(snapshot), to: Regents.Stake.Actions
  defdelegate parse_amount(value), to: Regents.Stake.Actions

  @doc "`:ok` when the latest staking reading from Base is stored (`Regents.Products.health/0`)."
  def health do
    if Regents.Stake.SnapshotCache.snapshot(), do: :ok, else: {:error, :no_snapshot}
  end

  delegate_interface(Regents.Stake.ProtocolReading, [
    {:can_current_protocol_reading, 2},
    {:can_current_protocol_reading, 3},
    {:can_current_protocol_reading, 4},
    {:can_current_protocol_reading?, 2},
    {:can_current_protocol_reading?, 3},
    {:can_current_protocol_reading?, 4},
    {:can_get_protocol_reading, 2},
    {:can_get_protocol_reading, 3},
    {:can_get_protocol_reading, 4},
    {:can_get_protocol_reading?, 2},
    {:can_get_protocol_reading?, 3},
    {:can_get_protocol_reading?, 4},
    {:can_record_protocol_reading, 1},
    {:can_record_protocol_reading, 2},
    {:can_record_protocol_reading, 3},
    {:can_record_protocol_reading?, 1},
    {:can_record_protocol_reading?, 2},
    {:can_record_protocol_reading?, 3},
    {:can_replace_protocol_reading, 2},
    {:can_replace_protocol_reading, 3},
    {:can_replace_protocol_reading, 4},
    {:can_replace_protocol_reading?, 2},
    {:can_replace_protocol_reading?, 3},
    {:can_replace_protocol_reading?, 4},
    {:changeset_to_record_protocol_reading, 0},
    {:changeset_to_record_protocol_reading, 1},
    {:changeset_to_record_protocol_reading, 2},
    {:changeset_to_replace_protocol_reading, 1},
    {:changeset_to_replace_protocol_reading, 2},
    {:changeset_to_replace_protocol_reading, 3},
    {:current_protocol_reading, 1},
    {:current_protocol_reading, 2},
    {:current_protocol_reading, 3},
    {:current_protocol_reading!, 1},
    {:current_protocol_reading!, 2},
    {:current_protocol_reading!, 3},
    {:get_protocol_reading, 1},
    {:get_protocol_reading, 2},
    {:get_protocol_reading, 3},
    {:get_protocol_reading!, 1},
    {:get_protocol_reading!, 2},
    {:get_protocol_reading!, 3},
    {:query_to_current_protocol_reading, 1},
    {:query_to_current_protocol_reading, 2},
    {:query_to_current_protocol_reading, 3},
    {:query_to_get_protocol_reading, 1},
    {:query_to_get_protocol_reading, 2},
    {:query_to_get_protocol_reading, 3},
    {:record_protocol_reading, 0},
    {:record_protocol_reading, 1},
    {:record_protocol_reading, 2},
    {:record_protocol_reading!, 0},
    {:record_protocol_reading!, 1},
    {:record_protocol_reading!, 2},
    {:replace_protocol_reading, 1},
    {:replace_protocol_reading, 2},
    {:replace_protocol_reading, 3},
    {:replace_protocol_reading!, 1},
    {:replace_protocol_reading!, 2},
    {:replace_protocol_reading!, 3}
  ])

  delegate_interface(Regents.Stake.Snapshot, [
    {:account, 0},
    {:account, 1},
    {:account, 2},
    {:account!, 0},
    {:account!, 1},
    {:account!, 2},
    {:account_for_wallet, 1},
    {:account_for_wallet, 2},
    {:account_for_wallet, 3},
    {:account_for_wallet!, 1},
    {:account_for_wallet!, 2},
    {:account_for_wallet!, 3},
    {:can_account, 1},
    {:can_account, 2},
    {:can_account, 3},
    {:can_account?, 1},
    {:can_account?, 2},
    {:can_account?, 3},
    {:can_account_for_wallet, 2},
    {:can_account_for_wallet, 3},
    {:can_account_for_wallet, 4},
    {:can_account_for_wallet?, 2},
    {:can_account_for_wallet?, 3},
    {:can_account_for_wallet?, 4},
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
