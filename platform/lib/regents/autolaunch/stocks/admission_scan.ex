defmodule Regents.Autolaunch.Stocks.AdmissionScan do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System
  @addr ~r/\A0x[0-9a-f]{40}\z/

  postgres do
    table "stock_admission_scans"
    schema("autolaunch_app")
    repo(Regents.Repo)
  end

  actions do
    defaults [:read]

    read :of_launchpad do
      get? true
      argument :chain_id, :integer, allow_nil?: false
      argument :launchpad, :string, allow_nil?: false
      argument :run_id, :string, allow_nil?: false

      filter expr(
               chain_id == ^arg(:chain_id) and launchpad == ^arg(:launchpad) and
                 run_id == ^arg(:run_id)
             )
    end

    create :advance do
      accept ~w(chain_id launchpad run_id next_block unread)a
      upsert? true
      upsert_identity :one_per_launchpad
      upsert_fields [:next_block, :unread]
      return_skipped_upsert? true
      upsert_condition expr(upsert_conflict(:next_block) >= next_block)
    end
  end

  policies do
    policy always(), do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :launchpad, :string, allow_nil?: false, constraints: [match: @addr]
    attribute :run_id, :string, allow_nil?: false, constraints: [max_length: 200]
    attribute :next_block, :integer, allow_nil?: false, constraints: [min: 0]

    attribute :unread, {:array, :string},
      allow_nil?: false,
      default: [],
      constraints: [items: [match: @addr]]

    timestamps()
  end

  identities do
    identity :one_per_launchpad, [:chain_id, :launchpad, :run_id]
  end

  code_interface do
    define :stock_admission_scan,
      action: :of_launchpad,
      args: [:chain_id, :launchpad, :run_id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :advance_stock_admission_scan,
      action: :advance,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
