defmodule Regents.Techtree.WalletBench do
  @moduledoc """
  AgentWalletBench, read only: which coding agent can install and use which
  wallet tool, from the tests techtree.sh's bench runs on clean machines.

  This site reads the bench's rows where they already are, in Techtree's own
  schema (`techtree_app`): the attempts, their turns, the machines they ran on,
  the funding sends of a money attempt, what happened in each attempt, and the
  extra notes on agent and wallet releases. Every resource here has read
  actions only and no migration: running, judging and funding tests stays on
  techtree.sh's app, which writes these rows (`SOURCE.json` names what was not
  brought).
  """

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  resources do
    register_resource(Regents.Techtree.WalletBench.Machine)

    register_resource(Regents.Techtree.WalletBench.Attempt)

    register_resource(Regents.Techtree.WalletBench.Payment)

    register_resource(Regents.Techtree.WalletBench.Turn)

    register_resource(Regents.Techtree.WalletBench.AttemptEvent)

    register_resource(Regents.Techtree.WalletBench.VersionNote)
  end

  delegate_interface(Regents.Techtree.WalletBench.Attempt, [
    {:can_get_attempt, 2},
    {:can_get_attempt, 3},
    {:can_get_attempt, 4},
    {:can_get_attempt?, 2},
    {:can_get_attempt?, 3},
    {:can_get_attempt?, 4},
    {:can_list_attempts, 1},
    {:can_list_attempts, 2},
    {:can_list_attempts, 3},
    {:can_list_attempts?, 1},
    {:can_list_attempts?, 2},
    {:can_list_attempts?, 3},
    {:get_attempt, 1},
    {:get_attempt, 2},
    {:get_attempt, 3},
    {:get_attempt!, 1},
    {:get_attempt!, 2},
    {:get_attempt!, 3},
    {:list_attempts, 0},
    {:list_attempts, 1},
    {:list_attempts, 2},
    {:list_attempts!, 0},
    {:list_attempts!, 1},
    {:list_attempts!, 2},
    {:query_to_get_attempt, 1},
    {:query_to_get_attempt, 2},
    {:query_to_get_attempt, 3},
    {:query_to_list_attempts, 0},
    {:query_to_list_attempts, 1},
    {:query_to_list_attempts, 2}
  ])

  delegate_interface(Regents.Techtree.WalletBench.AttemptEvent, [
    {:can_list_attempt_events, 2},
    {:can_list_attempt_events, 3},
    {:can_list_attempt_events, 4},
    {:can_list_attempt_events?, 2},
    {:can_list_attempt_events?, 3},
    {:can_list_attempt_events?, 4},
    {:list_attempt_events, 1},
    {:list_attempt_events, 2},
    {:list_attempt_events, 3},
    {:list_attempt_events!, 1},
    {:list_attempt_events!, 2},
    {:list_attempt_events!, 3},
    {:query_to_list_attempt_events, 1},
    {:query_to_list_attempt_events, 2},
    {:query_to_list_attempt_events, 3}
  ])

  delegate_interface(Regents.Techtree.WalletBench.VersionNote, [
    {:can_list_run_version_notes, 5},
    {:can_list_run_version_notes, 6},
    {:can_list_run_version_notes, 7},
    {:can_list_run_version_notes?, 5},
    {:can_list_run_version_notes?, 6},
    {:can_list_run_version_notes?, 7},
    {:can_list_version_notes, 1},
    {:can_list_version_notes, 2},
    {:can_list_version_notes, 3},
    {:can_list_version_notes?, 1},
    {:can_list_version_notes?, 2},
    {:can_list_version_notes?, 3},
    {:list_run_version_notes, 4},
    {:list_run_version_notes, 5},
    {:list_run_version_notes, 6},
    {:list_run_version_notes!, 4},
    {:list_run_version_notes!, 5},
    {:list_run_version_notes!, 6},
    {:list_version_notes, 0},
    {:list_version_notes, 1},
    {:list_version_notes, 2},
    {:list_version_notes!, 0},
    {:list_version_notes!, 1},
    {:list_version_notes!, 2},
    {:query_to_list_run_version_notes, 4},
    {:query_to_list_run_version_notes, 5},
    {:query_to_list_run_version_notes, 6},
    {:query_to_list_version_notes, 0},
    {:query_to_list_version_notes, 1},
    {:query_to_list_version_notes, 2}
  ])
end
