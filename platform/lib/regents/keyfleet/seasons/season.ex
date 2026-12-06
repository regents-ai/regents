defmodule Regents.Keyfleet.Seasons.Season do
  @moduledoc """
  One competitive Season of a fleet on a configured horizon (`"3h"`, `"24h"`, or
  `"7d"`): its number, start/end timestamps, active holding, crowned captain Key,
  exact Decimal open/close prices, and holding return.

  A fleet runs at most one taking-picks season and one running season per
  `horizon` at a time, so Trading Fleets run 3-hour intraday, 24-hour daily, and
  7-day swing Seasons in parallel without collisions.
  """
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Seasons,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  @bigint 9_223_372_036_854_775_807
  @horizon_match ~r/\A(3h|24h|7d)\z/

  postgres do
    table "seasons"
    schema("keyfleet_app")
    repo(Regents.Repo)

    check_constraints do
      check_constraint(:number, "seasons_number", check: "number > 0")

      check_constraint(:horizon, "seasons_horizon_valid", check: "horizon IN ('3h', '24h', '7d')")

      check_constraint(:ends_at, "seasons_duration_matches_horizon",
        check:
          "(horizon = '3h' AND ends_at = starts_at + interval '3 hours') OR " <>
            "(horizon = '24h' AND ends_at = starts_at + interval '24 hours') OR " <>
            "(horizon = '7d' AND ends_at = starts_at + interval '168 hours')"
      )

      check_constraint(:starts_at, "seasons_boundary_matches_horizon",
        check:
          "date_trunc('hour', starts_at) = starts_at AND (" <>
            "(horizon = '3h' AND extract(hour FROM starts_at)::integer % 3 = 0) OR " <>
            "(horizon = '24h' AND extract(hour FROM starts_at)::integer = 0) OR " <>
            "(horizon = '7d' AND extract(hour FROM starts_at)::integer = 0 AND extract(isodow FROM starts_at)::integer = 1))"
      )

      check_constraint(:holding, "seasons_holding_shape",
        check: "holding = 'USDC' OR holding ~ '^[A-Z0-9]+-USD$'"
      )

      check_constraint(:captain_key, "seasons_captain_key", check: "captain_key > 0")

      check_constraint(:holding_open_price, "seasons_prices",
        check: "holding_open_price > 0 AND holding_close_price > 0"
      )

      check_constraint(:locked_at, "seasons_locked",
        check:
          "(holding IS NULL) = (locked_at IS NULL) AND " <>
            "(locked_at IS NOT NULL OR (captain_key IS NULL AND holding_open_price IS NULL))"
      )

      check_constraint(:settled_at, "seasons_settled",
        check:
          "(settled_at IS NULL OR locked_at IS NOT NULL) AND " <>
            "(settled_at IS NOT NULL OR holding_close_price IS NULL)"
      )

      check_constraint(:holding_result, "seasons_result",
        check:
          "(holding_result IS NOT NULL) = " <>
            "(settled_at IS NOT NULL AND holding_open_price IS NOT NULL AND holding_close_price IS NOT NULL)"
      )
    end

    custom_indexes do
      index(["fleet_id", "horizon"],
        name: "seasons_taking_picks_index",
        unique: true,
        where: "locked_at IS NULL"
      )

      index(["fleet_id", "horizon"],
        name: "seasons_running_index",
        unique: true,
        where: "locked_at IS NOT NULL AND settled_at IS NULL"
      )
    end
  end

  actions do
    read :read do
      primary? true
      public? false
    end

    read :in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :horizon, :string, default: "3h", constraints: [match: @horizon_match]

      validate Regents.Keyfleet.Graph.Validations.KnownFleet
      filter expr(fleet_id == ^arg(:fleet_id) and horizon == ^arg(:horizon))
      prepare build(sort: [number: :desc], limit: 100)
    end

    read :numbered do
      argument :fleet_id, :string, allow_nil?: false
      argument :number, :integer, allow_nil?: false
      argument :horizon, :string, default: "3h", constraints: [match: @horizon_match]
      get? true

      filter expr(
               fleet_id == ^arg(:fleet_id) and horizon == ^arg(:horizon) and
                 number == ^arg(:number)
             )
    end

    read :upcoming do
      argument :fleet_id, :string, allow_nil?: false
      argument :horizon, :string, default: "3h", constraints: [match: @horizon_match]
      get? true

      filter expr(fleet_id == ^arg(:fleet_id) and horizon == ^arg(:horizon) and is_nil(locked_at))
      prepare build(load: [:keys_locked])
    end

    read :running do
      argument :fleet_id, :string, allow_nil?: false
      argument :horizon, :string, default: "3h", constraints: [match: @horizon_match]
      get? true

      filter expr(
               fleet_id == ^arg(:fleet_id) and horizon == ^arg(:horizon) and
                 not is_nil(locked_at) and is_nil(settled_at)
             )

      prepare build(load: [:keys_locked])
    end

    read :settled do
      argument :fleet_id, :string, allow_nil?: false
      argument :horizon, :string, default: "3h", constraints: [match: @horizon_match]
      argument :before, :integer, constraints: [min: 1, max: @bigint]
      argument :number, :integer, constraints: [min: 1, max: @bigint]

      filter expr(
               fleet_id == ^arg(:fleet_id) and horizon == ^arg(:horizon) and
                 not is_nil(settled_at) and
                 (is_nil(^arg(:before)) or number < ^arg(:before)) and
                 (is_nil(^arg(:number)) or number == ^arg(:number))
             )

      prepare build(sort: [number: :desc], load: [:keys_locked, :best_pick])
    end

    create :open do
      accept [:fleet_id, :horizon, :number, :starts_at]
      change Regents.Keyfleet.Seasons.Changes.SeasonEnd
    end

    update :lock do
      accept [:holding, :captain_key, :holding_open_price]
      change set_attribute(:locked_at, &DateTime.utc_now/0)
    end

    update :settle do
      accept [:holding_close_price, :holding_result]
      change set_attribute(:settled_at, &DateTime.utc_now/0)
    end
  end

  policies do
    policy action(:read) do
      authorize_if always()
    end

    policy action([:in_fleet, :numbered, :upcoming]) do
      authorize_if {Regents.Keyfleet.Access.Check, read: :seasons, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action([:running, :settled]) do
      authorize_if always()
    end

    policy action([:open, :lock, :settle]) do
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :horizon, :string,
      allow_nil?: false,
      default: "3h",
      public?: true,
      constraints: [match: @horizon_match]

    attribute :number, :integer,
      allow_nil?: false,
      public?: true,
      constraints: [min: 1, max: @bigint]

    attribute :starts_at, :utc_datetime_usec, allow_nil?: false, public?: true
    attribute :ends_at, :utc_datetime_usec, allow_nil?: false, public?: true, writable?: false

    attribute :holding, :string,
      public?: true,
      constraints: [match: ~r/\A(USDC|[A-Z0-9]+-USD)\z/, trim?: false, max_length: 32]

    attribute :captain_key, :integer, public?: true, constraints: [min: 1, max: @bigint]

    attribute :holding_open_price, :decimal, public?: true
    attribute :holding_close_price, :decimal, public?: true
    attribute :holding_result, :decimal, public?: true

    attribute :locked_at, :utc_datetime_usec, public?: true, writable?: false
    attribute :settled_at, :utc_datetime_usec, public?: true, writable?: false

    create_timestamp :inserted_at, public?: true
  end

  relationships do
    belongs_to :fleet, Regents.Keyfleet.Fleets.Fleet do
      attribute_type :string
      attribute_writable? true
      allow_nil? false
      public? true
    end

    has_many :picks, Regents.Keyfleet.Seasons.SeasonPick

    has_one :best_pick, Regents.Keyfleet.Seasons.SeasonPick do
      public? true
      from_many? true
      read_action :settled
      filter expr(not is_nil(result))
      sort result: :desc, lock_order: :asc
    end
  end

  aggregates do
    count :keys_locked, :picks do
      public? true
      authorize? false
    end
  end

  identities do
    identity :numbered, [:fleet_id, :horizon, :number]
    identity :starting, [:fleet_id, :horizon, :starts_at]
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "keyfleet"
    broadcast_type :phoenix_broadcast

    publish :open, ["seasons", :fleet_id],
      event: "seasons_changed",
      transform: fn _notification -> %{} end
  end

  code_interface do
    define :list_seasons, action: :in_fleet, args: [:fleet_id, {:optional, :horizon}]

    define :get_season,
      action: :numbered,
      args: [:fleet_id, :number, {:optional, :horizon}],
      not_found_error?: false

    define :upcoming_season,
      action: :upcoming,
      args: [:fleet_id, {:optional, :horizon}],
      not_found_error?: false

    define :running_season,
      action: :running,
      args: [:fleet_id, {:optional, :horizon}],
      not_found_error?: false
  end
end
