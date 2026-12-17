defmodule Regents.Autolaunch.BidSettlement do
  @moduledoc false
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.Auction

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @accept ~w(auction_id bid_id kind owner transaction_hash block_hash block_number log_index occurred_at currency tokens)a
  @upsert ~w(bid_id kind owner transaction_hash block_hash occurred_at currency tokens)a

  postgres do
    table "bid_settlements"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index([:auction_id, :bid_id])
    end
  end

  actions do
    read :for_bid do
      argument :auction_id, :uuid, allow_nil?: false
      argument :bid_id, :string, allow_nil?: false
      filter expr(auction_id == ^arg(:auction_id) and bid_id == ^arg(:bid_id))
      prepare build(sort: [block_number: :asc, log_index: :asc])
    end

    read :projection
    destroy :purge

    create :record do
      accept @accept
      upsert? true
      upsert_identity :chain_position
      upsert_fields @upsert
    end
  end

  policies do
    policy action(:for_bid), do: authorize_if(always())

    policy action([:record, :projection, :purge]),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :bid_id, :string, allow_nil?: false, public?: true

    attribute :kind, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: [:exit, :claim]]

    attribute :owner, :string, allow_nil?: false, public?: true
    attribute :transaction_hash, :string, allow_nil?: false, public?: true
    attribute :block_hash, :string, allow_nil?: false
    attribute :block_number, :integer, allow_nil?: false
    attribute :log_index, :integer, allow_nil?: false
    attribute :occurred_at, :utc_datetime_usec, allow_nil?: false, public?: true
    attribute :currency, :decimal, public?: true, constraints: [min: 0]
    attribute :tokens, :decimal, allow_nil?: false, public?: true, constraints: [min: 0]
  end

  relationships do
    belongs_to :auction, Auction, allow_nil?: false, read_action: :listed
  end

  identities do
    identity :chain_position, [:auction_id, :block_number, :log_index]
  end

  code_interface do
    define :bid_settlements,
      action: :for_bid,
      args: [:auction_id, :bid_id],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
