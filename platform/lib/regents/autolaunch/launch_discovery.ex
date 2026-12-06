defmodule Regents.Autolaunch.LaunchDiscovery do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    extensions: [AshOban],
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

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
        worker_module_name(Regents.Autolaunch.LaunchDiscovery.Workers.Resolve)
        scheduler_module_name(Regents.Autolaunch.LaunchDiscovery.Schedulers.Resolve)
      end
    end

    scheduled_actions do
      schedule :discover, "*/5 * * * *" do
        action :discover
        queue(:autolaunch_launch_listing)
        worker_module_name(Regents.Autolaunch.LaunchDiscovery.Workers.Discover)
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
    read :read do
      primary? true
      pagination keyset?: true, required?: false
    end

    read :recorded do
      argument :chain_id, :integer, allow_nil?: false
      argument :contract, :string, allow_nil?: false
      filter expr(chain_id == ^arg(:chain_id) and contract == ^arg(:contract))
      prepare build(select: [:launch_id])
    end

    create :record do
      accept [
        :launchpad,
        :chain_id,
        :contract,
        :launch_id,
        :launcher,
        :auction,
        :transaction_hash
      ]

      upsert? true
      upsert_identity :one_per_launch
      upsert_fields []
      upsert_condition expr(false)
      return_skipped_upsert? true
    end

    action :discover do
      run fn input, context ->
        Regents.Autolaunch.LaunchDiscovery.Discover.run(input, context)
      end
    end

    # Reads the chain, then records the match in its own transaction, so no
    # database transaction is held open around the reads.
    update :resolve do
      require_atomic? false
      transaction? false
      change Regents.Autolaunch.LaunchDiscovery.Resolve
    end
  end

  policies do
    bypass [action([:read, :resolve, :discover]), AshOban.Checks.AshObanInteraction] do
      authorize_if always()
    end

    policy always() do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :launchpad, :atom,
      allow_nil?: false,
      constraints: [one_of: [:base_revstake, :base_memestock]]

    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]

    # The contract that numbers the launches: the Revstake factory, or the
    attribute :contract, :string,
      allow_nil?: false,
      constraints: [min_length: 42, max_length: 42]

    attribute :launch_id, :integer, allow_nil?: false, constraints: [min: 1]

    attribute :launcher, :string,
      allow_nil?: false,
      constraints: [min_length: 42, max_length: 42]

    attribute :auction, :string,
      allow_nil?: false,
      constraints: [min_length: 42, max_length: 42]

    attribute :transaction_hash, :string,
      allow_nil?: false,
      constraints: [min_length: 66, max_length: 66]

    attribute :state, :atom,
      allow_nil?: false,
      default: :pending,
      constraints: [one_of: [:pending, :listed, :unlisted]]

    attribute :creator_human_account_id, :integer
    attribute :reason, :string, constraints: [max_length: 120]
    timestamps()
  end

  identities do
    identity :one_per_launch, [:chain_id, :contract, :launch_id]
  end
end
