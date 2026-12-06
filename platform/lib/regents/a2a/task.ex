defmodule Regents.A2A.Task do
  @moduledoc """
  ETS-backed Ash resource modeling an A2A v1.0 Task lifecycle (`TASK_STATE_SUBMITTED`
  → `TASK_STATE_WORKING` → `TASK_STATE_COMPLETED` / `TASK_STATE_FAILED` /
  `TASK_STATE_CANCELED` / `TASK_STATE_REJECTED`).

  Tasks are strictly owner-scoped via Ash policies (`owner_key == ^actor(:a2a_owner_key)`)
  and automatically evicted after their TTL by `Regents.A2A.TaskReaper`.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.A2A,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Query

  @states [:submitted, :working, :input_required, :completed, :failed, :canceled, :rejected]
  @terminal_states [:completed, :failed, :canceled, :rejected]
  @transitions %{
    submitted: [:working, :completed, :failed, :canceled, :rejected],
    working: [:input_required, :completed, :failed, :canceled, :rejected],
    input_required: [:working, :completed, :failed, :canceled, :rejected],
    completed: [],
    failed: [],
    canceled: [],
    rejected: []
  }

  @state_strings %{
    submitted: "TASK_STATE_SUBMITTED",
    working: "TASK_STATE_WORKING",
    input_required: "TASK_STATE_INPUT_REQUIRED",
    completed: "TASK_STATE_COMPLETED",
    failed: "TASK_STATE_FAILED",
    canceled: "TASK_STATE_CANCELED",
    rejected: "TASK_STATE_REJECTED"
  }

  ets do
    table :regents_a2a_tasks
    private? false
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :context_id, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 128
    end

    attribute :skill_id, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 80
    end

    attribute :owner_key, :string do
      allow_nil? false
      public? false
      constraints min_length: 1, max_length: 160
    end

    attribute :state, :atom do
      allow_nil? false
      public? true
      default :submitted
      constraints one_of: @states
    end

    attribute :status_message, :map do
      allow_nil? true
      public? true
    end

    attribute :history, {:array, :map} do
      allow_nil? false
      public? true
      default []
    end

    attribute :artifacts, {:array, :map} do
      allow_nil? false
      public? true
      default []
    end

    attribute :metadata, :map do
      allow_nil? false
      public? true
      default %{}
    end

    create_timestamp :inserted_at
    update_timestamp :updated_at
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      accept [
        :context_id,
        :skill_id,
        :owner_key,
        :state,
        :status_message,
        :history,
        :artifacts,
        :metadata
      ]

      validate attribute_equals(:state, :submitted),
        message: "new tasks must start in :submitted state"
    end

    read :by_id do
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
    end

    read :list_for_owner do
      argument :context_id, :string, allow_nil?: true
      argument :state, :atom, allow_nil?: true, constraints: [one_of: @states]
      argument :limit, :integer, allow_nil?: true, default: 25, constraints: [min: 1, max: 100]

      prepare fn query, _context ->
        query =
          case Ash.Query.get_argument(query, :context_id) do
            value when is_binary(value) and value != "" ->
              Ash.Query.filter(query, context_id == ^value)

            _other ->
              query
          end

        query =
          case Ash.Query.get_argument(query, :state) do
            state when is_atom(state) and not is_nil(state) ->
              Ash.Query.filter(query, state == ^state)

            _other ->
              query
          end

        limit = Ash.Query.get_argument(query, :limit) || 25

        query
        |> Ash.Query.sort(inserted_at: :desc)
        |> Ash.Query.limit(limit)
      end
    end

    update :transition do
      accept [:state, :status_message, :history, :artifacts, :metadata]
      # Ash.DataLayer.Ets has no row-level lock; linearized_update serializes
      # read-modify-write against the live ETS row via TaskLock.synchronize/1.
      require_atomic? false

      validate {Regents.A2A.Validations.NotTerminalState,
                message: "cannot transition a task in a terminal state"}

      validate fn changeset, _context ->
        next_state = Ash.Changeset.get_attribute(changeset, :state)

        if __MODULE__.valid_transition?(changeset.data.state, next_state) do
          :ok
        else
          {:error,
           field: :state,
           message: "cannot transition task from #{changeset.data.state} to #{next_state}"}
        end
      end

      change fn changeset, _context ->
        Ash.Changeset.around_action(changeset, fn cs, callback ->
          __MODULE__.linearized_update(cs, callback)
        end)
      end
    end

    update :cancel do
      accept [:status_message]
      require_atomic? false

      validate {Regents.A2A.Validations.NotTerminalState,
                message: "task is already in a terminal state"}

      change set_attribute(:state, :canceled)

      change fn changeset, _context ->
        Ash.Changeset.around_action(changeset, fn cs, callback ->
          __MODULE__.linearized_update(cs, callback)
        end)
      end
    end
  end

  policies do
    bypass actor_attribute_equals(:role, :system) do
      authorize_if always()
    end

    policy action([:create, :cancel]) do
      authorize_if Regents.A2A.Checks.TaskOwner
    end

    policy action([:by_id, :list_for_owner]) do
      authorize_if expr(owner_key == ^actor(:a2a_owner_key))
    end
  end

  @doc "Returns the terminal A2A task states."
  @spec terminal_states() :: [atom()]
  def terminal_states, do: @terminal_states

  @doc "Whether an atom task state is terminal."
  @spec terminal?(atom()) :: boolean()
  def terminal?(state), do: state in @terminal_states

  @doc "Whether transitioning from `from_state` to `to_state` is legal under the A2A lifecycle."
  @spec valid_transition?(atom(), atom()) :: boolean()
  def valid_transition?(from_state, to_state) do
    to_state in Map.get(@transitions, from_state, [])
  end

  @doc "Returns the complete transition map for formal verification."
  @spec transitions() :: %{atom() => [atom()]}
  def transitions, do: @transitions

  @doc false
  def linearized_update(changeset, callback) do
    Regents.A2A.TaskLock.synchronize(fn ->
      case Ash.get(__MODULE__, changeset.data.id,
             domain: Regents.A2A,
             actor: %{role: :system},
             not_found_error?: false
           ) do
        {:ok, %__MODULE__{} = live} -> apply_linearized_transition(live, changeset, callback)
        {:ok, nil} -> {:error, Ash.Error.Changes.StaleRecord.exception(resource: __MODULE__)}
        {:error, reason} -> {:error, reason}
      end
    end)
  end

  defp apply_linearized_transition(live, changeset, callback) do
    next_state = Ash.Changeset.get_attribute(changeset, :state)

    if valid_transition?(live.state, next_state) do
      callback.(%{changeset | data: live})
    else
      {:error,
       Ash.Error.Changes.InvalidAttribute.exception(
         field: :state,
         value: next_state,
         message: "cannot transition task from #{live.state} to #{next_state}"
       )}
    end
  end

  @doc "Maps an internal state atom to its A2A v1.0 `TASK_STATE_*` wire string."
  @spec state_string(atom()) :: String.t()
  def state_string(state), do: Map.fetch!(@state_strings, state)

  @doc "Parses an A2A v1.0 `TASK_STATE_*` string (or lowercase alias) into a state atom."
  @spec parse_state(String.t() | nil) :: {:ok, atom() | nil} | :error
  def parse_state(nil), do: {:ok, nil}
  def parse_state(""), do: {:ok, nil}

  def parse_state(value) when is_binary(value) do
    normalized = value |> String.trim() |> String.upcase()

    case Enum.find(@state_strings, fn {atom, wire} ->
           wire == normalized or String.upcase(Atom.to_string(atom)) == normalized
         end) do
      {atom, _wire} -> {:ok, atom}
      nil -> :error
    end
  end

  def parse_state(_other), do: :error

  @doc "Serializes a `Regents.A2A.Task` struct into its canonical A2A v1.0 JSON map."
  @spec to_a2a_map(t(), keyword()) :: map()
  def to_a2a_map(%__MODULE__{} = task, opts \\ []) do
    history_length = Keyword.get(opts, :history_length)

    history =
      case history_length do
        n when is_integer(n) and n >= 0 -> Enum.take(task.history, -n)
        _all -> task.history
      end

    status =
      %{
        "state" => state_string(task.state),
        "timestamp" => DateTime.to_iso8601(task.updated_at || task.inserted_at)
      }
      |> maybe_put("message", task.status_message)

    %{
      "id" => task.id,
      "contextId" => task.context_id,
      "status" => status,
      "history" => history,
      "artifacts" => task.artifacts,
      "metadata" => Map.put(task.metadata, "skillId", task.skill_id)
    }
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  code_interface do
    define :create_task, action: :create, functions: [:subject, :can, :can?, :action, :action!]

    define :get_task,
      action: :by_id,
      args: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :list_tasks,
      action: :list_for_owner,
      functions: [:subject, :can, :can?, :action, :action!]

    define :transition_task,
      action: :transition,
      functions: [:subject, :can, :can?, :action, :action!]

    define :cancel_task, action: :cancel, functions: [:subject, :can, :can?, :action, :action!]
    define :list_all_tasks, action: :read, functions: [:subject, :can, :can?, :action, :action!]
    define :delete_task, action: :destroy, functions: [:subject, :can, :can?, :action, :action!]
  end
end
