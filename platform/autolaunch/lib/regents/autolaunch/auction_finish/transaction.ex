defmodule Regents.Autolaunch.AuctionFinish.Transaction do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System
  @outcomes ~w(mined reverted dropped)a

  postgres do
    table "auction_finish_transactions"
    schema("autolaunch_app")
    repo(Regents.Repo)
    references(do: reference(:auction_finish, on_delete: :restrict))

    identity_index_names(
      one_nonce_per_wallet: "auction_finish_transactions_nonce_index",
      one_unsettled_per_launch: "auction_finish_transactions_unsettled_index"
    )

    identity_wheres_to_sql(one_unsettled_per_launch: "state = 'signed'")
  end

  actions do
    defaults [:read]

    read :unsettled do
      get? true
      argument :auction_finish_id, :uuid, allow_nil?: false
      filter expr(auction_finish_id == ^arg(:auction_finish_id) and state == :signed)
    end

    read :highest_nonce do
      get? true
      argument :chain_id, :integer, allow_nil?: false
      argument :signer, :string, allow_nil?: false
      filter expr(chain_id == ^arg(:chain_id) and signer == ^arg(:signer))
      prepare build(sort: [nonce: :desc], limit: 1)
    end

    create :record,
      accept: ~w(auction_finish_id chain_id signer nonce transaction_hash raw_transaction)a

    update :settle do
      argument :outcome, :atom, allow_nil?: false, constraints: [one_of: @outcomes]
      validate attribute_equals(:state, :signed)
      change set_attribute(:state, arg(:outcome))
    end
  end

  policies do
    policy always(), do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :signer, :string, allow_nil?: false, constraints: [min_length: 42, max_length: 42]
    attribute :nonce, :integer, allow_nil?: false, constraints: [min: 0]

    attribute :transaction_hash, :string,
      allow_nil?: false,
      constraints: [min_length: 66, max_length: 66]

    attribute :raw_transaction, :string, allow_nil?: false

    attribute :state, :atom,
      allow_nil?: false,
      default: :signed,
      constraints: [one_of: [:signed | @outcomes]]

    timestamps()
  end

  relationships do
    belongs_to :auction_finish, Regents.Autolaunch.AuctionFinish, allow_nil?: false
  end

  identities do
    identity :one_nonce_per_wallet, [:chain_id, :signer, :nonce]
    identity :one_unsettled_per_launch, [:auction_finish_id], where: expr(state == :signed)
  end

  code_interface do
    define :record_auction_finish_transaction,
      action: :record,
      functions: [:subject, :can, :can?, :action, :action!]

    define :unsettled_auction_finish_transaction,
      action: :unsettled,
      args: [:auction_finish_id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :highest_auction_finish_nonce,
      action: :highest_nonce,
      args: [:chain_id, :signer],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :settle_auction_finish_transaction,
      action: :settle,
      args: [:outcome],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
