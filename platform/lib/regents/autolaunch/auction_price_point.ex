defmodule Regents.Autolaunch.AuctionPricePoint do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System

  postgres do
    table "auction_price_points"
    schema("autolaunch_app")
    repo(Regents.Repo)
  end

  actions do
    read :for_auction do
      argument :auction_id, :uuid, allow_nil?: false
      filter expr(auction_id == ^arg(:auction_id))
      prepare build(sort: [block_number: :asc, log_index: :asc])
    end

    read :projection
    destroy :purge

    read :latest_before do
      get? true
      argument :auction_id, :uuid, allow_nil?: false
      argument :block_number, :integer, allow_nil?: false
      filter expr(auction_id == ^arg(:auction_id) and block_number < ^arg(:block_number))
      prepare build(sort: [block_number: :desc, log_index: :desc], limit: 1)
    end

    create :record,
      accept: ~w(auction_id block_number log_index clock_block clearing_price sold)a,
      upsert?: true,
      upsert_identity: :auction_event,
      upsert_fields: ~w(clock_block clearing_price sold)a
  end

  policies do
    policy action(:for_auction), do: authorize_if(always())

    policy action(~w(latest_before record projection purge)a),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :block_number, :integer, allow_nil?: false
    attribute :log_index, :integer, allow_nil?: false
    attribute :clock_block, :integer, allow_nil?: false
    attribute :clearing_price, :decimal, allow_nil?: false, constraints: [min: 0]
    attribute :sold, :decimal, allow_nil?: false, constraints: [min: 0]
  end

  relationships do
    belongs_to :auction, Regents.Autolaunch.Auction, allow_nil?: false, read_action: :listed
  end

  identities do
    identity :auction_event, [:auction_id, :block_number, :log_index]
  end

  code_interface do
    define :auction_price_points,
      action: :for_auction,
      args: [:auction_id],
      functions: [:subject, :can, :can?, :action, :action!]

    define :latest_price_point_before,
      action: :latest_before,
      args: [:auction_id, :block_number],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
