defmodule Regents.Autolaunch.TokenTrade do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "token_trades"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index([:token_id, :block_number])
      index(["occurred_at DESC", "id"], name: "token_trades_recent_index")
    end
  end

  # Base makes several blocks in one second, so rows that share a second
  @newest_first [occurred_at: :desc, block_number: :desc, log_index: :desc, id: :asc]

  actions do
    read :recent do
      prepare build(sort: @newest_first, limit: 20, load: [token: :auction])
      filter expr(occurred_at > ago(1, :hour))
    end

    read :for_token do
      argument :token_id, :uuid, allow_nil?: false
      filter expr(token_id == ^arg(:token_id))
      prepare build(sort: [block_number: :asc, log_index: :asc])
    end

    read :projection
    destroy :purge

    read :by_pool_log do
      get? true
      argument :token_id, :uuid, allow_nil?: false
      argument :transaction_hash, :string, allow_nil?: false
      argument :log_index, :integer, allow_nil?: false

      filter expr(
               token_id == ^arg(:token_id) and transaction_hash == ^arg(:transaction_hash) and
                 log_index == ^arg(:log_index)
             )
    end

    create :record do
      accept [
        :token_id,
        :transaction_hash,
        :block_hash,
        :block_number,
        :log_index,
        :occurred_at,
        :side,
        :currency_amount,
        :currency_symbol,
        :token_amount,
        :trader
      ]

      upsert? true
      upsert_identity :pool_log

      upsert_fields [
        :block_hash,
        :block_number,
        :occurred_at,
        :side,
        :currency_amount,
        :currency_symbol,
        :token_amount
      ]

      emit Regents.Autolaunch.Signals, :trade_recorded,
        dynamic?: true,
        description: "Only when this write saved the trade."

      change after_action(fn changeset, trade, _context ->
               if Ash.Resource.get_metadata(trade, :upsert_action) == :insert do
                 with :ok <-
                        Ash.Signals.emit(
                          changeset,
                          Regents.Autolaunch.Signals,
                          :trade_recorded,
                          Map.take(trade, [:token_id, :transaction_hash, :log_index])
                        ),
                      do: {:ok, trade}
               else
                 {:ok, trade}
               end
             end)
    end
  end

  policies do
    policy action([:recent, :for_token]) do
      authorize_if always()
    end

    policy action([:record, :by_pool_log, :projection, :purge]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    transform fn notification -> {:autolaunch_trade, notification.data.token_id} end
    publish :record, "token_trades"
  end

  attributes do
    uuid_primary_key :id
    attribute :transaction_hash, :string, allow_nil?: false
    attribute :block_hash, :string, allow_nil?: false
    attribute :block_number, :integer, allow_nil?: false
    attribute :log_index, :integer, allow_nil?: false
    attribute :occurred_at, :utc_datetime_usec, allow_nil?: false
    attribute :side, :atom, allow_nil?: false, constraints: [one_of: [:buy, :sell]]
    attribute :currency_amount, :decimal, allow_nil?: false, constraints: [greater_than: 0]
    attribute :currency_symbol, :string, allow_nil?: false
    attribute :token_amount, :decimal, allow_nil?: false, constraints: [greater_than: 0]
    # The lowercase wallet that sent the swap's transaction.
    attribute :trader, :string, constraints: [match: ~r/\A0x[0-9a-f]{40}\z/]
  end

  relationships do
    belongs_to :token, Regents.Autolaunch.Token do
      allow_nil? false
      read_action :listed
    end
  end

  identities do
    identity :pool_log, [:token_id, :transaction_hash, :log_index]
  end
end
