defmodule Regents.Account.Agents do
  @moduledoc """
  The site's reads of the agent pairing every Regent site shares (`RegentAgents`),
  and the connected-app identity tools offered at `/mcp`.
  """
  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  import Regents.AshDomain

  resources do
    register_resource(Regents.Account.Agents.Pairing)

    register_resource(Regents.Account.Agents.PairedPersonWallet)
    register_resource(Regents.Account.Agents.Connection)
  end

  tools do
    tool :register_identity,
         resource_ref(Regents.Account.Agents.Connection),
         :register_identity do
      title("Prepare identity")

      description "Prepares this connected app's persistent Regents identity for the signed-in account."

      annotations(
        read_only_hint: false,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :get_identity, resource_ref(Regents.Account.Agents.Connection), :get_identity do
      title("Identity status")
      description "Reads whether this connected app's persistent Regents identity is paired."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :pair_identity, resource_ref(Regents.Account.Agents.Connection), :pair_identity do
      title("Pair identity")
      description "Pairs this connected app's identity with a one-time code from Pair New Agent."

      annotations(
        read_only_hint: false,
        idempotent_hint: false,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :check_in, resource_ref(Regents.Account.Agents.Connection), :check_in do
      title("Check in")
      description "Checks in as the paired identity and reads the account it is paired with."

      annotations(
        read_only_hint: false,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end
  end

  delegate_interface(Regents.Account.Agents.Pairing, [
    {:can_pairings_by_wallets, 2},
    {:can_pairings_by_wallets, 3},
    {:can_pairings_by_wallets, 4},
    {:can_pairings_by_wallets?, 2},
    {:can_pairings_by_wallets?, 3},
    {:can_pairings_by_wallets?, 4},
    {:pairings_by_wallets, 1},
    {:pairings_by_wallets, 2},
    {:pairings_by_wallets, 3},
    {:pairings_by_wallets!, 1},
    {:pairings_by_wallets!, 2},
    {:pairings_by_wallets!, 3},
    {:query_to_pairings_by_wallets, 1},
    {:query_to_pairings_by_wallets, 2},
    {:query_to_pairings_by_wallets, 3}
  ])

  delegate_interface(Regents.Account.Agents.PairedPersonWallet, [
    {:can_paired_wallets_for_account, 2..4},
    {:can_paired_wallets_for_account?, 2..4},
    {:paired_wallets_for_account, 1..3},
    {:paired_wallets_for_account!, 1..3},
    {:query_to_paired_wallets_for_account, 1..3},
    {:can_paired_person_for_agent_wallet, 2..4},
    {:can_paired_person_for_agent_wallet?, 2..4},
    {:paired_person_for_agent_wallet, 1..3},
    {:paired_person_for_agent_wallet!, 1..3},
    {:query_to_paired_person_for_agent_wallet, 1..3}
  ])
end
