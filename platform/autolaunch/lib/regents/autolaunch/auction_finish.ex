defmodule Regents.Autolaunch.AuctionFinish do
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
      trigger :finish do
        action :finish
        read_action :read
        worker_read_action(:read)
        queue(:autolaunch_auction_finishing)
        scheduler_cron("*/5 * * * *")
        max_attempts(1)
        where expr(state == :running)
        worker_module_name(__MODULE__.Workers.Finish)
        scheduler_module_name(__MODULE__.Schedulers.Finish)
      end
    end

    scheduled_actions do
      schedule :discover, "*/5 * * * *" do
        action :discover
        queue(:autolaunch_auction_finishing)
        worker_module_name(__MODULE__.Workers.Discover)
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
    read :read, primary?: true, do: pagination(keyset?: true, required?: false)

    read :recorded do
      argument :chain_id, :integer, allow_nil?: false
      argument :contract, :string, allow_nil?: false
      filter expr(chain_id == ^arg(:chain_id) and contract == ^arg(:contract))
      prepare build(select: [:launch_id])
    end

    create :record,
      accept: ~w(launchpad chain_id contract launch_id auction migration_block state)a

    action :discover, do: run(&__MODULE__.Discover.run/2)

    update :finish, require_atomic?: false, transaction?: false, do: change(__MODULE__.Finish)
  end

  policies do
    bypass [action(~w(read finish discover)a), AshOban.Checks.AshObanInteraction],
      do: authorize_if(always())

    policy always(), do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id

    attribute :launchpad, :atom,
      allow_nil?: false,
      constraints: [one_of: ~w(base_revstake base_memestock robinhood_memestock)a]

    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :contract, :string, allow_nil?: false, constraints: @addr
    attribute :launch_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :auction, :string, allow_nil?: false, constraints: @addr
    attribute :migration_block, :integer, allow_nil?: false, constraints: [min: 0]

    attribute :state, :atom,
      allow_nil?: false,
      constraints: [one_of: ~w(running graduated failed)a]

    timestamps()
  end

  identities do
    identity :one_per_launch, [:chain_id, :contract, :launch_id]
  end

  code_interface do
    define :record_auction_finish,
      action: :record,
      functions: [:subject, :can, :can?, :action, :action!]

    define :recorded_auction_finishes,
      action: :recorded,
      args: [:chain_id, :contract],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
