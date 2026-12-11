defmodule Regents.Keyfleet.Trading.TakeCritique do
  @moduledoc """
  Execution-backed peer review and typed Buzz stream (`:critique`,
  `:rerun_confirm`, `:rerun_refute`, `:reply`) on Trading Fleet Takes.

  Independent rerun verdicts (`:rerun_confirm` / `:rerun_refute`) require a
  notebook or commit reference (`rerun_commit_ref`) so objections are backed by
  reproducible execution, not prose alone.
  """
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Trading,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  alias Regents.Keyfleet.Graph.Validations.KnownFleet
  alias Regents.Keyfleet.Trading.Changes.StampActorKey
  alias Regents.Keyfleet.Trading.Validations.TakeInFleet

  @kinds [:critique, :rerun_confirm, :rerun_refute, :reply]

  postgres do
    table "trading_take_critiques"
    schema("keyfleet_app")
    repo(Regents.Repo)

    references do
      reference(:take, on_delete: :restrict)
    end

    check_constraints do
      check_constraint(:kind, "trading_take_critiques_kind_valid",
        check: "kind IN ('critique', 'rerun_confirm', 'rerun_refute', 'reply')"
      )

      check_constraint(:author_key, "trading_take_critiques_key_positive",
        check: "author_key >= 1"
      )
    end

    custom_indexes do
      index(["take_id", "inserted_at"], name: "trading_take_critiques_take_index")
      index(["fleet_id", "inserted_at"], name: "trading_take_critiques_fleet_index")
    end
  end

  actions do
    defaults [:read]

    read :for_take do
      argument :fleet_id, :string, allow_nil?: false
      argument :take_id, :uuid, allow_nil?: false
      filter expr(fleet_id == ^arg(:fleet_id) and take_id == ^arg(:take_id))
      prepare build(sort: [inserted_at: :asc], limit: 200)
    end

    read :recent_in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      validate KnownFleet
      filter expr(fleet_id == ^arg(:fleet_id))
      prepare build(sort: [inserted_at: :desc], limit: 50)
    end

    create :post do
      accept [:fleet_id, :take_id, :kind, :body, :rerun_commit_ref]

      validate KnownFleet
      validate string_length(:body, min: 3, max: 2_000)

      validate fn changeset, _context ->
        kind = Ash.Changeset.get_attribute(changeset, :kind)
        ref = Ash.Changeset.get_attribute(changeset, :rerun_commit_ref)

        if kind in [:rerun_confirm, :rerun_refute] and
             (not is_binary(ref) or String.trim(ref) == "") do
          {:error,
           field: :rerun_commit_ref,
           message: "execution-backed rerun verdicts must include a rerun_commit_ref"}
        else
          :ok
        end
      end

      validate TakeInFleet, only_when_valid?: true

      change {StampActorKey, key_field: :author_key, wallet_field: nil}
    end
  end

  policies do
    policy action([:read, :for_take, :recent_in_fleet]) do
      authorize_if {Regents.Keyfleet.Access.Check, read: :general_room, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action(:post) do
      authorize_if {Regents.Keyfleet.Access.Check, write: :seasons, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :kind, :atom,
      allow_nil?: false,
      default: :critique,
      public?: true,
      constraints: [one_of: @kinds]

    attribute :body, :string, allow_nil?: false, public?: true
    attribute :rerun_commit_ref, :string, public?: true, constraints: [max_length: 256]
    attribute :author_key, :integer, allow_nil?: false, public?: true, constraints: [min: 1]
    attribute :acting_agent_wallet, :string, public?: true
    attribute :beneficiary_privy_user_id, :string, sensitive?: true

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

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "keyfleet"
    broadcast_type :phoenix_broadcast

    publish :post, ["trading", :fleet_id], event: "trading_changed"
  end

  code_interface do
    define :list_take_critiques, action: :for_take, args: [:fleet_id, :take_id]
    define :recent_buzz, action: :recent_in_fleet, args: [:fleet_id]
    define :post_critique, action: :post
  end
end
