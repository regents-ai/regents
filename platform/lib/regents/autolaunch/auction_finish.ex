defmodule Regents.Autolaunch.AuctionFinish do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    extensions: [AshOban],
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  oban do
    triggers do
      trigger :finish do
        action :finish
        read_action :read
        worker_read_action(:read)
        queue(:autolaunch_auction_finishing)
        scheduler_cron("*/5 * * * *")
        max_attempts(1)
        where expr(state == :running)
        worker_module_name(Regents.Autolaunch.AuctionFinish.Workers.Finish)
        scheduler_module_name(Regents.Autolaunch.AuctionFinish.Schedulers.Finish)
      end
    end

    scheduled_actions do
      schedule :discover, "*/5 * * * *" do
        action :discover
        queue(:autolaunch_auction_finishing)
        worker_module_name(Regents.Autolaunch.AuctionFinish.Workers.Discover)
      end
    end
  end

  postgres do
    table "auction_finishes"
    schema("autolaunch_app")
    repo(Regents.Repo)
    identity_index_names(one_per_launch: "auction_finishes_launch_index")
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
      accept [:launchpad, :chain_id, :contract, :launch_id, :auction, :migration_block, :state]
    end

    action :discover do
      run fn input, context -> Regents.Autolaunch.AuctionFinish.Discover.run(input, context) end
    end

    # Reads the chain and may send a transaction, so no database transaction
    update :finish do
      require_atomic? false
      transaction? false
      change Regents.Autolaunch.AuctionFinish.Finish
    end
  end

  policies do
    bypass [action([:read, :finish, :discover]), AshOban.Checks.AshObanInteraction] do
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
      constraints: [one_of: [:base_revstake, :base_memestock, :robinhood_memestock]]

    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]

    # The contract that numbers the launches: the Revstake factory, or the
    attribute :contract, :string,
      allow_nil?: false,
      constraints: [min_length: 42, max_length: 42]

    attribute :launch_id, :integer, allow_nil?: false, constraints: [min: 1]

    attribute :auction, :string,
      allow_nil?: false,
      constraints: [min_length: 42, max_length: 42]

    attribute :migration_block, :integer, allow_nil?: false, constraints: [min: 0]

    attribute :state, :atom,
      allow_nil?: false,
      constraints: [one_of: [:running, :graduated, :failed]]

    timestamps()
  end

  identities do
    identity :one_per_launch, [:chain_id, :contract, :launch_id]
  end
end
