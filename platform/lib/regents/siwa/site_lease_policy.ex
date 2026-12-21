defmodule Regents.Siwa.SiteLeasePolicy do
  @moduledoc """
  Persisted snapshot of a SIWA site's trust policies (`require_pq_hybrid`,
  `require_agent_book`, `require_erc8004`), deterministic `policy_version`,
  active origins, and agent/human denylist synced from
  `GET /api/shared/siwa/lease-state` via AshOban.

  `Regents.Siwa.LocalReadVerifier` checks every cached 60s read lease against
  this snapshot (and cryptographically verifies every fresh `GET`/`HEAD`
  request's RFC 9421 `secp256k1` + FIPS 204 `ML-DSA-65` signature locally),
  immediately invalidating leases whenever a caller is blocked or a site policy
  changes.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Siwa,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshOban]

  alias Regents.Account.Actors.System
  alias Regents.Siwa.LeaseStateSync

  postgres do
    table "siwa_site_lease_policies"
    repo(Regents.Repo)
    identity_index_names(unique_audience: "siwa_site_lease_policies_audience_index")
    migration_types(lease_seconds: :integer)
  end

  oban do
    scheduled_actions do
      schedule :sync_all, "* * * * *" do
        action :sync_all
        queue(:siwa_leases)
        max_attempts(3)
        worker_module_name(__MODULE__.Workers.SyncAll)
      end
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :audience, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 120
    end

    attribute :site_id, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 120
    end

    attribute :policy_version, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 128
    end

    attribute :require_pq_hybrid, :boolean, allow_nil?: false, default: false, public?: true
    attribute :require_agent_book, :boolean, allow_nil?: false, default: false, public?: true
    attribute :require_erc8004, :boolean, allow_nil?: false, default: false, public?: true

    attribute :blocked_subjects, {:array, :string}, allow_nil?: false, default: [], public?: true
    attribute :blocked_humans, {:array, :string}, allow_nil?: false, default: [], public?: true
    attribute :origins, {:array, :string}, allow_nil?: false, default: [], public?: true

    attribute :lease_seconds, :integer do
      allow_nil? false
      default 60
      public? true
      constraints min: 1, max: 60
    end

    attribute :synced_at, :utc_datetime_usec, allow_nil?: false, public?: true

    timestamps()
  end

  identities do
    identity :unique_audience, [:audience]
  end

  actions do
    read :read do
      primary? true
      pagination keyset?: true, required?: false
    end

    create :upsert_snapshot do
      description """
      Records or updates the latest trust-policy and denylist snapshot for a
      SIWA audience, normalizing subject identifiers to lowercase.
      """

      accept [
        :audience,
        :site_id,
        :policy_version,
        :require_pq_hybrid,
        :require_agent_book,
        :require_erc8004,
        :blocked_subjects,
        :blocked_humans,
        :origins,
        :lease_seconds,
        :synced_at
      ]

      upsert? true
      upsert_identity :unique_audience

      upsert_fields [
        :site_id,
        :policy_version,
        :require_pq_hybrid,
        :require_agent_book,
        :require_erc8004,
        :blocked_subjects,
        :blocked_humans,
        :origins,
        :lease_seconds,
        :synced_at
      ]

      change fn changeset, _context ->
        subjects =
          changeset
          |> Ash.Changeset.get_attribute(:blocked_subjects)
          |> List.wrap()
          |> Enum.map(&String.downcase(String.trim(to_string(&1))))
          |> Enum.reject(&(&1 == ""))
          |> Enum.uniq()

        humans =
          changeset
          |> Ash.Changeset.get_attribute(:blocked_humans)
          |> List.wrap()
          |> Enum.map(&String.trim(to_string(&1)))
          |> Enum.reject(&(&1 == ""))
          |> Enum.uniq()

        changeset
        |> Ash.Changeset.force_change_attribute(:blocked_subjects, subjects)
        |> Ash.Changeset.force_change_attribute(:blocked_humans, humans)
      end
    end

    action :sync_all do
      description """
      Pulls the latest trust-policy and denylist snapshot from
      `GET /api/shared/siwa/lease-state` for configured server keys, persists
      the snapshot in Postgres, and refreshes the local ETS read-lease verifier.
      """

      run &LeaseStateSync.run/2
    end
  end

  policies do
    bypass [action([:read, :upsert_snapshot, :sync_all]), AshOban.Checks.AshObanInteraction] do
      authorize_if always()
    end

    policy always() do
      authorize_if actor_attribute_equals(:__struct__, System)
    end
  end

  code_interface do
    define :get_site_lease_policy, action: :read, get_by: [:audience]
    define :list_site_lease_policies, action: :read
    define :upsert_site_lease_policy, action: :upsert_snapshot
    define :sync_site_lease_policies, action: :sync_all
  end
end
