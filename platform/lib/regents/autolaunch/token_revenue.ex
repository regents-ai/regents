defmodule Regents.Autolaunch.TokenRevenue do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System
  @upsert_fields ~w(block_hash block_number occurred_at asset_symbol amount staker_share)a

  postgres do
    table "token_revenues"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index([:token_id, :block_number])
    end
  end

  actions do
    read :for_token do
      argument :token_id, :uuid, allow_nil?: false
      filter expr(token_id == ^arg(:token_id))
      prepare build(sort: [block_number: :desc, log_index: :desc], limit: 50)
    end

    read :projection
    destroy :purge

    create :record,
      accept: [:token_id, :transaction_hash, :log_index | @upsert_fields],
      upsert?: true,
      upsert_identity: :splitter_log,
      upsert_fields: @upsert_fields
  end

  policies do
    policy action(:for_token), do: authorize_if(always())

    policy action(~w(record projection purge)a),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :transaction_hash, :string, allow_nil?: false
    attribute :block_hash, :string, allow_nil?: false
    attribute :block_number, :integer, allow_nil?: false
    attribute :log_index, :integer, allow_nil?: false
    attribute :occurred_at, :utc_datetime_usec, allow_nil?: false
    attribute :asset_symbol, :string, allow_nil?: false
    attribute :amount, :decimal, allow_nil?: false, constraints: [min: 0]
    attribute :staker_share, :decimal, allow_nil?: false, constraints: [min: 0]
  end

  relationships do
    belongs_to :token, Regents.Autolaunch.Token, allow_nil?: false, read_action: :listed
  end

  identities do
    identity :splitter_log, [:token_id, :transaction_hash, :log_index]
  end

  code_interface do
    define :token_revenue,
      action: :for_token,
      args: [:token_id],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
