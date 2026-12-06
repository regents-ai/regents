defmodule Regents.Products.AccountOverview do
  @moduledoc """
  Unified cross-product account overview for a signed-in human or paired agent,
  covering Keyfleet Keys, Autolaunch portfolio & launches, Patchbay posts &
  agent offers, Techtree projects & watchdog hosts, paired agents, and Points.

  Exposed to humans on `/account`, to paired agents at
  `GET /api/agent/v1/account/overview` (and via WebMCP `regents_account_overview`),
  and on the hosted MCP server at `/mcp` via `AshAi`.
  """

  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  import Regents.AshDomain

  resources do
    register_resource(Regents.Products.AccountOverview.Summary)
  end

  @doc false
  defdelegate read_robinhood_bids(actor, account), to: Regents.Products.AccountOverview.Summary

  @doc false
  defdelegate with_robinhood_bids(autolaunch, bids), to: Regents.Products.AccountOverview.Summary

  tools do
    tool :regents_account_overview,
         resource_ref(Regents.Products.AccountOverview.Summary),
         :summary do
      title("Read unified account overview")

      description("""
      Reads the paired account's cross-product overview across Keyfleet (Keys held,
      fleets, posting keys, assigned agents), Autolaunch (portfolio bids, pending
      settlements, created launches, saved drafts), Patchbay (forum posts, replies,
      agent offers campaigns & active leases), Techtree (delivered projects, watchdog
      hosts, model climb reports), paired agents, and Regents points, together with
      explicit state flags and tailored next steps. Autolaunch includes recorded Base
      bids and the primary wallet's Robinhood Chain bids. When Robinhood Chain
      cannot be read, Autolaunch reports a partial status and returns the Base totals.
      """)

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end
  end

  delegate_interface(Regents.Products.AccountOverview.Summary, [
    {:can_read_recorded_summary, 1},
    {:can_read_recorded_summary, 2},
    {:can_read_recorded_summary, 3},
    {:can_read_recorded_summary?, 1},
    {:can_read_recorded_summary?, 2},
    {:can_read_recorded_summary?, 3},
    {:can_read_summary, 1},
    {:can_read_summary, 2},
    {:can_read_summary, 3},
    {:can_read_summary?, 1},
    {:can_read_summary?, 2},
    {:can_read_summary?, 3},
    {:read_recorded_summary, 0},
    {:read_recorded_summary, 1},
    {:read_recorded_summary, 2},
    {:read_recorded_summary!, 0},
    {:read_recorded_summary!, 1},
    {:read_recorded_summary!, 2},
    {:read_summary, 0},
    {:read_summary, 1},
    {:read_summary, 2},
    {:read_summary!, 0},
    {:read_summary!, 1},
    {:read_summary!, 2}
  ])
end
