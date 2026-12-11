defmodule Regents.Siwa do
  @moduledoc """
  Ash domain for SIWA site lease-policy snapshots and cryptographically verified
  local read-lease verification (`Regents.Siwa.SiteLeasePolicy` synced via
  AshOban + `Regents.Siwa.LocalReadVerifier`).
  """

  use Boundary,
    top_level?: true,
    deps: [Regents],
    exports: [SiteLeasePolicy, LeaseStateSync, LocalReadVerifier]

  use Ash.Domain
  import Regents.AshDomain

  resources do
    register_resource(Regents.Siwa.SiteLeasePolicy)
  end

  delegate_interface(Regents.Siwa.SiteLeasePolicy, [
    {:get_site_lease_policy, 1..2},
    {:get_site_lease_policy!, 1..2},
    {:list_site_lease_policies, 0..1},
    {:upsert_site_lease_policy, 1..2},
    {:upsert_site_lease_policy!, 1..2},
    {:sync_site_lease_policies, 0..1}
  ])
end
