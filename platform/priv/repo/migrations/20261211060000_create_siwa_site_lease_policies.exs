defmodule Regents.Repo.Migrations.CreateSiwaSiteLeasePolicies do
  @moduledoc """
  Adds `siwa_site_lease_policies` in `regents_app` to store Ash + AshOban-synced
  SIWA site trust policies and agent/human denylists for cryptographically
  verified 60s local read-lease enforcement.
  """

  use Ecto.Migration

  def up do
    create table(:siwa_site_lease_policies, primary_key: false) do
      add(:id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true)
      add(:audience, :text, null: false)
      add(:site_id, :text, null: false)
      add(:policy_version, :text, null: false)
      add(:require_pq_hybrid, :boolean, null: false, default: false)
      add(:require_agent_book, :boolean, null: false, default: false)
      add(:require_erc8004, :boolean, null: false, default: false)
      add(:blocked_subjects, {:array, :text}, null: false, default: [])
      add(:blocked_humans, {:array, :text}, null: false, default: [])
      add(:origins, {:array, :text}, null: false, default: [])
      add(:lease_seconds, :integer, null: false, default: 60)
      add(:synced_at, :utc_datetime_usec, null: false)

      add(:inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
      )

      add(:updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
      )
    end

    create unique_index(:siwa_site_lease_policies, [:audience],
             name: "siwa_site_lease_policies_audience_index"
           )
  end

  def down do
    drop_if_exists(
      unique_index(:siwa_site_lease_policies, [:audience],
        name: "siwa_site_lease_policies_audience_index"
      )
    )

    drop(table(:siwa_site_lease_policies))
  end
end
