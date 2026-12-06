defmodule Regents.Autolaunch.CoveredCalls.Sale do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch.CoveredCalls,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.Signals
  @address [match: ~r/\A0x[0-9a-f]{40}\z/]
  @hash [match: ~r/\A0x[0-9a-f]{64}\z/]
  @facts ~w(chain_id contract stock event listing_id bid_id seller buyer amount premium fee transaction_hash log_index block_number block_hash occurred_at)a

  postgres do
    table "covered_call_sales"
    schema("autolaunch_app")
    repo(Regents.Repo)
  end

  actions do
    read :by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
    end

    read :seen do
      argument :chain_id, :integer, allow_nil?: false
      argument :contract, :string, allow_nil?: false
      argument :from, :integer, allow_nil?: false
      argument :to, :integer, allow_nil?: false
      argument :transactions, {:array, :string}, allow_nil?: false

      filter expr(
               chain_id == ^arg(:chain_id) and contract == ^arg(:contract) and
                 ((block_number >= ^arg(:from) and block_number <= ^arg(:to)) or
                    transaction_hash in ^arg(:transactions))
             )
    end

    create :record do
      accept @facts
      upsert? true
      upsert_identity :chain_log
      upsert_fields []
      return_skipped_upsert? true
      upsert_condition expr(false)

      emit Signals, :covered_call_recorded,
        dynamic?: true,
        description: "Only when this write saved the sale."

      change after_action(fn cs, sale, _ctx ->
               if Ash.Resource.get_metadata(sale, :upsert_action) == :insert do
                 with :ok <-
                        Ash.Signals.emit(cs, Signals, :covered_call_recorded, %{sale_id: sale.id}),
                      do: {:ok, sale}
               else
                 {:ok, sale}
               end
             end)
    end
  end

  policies do
    policy action(~w(by_id seen record)a),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :contract, :string, allow_nil?: false, constraints: @address
    attribute :stock, :string, allow_nil?: false, constraints: @address
    attribute :event, :atom, allow_nil?: false, constraints: [one_of: [:filled, :sold_to_bid]]
    attribute :listing_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :bid_id, :integer, constraints: [min: 1]
    attribute :seller, :string, allow_nil?: false, constraints: @address
    attribute :buyer, :string, allow_nil?: false, constraints: @address
    attribute :amount, :decimal, allow_nil?: false, constraints: [min: 0]
    attribute :premium, :decimal, allow_nil?: false, constraints: [min: 0]
    attribute :fee, :decimal, allow_nil?: false, constraints: [min: 0]
    attribute :transaction_hash, :string, allow_nil?: false, constraints: @hash
    attribute :log_index, :integer, allow_nil?: false, constraints: [min: 0]
    attribute :block_number, :integer, allow_nil?: false, constraints: [min: 0]
    attribute :block_hash, :string, allow_nil?: false, constraints: @hash
    attribute :occurred_at, :utc_datetime_usec, allow_nil?: false
    create_timestamp :inserted_at
  end

  identities do
    identity :chain_log, [:chain_id, :transaction_hash, :log_index]
  end

  code_interface do
    define :record_covered_call_sale,
      action: :record,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_covered_call_sale,
      action: :by_id,
      args: [:id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :seen_covered_call_sales,
      action: :seen,
      args: [:chain_id, :contract, :from, :to, :transactions],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
