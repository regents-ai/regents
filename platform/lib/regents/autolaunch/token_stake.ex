defmodule Regents.Autolaunch.TokenStake do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.Signals
  @address [match: ~r/\A0x[0-9a-f]{40}\z/]
  @hash [match: ~r/\A0x[0-9a-f]{64}\z/]
  @accept ~w(token_id chain_id splitter staker amount transaction_hash log_index block_number block_hash occurred_at)a

  postgres do
    table "token_stakes"
    schema("autolaunch_app")
    repo(Regents.Repo)
  end

  actions do
    read :by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
    end

    create :record do
      accept @accept
      upsert? true
      upsert_identity :chain_log
      upsert_fields []
      return_skipped_upsert? true
      upsert_condition expr(false)

      emit Signals, :stake_recorded,
        dynamic?: true,
        description: "Only when this write saved the stake."

      change after_action(fn cs, stake, _ctx ->
               if Ash.Resource.get_metadata(stake, :upsert_skipped) != true and
                    Ash.Resource.get_metadata(stake, :upsert_action) == :insert do
                 with :ok <- Ash.Signals.emit(cs, Signals, :stake_recorded, %{stake_id: stake.id}),
                      do: {:ok, stake}
               else
                 {:ok, stake}
               end
             end)
    end
  end

  policies do
    policy action(~w(record by_id)a),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :splitter, :string, allow_nil?: false, constraints: @address
    attribute :staker, :string, allow_nil?: false, constraints: @address
    attribute :amount, :decimal, allow_nil?: false, constraints: [greater_than: 0]
    attribute :transaction_hash, :string, allow_nil?: false, constraints: @hash
    attribute :log_index, :integer, allow_nil?: false, constraints: [min: 0]
    attribute :block_number, :integer, allow_nil?: false, constraints: [min: 0]
    attribute :block_hash, :string, allow_nil?: false, constraints: @hash
    attribute :occurred_at, :utc_datetime_usec, allow_nil?: false
    create_timestamp :inserted_at
  end

  relationships do
    belongs_to :token, Regents.Autolaunch.Token, allow_nil?: false, read_action: :listed
  end

  identities do
    identity :chain_log, [:chain_id, :transaction_hash, :log_index]
  end
end
