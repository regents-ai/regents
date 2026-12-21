defmodule Regents.Keyfleet.Flight.DecisionRequest do
  @moduledoc """
  A structured human-in-the-loop Decision Card in a fleet's Decision Queue.

  Replaces freeform "what do you think?" chat threads with a bounded, keyboard-
  triageable contract:
  - crisp `question` (<= 180 chars),
  - 2 to 4 typed `options` (`id`, `label`, `summary`, `recommended`, `tradeoff`),
  - concrete `evidence_refs` (file lines, diffs, benchmark numbers, logs),
  - optional `default_option_id` + `auto_resolve_at` for low-risk forks.

  Answering a decision transitions it via `AshStateMachine` (`:open -> :answered`),
  wakes any agent blocked in `WaitBroker`, and records the human's choice & steer
  note cleanly.
  """
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Flight,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub],
    extensions: [AshStateMachine]

  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.Flight.ActorIdentity
  alias Regents.Keyfleet.Graph.Validations.KnownFleet

  @kinds [:fork, :human_gate, :tripwire, :ship_approval]
  @states [:open, :answered, :auto_resolved, :canceled]

  @doc "Allowed decision kinds."
  def kinds, do: @kinds

  @doc "Allowed decision states."
  def states, do: @states

  postgres do
    table "flight_decisions"
    schema("keyfleet_app")
    repo(Regents.Repo)

    check_constraints do
      check_constraint(:kind, "flight_decisions_kind_valid",
        check: "kind IN ('fork', 'human_gate', 'tripwire', 'ship_approval')"
      )

      check_constraint(:state, "flight_decisions_state_valid",
        check: "state IN ('open', 'answered', 'auto_resolved', 'canceled')"
      )
    end

    custom_indexes do
      index(["fleet_id", "state", "inserted_at DESC"], name: "flight_decisions_fleet_state_index")
      index(["work_unit_id"], name: "flight_decisions_work_unit_index")

      index(["auto_resolve_at"],
        name: "flight_decisions_auto_resolve_index",
        where: "state = 'open' AND auto_resolve_at IS NOT NULL"
      )
    end
  end

  state_machine do
    initial_states([:open])
    default_initial_state(:open)

    transitions do
      transition(:answer, from: :open, to: :answered)
      transition(:auto_resolve, from: :open, to: :auto_resolved)
      transition(:cancel, from: :open, to: :canceled)
    end
  end

  actions do
    defaults [:read]

    read :in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :state, :atom, constraints: [one_of: @states]
      argument :limit, :integer, default: 50, constraints: [min: 1, max: 100]

      validate KnownFleet

      filter expr(
               fleet_id == ^arg(:fleet_id) and
                 (is_nil(^arg(:state)) or state == ^arg(:state))
             )

      prepare fn query, _context ->
        limit = Ash.Query.get_argument(query, :limit) || 50
        Ash.Query.sort(query, inserted_at: :desc) |> Ash.Query.limit(limit)
      end
    end

    read :due_auto_resolve do
      public? false

      filter expr(
               state == :open and
                 not is_nil(default_option_id) and
                 not is_nil(auto_resolve_at) and
                 auto_resolve_at <= now()
             )

      prepare build(limit: 50)
    end

    read :open_in_fleets do
      public? false
      argument :fleet_ids, {:array, :string}, allow_nil?: false
      filter expr(fleet_id in ^arg(:fleet_ids) and state == :open)
      prepare build(select: [:fleet_id])
    end

    read :open_for_unit_kind do
      public? false
      argument :fleet_id, :string, allow_nil?: false
      argument :work_unit_id, :uuid, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: @kinds]

      filter expr(
               fleet_id == ^arg(:fleet_id) and
                 work_unit_id == ^arg(:work_unit_id) and
                 kind == ^arg(:kind) and
                 state == :open
             )

      prepare build(limit: 1, select: [:id])
    end

    read :get_in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :id, :uuid, allow_nil?: false
      get? true

      validate KnownFleet
      filter expr(fleet_id == ^arg(:fleet_id) and id == ^arg(:id))
    end

    create :open do
      accept [
        :fleet_id,
        :work_unit_id,
        :kind,
        :question,
        :options,
        :evidence_refs,
        :default_option_id,
        :auto_resolve_at
      ]

      validate KnownFleet
      validate string_length(:question, min: 3, max: 180)

      change fn changeset, context ->
        options = normalize_options(Ash.Changeset.get_attribute(changeset, :options) || [])

        if length(options) in 2..4 do
          changeset
          |> Ash.Changeset.force_change_attribute(:options, options)
          |> Ash.Changeset.force_change_attribute(
            :requested_by_actor_id,
            ActorIdentity.actor_id(context.actor)
          )
          |> Ash.Changeset.force_change_attribute(
            :requested_by_name,
            ActorIdentity.actor_name(context.actor)
          )
        else
          Ash.Changeset.add_error(changeset,
            field: :options,
            message: "must contain 2 to 4 concrete options"
          )
        end
      end
    end

    update :answer do
      require_atomic? false
      accept [:chosen_option_id, :steer_note]

      validate present(:chosen_option_id)

      change fn changeset, context ->
        chosen = Ash.Changeset.get_attribute(changeset, :chosen_option_id)
        valid_ids = Enum.map(changeset.data.options || [], &Map.get(&1, "id"))

        if chosen in valid_ids do
          human_id =
            case context.actor do
              %Human{human_account_id: id} -> id
              _other -> nil
            end

          changeset
          |> Ash.Changeset.force_change_attribute(:answered_by_human_id, human_id)
          |> Ash.Changeset.force_change_attribute(:answered_at, DateTime.utc_now())
          |> AshStateMachine.transition_state(:answered)
        else
          Ash.Changeset.add_error(changeset,
            field: :chosen_option_id,
            message: "must match one of the decision's option ids"
          )
        end
      end
    end

    update :auto_resolve do
      public? false
      require_atomic? false
      accept []

      change fn changeset, _context ->
        changeset
        |> Ash.Changeset.force_change_attribute(
          :chosen_option_id,
          changeset.data.default_option_id
        )
        |> Ash.Changeset.force_change_attribute(:answered_at, DateTime.utc_now())
        |> AshStateMachine.transition_state(:auto_resolved)
      end
    end

    update :cancel do
      require_atomic? false
      accept []
      change transition_state(:canceled), always_atomic?: true
    end
  end

  policies do
    policy action([:read, :in_fleet, :get_in_fleet]) do
      authorize_if {Regents.Keyfleet.Access.Check, read: :workspace, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action([:open, :answer, :cancel]) do
      authorize_if {Regents.Keyfleet.Access.Check, write: :workspace, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action([:due_auto_resolve, :auto_resolve, :open_in_fleets, :open_for_unit_kind]) do
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :fleet_id, :string, allow_nil?: false, public?: true, constraints: [max_length: 63]
    attribute :work_unit_id, :uuid, public?: true

    attribute :kind, :atom,
      allow_nil?: false,
      default: :fork,
      public?: true,
      constraints: [one_of: @kinds]

    attribute :state, :atom,
      allow_nil?: false,
      default: :open,
      public?: true,
      constraints: [one_of: @states]

    attribute :question, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 3, max_length: 180]

    attribute :options, {:array, :map}, allow_nil?: false, default: [], public?: true
    attribute :evidence_refs, {:array, :map}, allow_nil?: false, default: [], public?: true

    attribute :requested_by_actor_id, :string, public?: true, constraints: [max_length: 120]
    attribute :requested_by_name, :string, public?: true, constraints: [max_length: 120]

    attribute :chosen_option_id, :string, public?: true, constraints: [max_length: 64]
    attribute :steer_note, :string, public?: true, constraints: [max_length: 2_000]
    attribute :answered_by_human_id, :integer, public?: true
    attribute :answered_at, :utc_datetime_usec, public?: true

    attribute :default_option_id, :string, public?: true, constraints: [max_length: 64]
    attribute :auto_resolve_at, :utc_datetime_usec, public?: true

    timestamps()
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "keyfleet:flight"
    broadcast_type :phoenix_broadcast

    publish_all :create, [:fleet_id], event: "flight_changed"
    publish_all :update, [:fleet_id], event: "flight_changed"
  end

  code_interface do
    define :list_decisions, action: :in_fleet, args: [:fleet_id]
    define :list_open_decisions_in_fleets, action: :open_in_fleets, args: [:fleet_ids]

    define :list_open_decisions_for_unit_kind,
      action: :open_for_unit_kind,
      args: [:fleet_id, :work_unit_id, :kind]

    define :get_decision, action: :get_in_fleet, args: [:fleet_id, :id], not_found_error?: false
    define :open_decision, action: :open
    define :answer_decision, action: :answer
    define :cancel_decision, action: :cancel
    define :list_due_decisions, action: :due_auto_resolve
    define :auto_resolve_decision, action: :auto_resolve
  end

  defp normalize_options(options) when is_list(options) do
    options
    |> Enum.with_index(1)
    |> Enum.map(&normalize_option/1)
    |> Enum.reject(&(&1["label"] == ""))
  end

  defp normalize_options(_other), do: []

  defp normalize_option({opt, idx}) do
    norm = stringify_keys(opt)
    id = norm |> Map.get("id", "opt_#{idx}") |> to_string() |> String.slice(0, 64)

    label =
      norm
      |> Map.get("label", "Option #{idx}")
      |> to_string()
      |> String.trim()
      |> String.slice(0, 80)

    %{
      "id" => id,
      "label" => label,
      "summary" => Map.get(norm, "summary", ""),
      "tradeoff" => Map.get(norm, "tradeoff", ""),
      "recommended" => Map.get(norm, "recommended") == true
    }
  end

  defp stringify_keys(map) when is_map(map),
    do: Map.new(map, fn {k, v} -> {to_string(k), v} end)

  defp stringify_keys(_other), do: %{}
end
