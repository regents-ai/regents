defmodule Regents.Autolaunch.BidActivity do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System
  @newest_first [occurred_at: :desc, block_number: :desc, log_index: :desc, id: :asc]
  @upsert_fields ~w(bidder transaction_hash block_hash block_number log_index clock_block occurred_at amount display_amount display_symbol max_price)a

  postgres do
    table "bid_activity"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index([:auction_id, :block_number])
      index(["occurred_at DESC", "id"], name: "bid_activity_recent_index")
    end
  end

  actions do
    read :recent do
      prepare build(sort: @newest_first, limit: 20, load: [:auction, :max_fdv])
      filter expr(occurred_at > ago(1, :hour))
    end

    read :for_auction do
      argument :auction_id, :uuid, allow_nil?: false
      filter expr(auction_id == ^arg(:auction_id))
      prepare build(sort: [block_number: :asc, log_index: :asc])
    end

    read :projection
    destroy :purge

    read :for_bid do
      get? true
      argument :auction_id, :uuid, allow_nil?: false
      argument :bid_id, :string, allow_nil?: false
      filter expr(auction_id == ^arg(:auction_id) and bid_id == ^arg(:bid_id))
    end

    create :record,
      accept: [:auction_id, :bid_id | @upsert_fields],
      upsert?: true,
      upsert_identity: :auction_bid,
      upsert_fields: @upsert_fields
  end

  policies do
    policy action(~w(recent for_auction for_bid)a), do: authorize_if(always())

    policy action(~w(record projection purge)a),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :bid_id, :string, allow_nil?: false
    attribute :bidder, :string, allow_nil?: false
    attribute :transaction_hash, :string, allow_nil?: false
    attribute :block_hash, :string, allow_nil?: false
    attribute :block_number, :integer, allow_nil?: false
    attribute :log_index, :integer, allow_nil?: false
    attribute :clock_block, :integer, allow_nil?: false
    attribute :occurred_at, :utc_datetime_usec, allow_nil?: false
    attribute :amount, :decimal, allow_nil?: false, constraints: [min: 0]
    attribute :display_amount, :decimal, allow_nil?: false, constraints: [min: 0]
    attribute :display_symbol, :string, allow_nil?: false
    attribute :max_price, :decimal, allow_nil?: false, constraints: [min: 0]
  end

  relationships do
    belongs_to :auction, Regents.Autolaunch.Auction, allow_nil?: false, read_action: :listed
  end

  calculations do
    calculate :max_fdv, :decimal, expr(max_price * auction.token_supply), public?: true
  end

  identities do
    identity :auction_bid, [:auction_id, :bid_id]
  end

  code_interface do
    define :auction_bids,
      action: :for_auction,
      args: [:auction_id],
      functions: [:subject, :can, :can?, :action, :action!]

    define :auction_bid,
      action: :for_bid,
      args: [:auction_id, :bid_id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
