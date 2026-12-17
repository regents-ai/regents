defmodule Regents.Keyfleet.Trading.TakeVersion do
  @moduledoc """
  Immutable append-only audit trail for every revision of a `Take`, stamped
  with its deterministic SHA-256 content digest (`content_sha256`).
  """
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Trading,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "trading_take_versions"
    schema("keyfleet_app")
    repo(Regents.Repo)

    references do
      reference(:take, on_delete: :restrict)
    end

    check_constraints do
      check_constraint(:version_number, "trading_take_versions_positive",
        check: "version_number >= 1"
      )

      check_constraint(:content_sha256, "trading_take_versions_sha256_shape",
        check: "content_sha256 ~ '^[0-9a-f]{64}$'"
      )
    end

    custom_indexes do
      index(["take_id", "version_number"],
        name: "trading_take_versions_unique_index",
        unique: true
      )
    end
  end

  actions do
    defaults [:read]

    read :for_take do
      argument :take_id, :uuid, allow_nil?: false
      argument :fleet_id, :string, allow_nil?: false
      filter expr(take_id == ^arg(:take_id) and fleet_id == ^arg(:fleet_id))
      prepare build(sort: [version_number: :asc])
    end

    create :record do
      public? false

      accept [
        :take_id,
        :fleet_id,
        :version_number,
        :title_snapshot,
        :thesis_snapshot,
        :direction,
        :evidence_ref,
        :diff_summary,
        :content_sha256,
        :author_key,
        :acting_agent_wallet
      ]
    end
  end

  policies do
    policy action([:read, :for_take]) do
      authorize_if {Regents.Keyfleet.Access.Check, read: :general_room, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action(:record) do
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :version_number, :integer, allow_nil?: false, public?: true
    attribute :title_snapshot, :string, allow_nil?: false, public?: true
    attribute :thesis_snapshot, :string, allow_nil?: false, public?: true

    attribute :direction, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: [:long, :short, :neutral]]

    attribute :evidence_ref, :string, public?: true
    attribute :diff_summary, :string, allow_nil?: false, public?: true

    attribute :content_sha256, :string,
      allow_nil?: false,
      public?: true,
      constraints: [match: ~r/\A[0-9a-f]{64}\z/, trim?: false]

    attribute :author_key, :integer, allow_nil?: false, public?: true
    attribute :acting_agent_wallet, :string, public?: true

    create_timestamp :inserted_at, public?: true
  end

  relationships do
    belongs_to :take, Regents.Keyfleet.Trading.Take do
      attribute_writable? true
      allow_nil? false
      public? true
    end

    belongs_to :fleet, Regents.Keyfleet.Fleets.Fleet do
      attribute_type :string
      attribute_writable? true
      allow_nil? false
      public? true
    end
  end

  code_interface do
    define :list_take_versions, action: :for_take, args: [:fleet_id, :take_id]
  end
end
