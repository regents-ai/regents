defmodule Regents.Keyfleet.Flight.RelayEvent do
  @moduledoc """
  Buzz / Nostr-compatible signed event stream for Keyfleet Flight Control.

  Every work unit spawn, lease claim, heartbeat, decision request/answer, peer
  review, dead end, Board mirror, or external Buzz relay event is appended here
  with a deterministic SHA-256 `event_hash`, cryptographic `pubkey`, optional
  `signature`, Nostr-shaped `tags`, and structured JSON `content`.
  """
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Flight,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  alias Regents.Keyfleet.Flight.ActorIdentity
  alias Regents.Keyfleet.Graph.Validations.KnownFleet

  @sources [:keyfleet, :board, :buzz, :hook, :github]

  postgres do
    table "flight_relay_events"
    schema("keyfleet_app")
    repo(Regents.Repo)

    check_constraints do
      check_constraint(:source, "flight_relay_events_source_valid",
        check: "source IN ('keyfleet', 'board', 'buzz', 'hook', 'github')"
      )

      check_constraint(:kind, "flight_relay_events_kind_non_negative", check: "kind >= 0")
    end

    custom_indexes do
      index(["fleet_id", "inserted_at DESC"], name: "flight_relay_events_fleet_inserted_index")

      index(["fleet_id", "event_hash"],
        name: "flight_relay_events_fleet_hash_unique",
        unique: true
      )

      index(["work_unit_id"], name: "flight_relay_events_work_unit_index")
    end
  end

  actions do
    defaults [:read]

    read :in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :source, :atom, constraints: [one_of: @sources]
      argument :limit, :integer, default: 50, constraints: [min: 1, max: 200]

      validate KnownFleet

      filter expr(
               fleet_id == ^arg(:fleet_id) and
                 (is_nil(^arg(:source)) or source == ^arg(:source))
             )

      prepare fn query, _context ->
        limit = Ash.Query.get_argument(query, :limit) || 50
        Ash.Query.sort(query, inserted_at: :desc) |> Ash.Query.limit(limit)
      end
    end

    create :append do
      accept [
        :fleet_id,
        :work_unit_id,
        :decision_id,
        :source,
        :kind,
        :event_type,
        :pubkey,
        :signature,
        :tags,
        :content,
        :event_hash
      ]

      validate KnownFleet

      change fn changeset, context ->
        pubkey =
          case Ash.Changeset.get_attribute(changeset, :pubkey) do
            val when is_binary(val) and val != "" -> val
            _ -> ActorIdentity.pubkey(context.actor)
          end

        fleet_id = Ash.Changeset.get_attribute(changeset, :fleet_id)
        kind = Ash.Changeset.get_attribute(changeset, :kind) || 30_400
        event_type = Ash.Changeset.get_attribute(changeset, :event_type) || "work.event"
        tags = Ash.Changeset.get_attribute(changeset, :tags) || []
        content = Ash.Changeset.get_attribute(changeset, :content) || %{}

        event_hash =
          case Ash.Changeset.get_attribute(changeset, :event_hash) do
            h when is_binary(h) and byte_size(h) == 64 ->
              h

            _ ->
              canonical =
                Jason.encode!([
                  0,
                  pubkey,
                  System.system_time(:microsecond),
                  kind,
                  [["fleet", fleet_id], ["t", event_type] | tags],
                  content
                ])

              :crypto.hash(:sha256, canonical) |> Base.encode16(case: :lower)
          end

        changeset
        |> Ash.Changeset.force_change_attribute(:pubkey, pubkey)
        |> Ash.Changeset.force_change_attribute(:event_hash, event_hash)
      end
    end
  end

  policies do
    policy action([:read, :in_fleet]) do
      authorize_if {Regents.Keyfleet.Access.Check, read: :workspace, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action(:append) do
      authorize_if {Regents.Keyfleet.Access.Check, write: :workspace, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :fleet_id, :string, allow_nil?: false, public?: true, constraints: [max_length: 63]
    attribute :work_unit_id, :uuid, public?: true
    attribute :decision_id, :uuid, public?: true

    attribute :source, :atom,
      allow_nil?: false,
      default: :keyfleet,
      public?: true,
      constraints: [one_of: @sources]

    # Nostr / Buzz event kind (30400 = Keyfleet Flight Control event, 1 = note)
    attribute :kind, :integer,
      allow_nil?: false,
      default: 30_400,
      public?: true,
      constraints: [min: 0]

    attribute :event_type, :string,
      allow_nil?: false,
      default: "work.event",
      public?: true,
      constraints: [max_length: 64]

    attribute :pubkey, :string, allow_nil?: false, public?: true, constraints: [max_length: 120]
    attribute :signature, :string, public?: true, constraints: [max_length: 256]

    attribute :event_hash, :string,
      allow_nil?: false,
      public?: true,
      constraints: [max_length: 64]

    attribute :tags, {:array, {:array, :string}}, allow_nil?: false, default: [], public?: true
    attribute :content, :map, allow_nil?: false, default: %{}, public?: true

    create_timestamp :inserted_at, public?: true
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "keyfleet:flight"
    broadcast_type :phoenix_broadcast

    publish_all :create, [:fleet_id], event: "relay_event"
  end

  code_interface do
    define :list_relay_events, action: :in_fleet, args: [:fleet_id]
    define :append_relay_event, action: :append
  end
end
