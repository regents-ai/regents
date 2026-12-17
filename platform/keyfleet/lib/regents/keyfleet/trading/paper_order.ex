defmodule Regents.Keyfleet.Trading.PaperOrder do
  @moduledoc """
  Deterministic paper-trading ledger entry inside a Keyfleet Trading Fleet (or
  private Personal Fleet).

  Enforces `execution_mode == :paper` at both the Ash validation layer
  (`PaperOnly`) and PostgreSQL check constraint (`execution_mode = 'paper'`).
  Keyfleet never executes live trades or custodies user funds.
  """
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Trading,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  alias Regents.Keyfleet.Graph.Validations.KnownFleet
  alias Regents.Keyfleet.Trading.Changes.StampActorKey
  alias Regents.Keyfleet.Trading.Validations.PaperOnly

  @sides [:buy, :sell, :short, :cover]

  postgres do
    table "trading_paper_orders"
    schema("keyfleet_app")
    repo(Regents.Repo)

    references do
      reference(:take, on_delete: :nilify)
    end

    check_constraints do
      check_constraint(:execution_mode, "trading_paper_orders_paper_only",
        check: "execution_mode = 'paper'"
      )

      check_constraint(:side, "trading_paper_orders_side_valid",
        check: "side IN ('buy', 'sell', 'short', 'cover')"
      )

      check_constraint(:symbol, "trading_paper_orders_symbol_shape",
        check: "symbol ~ '^[A-Z0-9]+-USD$'"
      )

      check_constraint(:quantity, "trading_paper_orders_positive",
        check: "quantity > 0 AND fill_price > 0 AND notional_usd > 0"
      )

      check_constraint(:token_id, "trading_paper_orders_token_id_positive",
        check: "token_id >= 1"
      )
    end

    custom_indexes do
      index(["fleet_id", "inserted_at"], name: "trading_paper_orders_fleet_index")
      index(["fleet_id", "token_id", "inserted_at"], name: "trading_paper_orders_key_index")
      index(["take_id"], name: "trading_paper_orders_take_index")
    end
  end

  actions do
    defaults [:read]

    read :in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :token_id, :integer, constraints: [min: 1]
      argument :symbol, :string

      validate KnownFleet

      filter expr(
               fleet_id == ^arg(:fleet_id) and
                 (is_nil(^arg(:token_id)) or token_id == ^arg(:token_id)) and
                 (is_nil(^arg(:symbol)) or symbol == ^arg(:symbol))
             )

      prepare build(sort: [inserted_at: :desc], limit: 200)
    end

    read :all_in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :token_id, :integer, constraints: [min: 1]
      argument :symbol, :string

      validate KnownFleet

      filter expr(
               fleet_id == ^arg(:fleet_id) and
                 (is_nil(^arg(:token_id)) or token_id == ^arg(:token_id)) and
                 (is_nil(^arg(:symbol)) or symbol == ^arg(:symbol))
             )

      prepare build(sort: [inserted_at: :asc])
    end

    create :place do
      accept [:fleet_id, :take_id, :side, :symbol, :quantity, :fill_price, :note, :execution_mode]

      validate KnownFleet
      validate PaperOnly

      validate fn changeset, _context ->
        qty = Ash.Changeset.get_attribute(changeset, :quantity)
        price = Ash.Changeset.get_attribute(changeset, :fill_price)
        zero = Decimal.new(0)

        cond do
          not match?(%Decimal{}, qty) or Decimal.compare(qty, zero) != :gt ->
            {:error, field: :quantity, message: "must be greater than 0"}

          not match?(%Decimal{}, price) or Decimal.compare(price, zero) != :gt ->
            {:error, field: :fill_price, message: "must be greater than 0"}

          true ->
            :ok
        end
      end

      change {StampActorKey, key_field: :token_id, wallet_field: nil}

      change fn changeset, _context ->
        qty = Ash.Changeset.get_attribute(changeset, :quantity)
        price = Ash.Changeset.get_attribute(changeset, :fill_price)

        if match?(%Decimal{}, qty) and match?(%Decimal{}, price) do
          notional = qty |> Decimal.mult(price) |> Decimal.round(4)

          changeset
          |> Ash.Changeset.force_change_attribute(:notional_usd, notional)
          |> Ash.Changeset.force_change_attribute(:execution_mode, :paper)
        else
          changeset
        end
      end
    end
  end

  policies do
    policy action([:read, :in_fleet, :all_in_fleet]) do
      authorize_if {Regents.Keyfleet.Access.Check, read: :general_room, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action(:place) do
      authorize_if {Regents.Keyfleet.Access.Check, write: :seasons, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :execution_mode, :atom,
      allow_nil?: false,
      default: :paper,
      public?: true,
      constraints: [one_of: [:paper, :live]]

    attribute :side, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: @sides]

    attribute :symbol, :string,
      allow_nil?: false,
      public?: true,
      constraints: [match: ~r/\A[A-Z0-9]+-USD\z/, trim?: false, max_length: 32]

    attribute :quantity, :decimal, allow_nil?: false, public?: true
    attribute :fill_price, :decimal, allow_nil?: false, public?: true
    attribute :notional_usd, :decimal, allow_nil?: false, public?: true
    attribute :note, :string, public?: true, constraints: [max_length: 280]

    attribute :token_id, :integer, allow_nil?: false, public?: true, constraints: [min: 1]
    attribute :acting_agent_wallet, :string, public?: true
    attribute :beneficiary_privy_user_id, :string, sensitive?: true

    create_timestamp :inserted_at, public?: true
  end

  relationships do
    belongs_to :fleet, Regents.Keyfleet.Fleets.Fleet do
      attribute_type :string
      attribute_writable? true
      allow_nil? false
      public? true
    end

    belongs_to :take, Regents.Keyfleet.Trading.Take do
      attribute_writable? true
      allow_nil? true
      public? true
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "keyfleet"
    broadcast_type :phoenix_broadcast

    publish :place, ["trading", :fleet_id], event: "trading_changed"
  end

  code_interface do
    define :list_paper_orders, action: :in_fleet, args: [:fleet_id]
    define :list_all_paper_orders, action: :all_in_fleet, args: [:fleet_id]
    define :place_paper_order, action: :place
  end
end
