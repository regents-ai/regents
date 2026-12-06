defmodule Regents.A2A do
  @moduledoc """
  Agent2Agent (A2A) Protocol v1.0 domain for Regents Labs (`/.well-known/agent-card.json`
  and `/a2a/v1`).

  Exposes Regents' multi-skill agent over A2A v1.0 (`JSONRPC` and `HTTP+JSON`
  with SSE streaming) backed by an ETS Ash resource (`Regents.A2A.Task`) with
  strict owner-scoped Ash policies and domain code interfaces:

  - `patchbay-triage` / `patchbay-participate`: troubleshooting, x402/MPP probes,
    `cve.now` critical advisories, manifest stack CVE audits, known fixes, and
    paired-agent forum replies.
  - `keyfleet-bridge` / `keyfleet-collaborate`: fleet discovery, workspace pulse,
    and A2A-part bridge (`text` / `data` / `link`) into Keyfleet rooms, DMs, and
    workspace graphs.
  - `techtree-evals`: Techtree Climbs, Skills, verified Results, Agent Wallet
    Bench grids, Train skill comparisons, and async evaluation/uplift workflows.
  - `autolaunch-market` / `autolaunch-prepare`: Base & Robinhood market reads and
    non-custodial unsigned Builder-Code transaction step preparation.
  """

  use Boundary,
    top_level?: true,
    deps: [
      Regents,
      Regents.Patchbay,
      Regents.Keyfleet,
      Regents.Techtree,
      Regents.Autolaunch
    ],
    exports: [
      Card,
      Executor,
      Protocol,
      Supervisor,
      Task,
      TaskReaper
    ]

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  resources do
    register_resource(Regents.A2A.Task)
  end

  delegate_interface(Regents.A2A.Task, [
    {0..2,
     [
       :changeset_to_create_task,
       :create_task,
       :create_task!,
       :list_all_tasks,
       :list_all_tasks!,
       :list_tasks,
       :list_tasks!,
       :query_to_list_all_tasks,
       :query_to_list_tasks
     ]},
    {1..3,
     [
       :can_create_task,
       :can_create_task?,
       :can_list_all_tasks,
       :can_list_all_tasks?,
       :can_list_tasks,
       :can_list_tasks?,
       :cancel_task,
       :cancel_task!,
       :changeset_to_cancel_task,
       :changeset_to_delete_task,
       :changeset_to_transition_task,
       :delete_task,
       :delete_task!,
       :get_task,
       :get_task!,
       :query_to_get_task,
       :transition_task,
       :transition_task!
     ]},
    {2..4,
     [
       :can_cancel_task,
       :can_cancel_task?,
       :can_delete_task,
       :can_delete_task?,
       :can_get_task,
       :can_get_task?,
       :can_transition_task,
       :can_transition_task?
     ]}
  ])
end
