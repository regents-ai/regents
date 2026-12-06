defmodule Regents.Autolaunch.LaunchDiscovery do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    extensions: [AshOban],
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System
  @addr [min_length: 42, max_length: 42]

  oban do
    triggers do
      trigger :resolve do
        action :resolve
        read_action :read
        worker_read_action(:read)
        queue(:autolaunch_launch_listing)
        scheduler_cron("* * * * *")
        max_attempts(1)
        where expr(state == :pending)
        worker_module_name(__MODULE__.Workers.Resolve)
        scheduler_module_name(__MODULE__.Schedulers.Resolve)
      end
    end

    scheduled_actions do
      schedule :discover, "*/5 * * * *" do
        action :discover
        queue(:autolaunch_launch_listing)
        worker_module_name(__MODULE__.Workers.Discover)
      end
    end
  end

  postgres do
    table "launch_discoveries"
    schema("autolaunch_app")
    repo(Regents.Repo)
    identity_index_names(one_per_launch: "launch_discoveries_launch_index")
  end

  actions do
    read :read, primary?: true, do: pagination(keyset?: true, required?: false)

    read :recorded do
      argument :chain_id, :integer, allow_nil?: false
      argument :contract, :string, allow_nil?: false
      filter expr(chain_id == ^arg(:chain_id) and contract == ^arg(:contract))
      prepare build(select: [:launch_id])
    end

    create :record do
      accept ~w(launchpad chain_id contract launch_id launcher auction transaction_hash)a
      upsert? true
      upsert_identity :one_per_launch
      upsert_fields []
      return_skipped_upsert? true
      upsert_condition expr(false)
    end

    action :discover, do: run(&__MODULE__.Discover.run/2)
    update :resolve, require_atomic?: false, transaction?: false, do: change(__MODULE__.Resolve)
  end

  policies do
    bypass [action(~w(read resolve discover)a), AshOban.Checks.AshObanInteraction],
      do: authorize_if(always())

    policy always(), do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id

    attribute :launchpad, :atom,
      allow_nil?: false,
      constraints: [one_of: ~w(base_revstake base_memestock)a]

    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :contract, :string, allow_nil?: false, constraints: @addr
    attribute :launch_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :launcher, :string, allow_nil?: false, constraints: @addr
    attribute :auction, :string, allow_nil?: false, constraints: @addr

    attribute :transaction_hash, :string,
      allow_nil?: false,
      constraints: [min_length: 66, max_length: 66]

    attribute :state, :atom,
      allow_nil?: false,
      default: :pending,
      constraints: [one_of: ~w(pending listed unlisted)a]

    attribute :creator_human_account_id, :integer
    attribute :reason, :string, constraints: [max_length: 120]
    timestamps()
  end

  identities do
    identity :one_per_launch, [:chain_id, :contract, :launch_id]
  end

  code_interface do
    define :record_launch_discovery,
      action: :record,
      functions: [:subject, :can, :can?, :action, :action!]

    define :recorded_launch_discoveries,
      action: :recorded,
      args: [:chain_id, :contract],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
