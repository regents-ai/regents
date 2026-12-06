defmodule Regents.A2A.Protocol do
  @moduledoc """
  Transport-independent A2A v1.0 protocol operations shared by both the
  JSON-RPC 2.0 (`POST /a2a/v1`) and HTTP+JSON (`POST /a2a/v1/message:send`,
  `POST /a2a/v1/message:stream`, `GET/POST /a2a/v1/tasks...`,
  `GET /a2a/v1/extendedAgentCard`) bindings.

  All task reads, creates, transitions, and cancellations flow strictly through
  `Regents.A2A`'s Ash domain code interfaces with explicit actor scoping.
  """

  alias Regents.A2A
  alias Regents.A2A.{Card, Executor, Task}
  alias Regents.Account.Actors.System, as: SystemActor

  @max_context_id_length 128
  @max_skill_id_length 80

  @type caller :: %{
          required(:actor) => term(),
          required(:task_actor) => %{required(:a2a_owner_key) => String.t()},
          required(:authenticated?) => boolean(),
          required(:owner_key) => String.t()
        }

  @doc """
  Handles `SendMessage` (`POST /a2a/v1/message:send` or JSON-RPC `SendMessage`).
  When `configuration.blocking` is `false`, spawns asynchronous execution under
  `Regents.A2A.TaskSupervisor` and returns the `TASK_STATE_SUBMITTED` task immediately.
  """
  @spec send_message(map(), caller()) ::
          {:ok, map()} | {:auth_required, String.t()} | {:error, atom(), String.t()}
  def send_message(params, caller) when is_map(params) do
    with {:ok, req} <- parse_send_params(params),
         {:ok, skill_id} <- resolve_valid_skill(req.message, req.metadata),
         {:ok, task} <- open_task(req, skill_id, caller) do
      dispatch_send(task, skill_id, req, caller)
    end
  end

  def send_message(_invalid, _caller),
    do: {:error, :invalid_params, "Request params must be a JSON object."}

  @doc """
  Handles `SendStreamingMessage`, threading `acc` through `emit_fn.(event_map, acc)`
  for each A2A v1.0 status and artifact update event in sequence
  (`TASK_STATE_SUBMITTED` → `TASK_STATE_WORKING` → `TaskArtifactUpdateEvent` →
  terminal status) and returning `{:ok, final_acc}` (or `{:auth_required, final_acc, reason}`).
  """
  @spec stream_message(map(), caller(), acc, (map(), acc -> {:ok, acc} | {:error, term()})) ::
          {:ok, acc} | {:auth_required, acc, String.t()} | {:error, atom(), String.t()}
        when acc: term()
  def stream_message(params, caller, acc, emit_fn)
      when is_map(params) and is_function(emit_fn, 2) do
    with {:ok, req} <- parse_send_params(params),
         {:ok, skill_id} <- resolve_valid_skill(req.message, req.metadata),
         {:ok, task} <- open_task(req, skill_id, caller) do
      run_stream(task, skill_id, req.message, caller, acc, emit_fn)
    end
  end

  def stream_message(_invalid, _caller, _acc, _emit_fn),
    do: {:error, :invalid_params, "Request params must be a JSON object."}

  @doc "Handles `GetTask` (`GET /a2a/v1/tasks/:id` or JSON-RPC `GetTask`)."
  @spec get_task(String.t(), map(), caller()) :: {:ok, map()} | {:error, atom(), String.t()}
  def get_task(id, opts, caller) when is_binary(id) and is_map(opts) do
    history_length = parse_non_neg_int(opts["historyLength"])

    case A2A.get_task(id, actor: caller.task_actor) do
      {:ok, %Task{} = task} ->
        {:ok, Task.to_a2a_map(task, history_length: history_length)}

      _not_found ->
        {:error, :task_not_found, "Task #{id} was not found."}
    end
  end

  def get_task(_id, _opts, _caller),
    do: {:error, :invalid_params, "Task id must be a UUID string."}

  @doc "Handles `ListTasks` (`GET /a2a/v1/tasks` or JSON-RPC `ListTasks`)."
  @spec list_tasks(map(), caller()) :: {:ok, map()} | {:error, atom(), String.t()}
  def list_tasks(params, caller) when is_map(params) do
    limit = parse_limit(params["pageSize"] || params["limit"])
    history_length = parse_non_neg_int(params["historyLength"])

    with {:ok, state} <- parse_task_state(params["status"] || params["state"]),
         {:ok, context_id} <- parse_optional_context_id(params["contextId"]) do
      fetch_tasks(context_id, state, limit, history_length, caller)
    end
  end

  def list_tasks(_params, _caller),
    do: {:error, :invalid_params, "ListTasks params must be an object."}

  @doc "Handles `CancelTask` (`POST /a2a/v1/tasks/:id:cancel` or JSON-RPC `CancelTask`)."
  @spec cancel_task(String.t(), caller()) :: {:ok, map()} | {:error, atom(), String.t()}
  def cancel_task(id, caller) when is_binary(id) do
    case A2A.get_task(id, actor: caller.task_actor) do
      {:ok, %Task{} = task} -> do_cancel_task(task, caller)
      _not_found -> {:error, :task_not_found, "Task #{id} was not found."}
    end
  end

  def cancel_task(_id, _caller),
    do: {:error, :invalid_params, "Task id must be a UUID string."}

  @doc "Handles `GetExtendedAgentCard` (`GET /a2a/v1/extendedAgentCard`)."
  @spec extended_agent_card(String.t(), caller()) ::
          {:ok, map()} | {:auth_required, String.t()}
  def extended_agent_card(origin, %{authenticated?: true}),
    do: {:ok, Card.extended_card(origin)}

  def extended_agent_card(_origin, _caller),
    do: {:auth_required, "GetExtendedAgentCard requires OAuth 2.1 or SIWA authentication."}

  # -- Task Lifecycle Helpers -----------------------------------------------

  defp open_task(req, skill_id, caller) do
    attrs = %{
      context_id: req.context_id,
      skill_id: skill_id,
      owner_key: caller.owner_key,
      state: :submitted,
      history: [normalize_user_message(req.message, req.context_id)],
      artifacts: [],
      metadata: req.metadata
    }

    case A2A.create_task(attrs, actor: caller.task_actor) do
      {:ok, task} -> {:ok, task}
      {:error, _reason} -> {:error, :internal_error, "Could not create A2A task."}
    end
  end

  defp dispatch_send(task, skill_id, %{blocking?: true} = req, caller) do
    finish_sync(task, skill_id, req.message, caller, req.history_length)
  end

  defp dispatch_send(task, skill_id, %{blocking?: false} = req, caller) do
    spawn_async(task, skill_id, req.message, caller)
    {:ok, Task.to_a2a_map(task, history_length: req.history_length)}
  end

  defp do_cancel_task(%Task{} = task, caller) do
    if Task.terminal?(task.state) do
      {:error, :task_not_cancelable,
       "Task #{task.id} is already in terminal state #{Task.state_string(task.state)}."}
    else
      cancel_active_task(task, caller)
    end
  end

  defp cancel_active_task(task, caller) do
    attrs = %{status_message: agent_text_message("Task canceled by caller.")}

    case A2A.cancel_task(task, attrs, actor: caller.task_actor) do
      {:ok, canceled} -> {:ok, Task.to_a2a_map(canceled)}
      {:error, _reason} -> {:error, :task_not_cancelable, "Could not cancel task #{task.id}."}
    end
  end

  defp finish_sync(task, skill_id, message, caller, history_length) do
    case transition_working(task, skill_id) do
      {:ok, working_task} ->
        finish_working_sync(working_task, skill_id, message, caller, history_length)

      {:error, _already_terminal} ->
        {:ok, Task.to_a2a_map(reload_or_keep(task), history_length: history_length)}
    end
  end

  defp finish_working_sync(working_task, skill_id, message, caller, history_length) do
    case complete_execution(working_task, run_executor_safely(skill_id, message, caller)) do
      {:ok, done_task, _artifact} ->
        {:ok, Task.to_a2a_map(done_task, history_length: history_length)}

      {:auth_required, _rejected, reason} ->
        {:auth_required, reason}

      {:failed, failed_task} ->
        {:ok, Task.to_a2a_map(failed_task, history_length: history_length)}

      {:terminal, terminal_task} ->
        {:ok, Task.to_a2a_map(terminal_task, history_length: history_length)}
    end
  end

  defp run_stream(task, skill_id, message, caller, acc, emit_fn) do
    acc = emit_next(emit_fn, status_event(task, :submitted, nil, false), acc)

    case transition_working(task, skill_id) do
      {:ok, working_task} ->
        stream_working(working_task, skill_id, message, caller, acc, emit_fn)

      {:error, _already_terminal} ->
        terminal = reload_or_keep(task)

        {:ok,
         emit_next(
           emit_fn,
           status_event(terminal, terminal.state, terminal.status_message, true),
           acc
         )}
    end
  end

  defp stream_working(working_task, skill_id, message, caller, acc, emit_fn) do
    acc =
      emit_next(
        emit_fn,
        status_event(working_task, :working, working_task.status_message, false),
        acc
      )

    case complete_execution(working_task, run_executor_safely(skill_id, message, caller)) do
      {:ok, done_task, artifact} ->
        acc = emit_next(emit_fn, artifact_event(done_task, artifact), acc)

        acc =
          emit_next(
            emit_fn,
            status_event(done_task, :completed, done_task.status_message, true),
            acc
          )

        {:ok, acc}

      {:auth_required, rejected, reason} ->
        acc =
          emit_next(
            emit_fn,
            status_event(rejected, :rejected, rejected.status_message, true),
            acc
          )

        {:auth_required, acc, reason}

      {:failed, failed_task} ->
        acc =
          emit_next(
            emit_fn,
            status_event(failed_task, :failed, failed_task.status_message, true),
            acc
          )

        {:ok, acc}

      {:terminal, terminal_task} ->
        acc =
          emit_next(
            emit_fn,
            status_event(terminal_task, terminal_task.state, terminal_task.status_message, true),
            acc
          )

        {:ok, acc}
    end
  end

  defp emit_next(emit_fn, event, acc) do
    case emit_fn.(event, acc) do
      {:ok, next_acc} -> next_acc
      {:error, _reason} -> acc
    end
  end

  defp spawn_async(task, skill_id, message, caller) do
    Elixir.Task.Supervisor.start_child(Regents.A2A.TaskSupervisor, fn ->
      execute_async(task, skill_id, message, caller)
    end)
  end

  defp execute_async(task, skill_id, message, caller) do
    case transition_working(task, skill_id) do
      {:ok, working} ->
        complete_execution(working, run_executor_safely(skill_id, message, caller))
        :ok

      {:error, _already_terminal} ->
        :ok
    end
  end

  defp run_executor_safely(skill_id, message, caller) do
    Executor.run(skill_id, message, caller)
  rescue
    exception ->
      {:error, "Skill execution failed unexpectedly: #{Exception.message(exception)}"}
  catch
    :exit, reason ->
      {:error, "Skill execution exited unexpectedly: #{inspect(reason)}"}
  end

  defp transition_working(task, skill_id) do
    A2A.transition_task(
      task,
      %{state: :working, status_message: agent_text_message("Running skill #{skill_id}…")},
      actor: %SystemActor{}
    )
  end

  defp complete_execution(working_task, {:ok, outcome}) do
    artifact = build_artifact(outcome)
    reply_msg = agent_text_message(outcome.summary)

    case A2A.transition_task(
           working_task,
           %{
             state: :completed,
             status_message: reply_msg,
             history: working_task.history ++ [reply_msg],
             artifacts: [artifact]
           },
           actor: %SystemActor{}
         ) do
      {:ok, done_task} -> {:ok, done_task, artifact}
      {:error, _already_terminal} -> {:terminal, reload_or_keep(working_task)}
    end
  end

  defp complete_execution(working_task, {:auth_required, reason}) do
    msg = agent_text_message(reason)

    case A2A.transition_task(
           working_task,
           %{state: :rejected, status_message: msg},
           actor: %SystemActor{}
         ) do
      {:ok, rejected} -> {:auth_required, rejected, reason}
      {:error, _already_terminal} -> {:terminal, reload_or_keep(working_task)}
    end
  end

  defp complete_execution(working_task, {:error, reason}) do
    msg = agent_text_message(reason)

    case A2A.transition_task(
           working_task,
           %{state: :failed, status_message: msg},
           actor: %SystemActor{}
         ) do
      {:ok, failed} -> {:failed, failed}
      {:error, _already_terminal} -> {:terminal, reload_or_keep(working_task)}
    end
  end

  defp reload_or_keep(task) do
    case A2A.get_task(task.id, actor: %SystemActor{}) do
      {:ok, %Task{} = current} -> current
      _missing -> task
    end
  end

  # -- Parsing & Formatting -------------------------------------------------

  defp parse_task_state(value) do
    case Task.parse_state(value) do
      {:ok, state} -> {:ok, state}
      :error -> {:error, :invalid_params, "Invalid task status filter."}
    end
  end

  defp fetch_tasks(context_id, state, limit, history_length, caller) do
    case A2A.list_tasks(
           %{context_id: context_id, state: state, limit: limit},
           actor: caller.task_actor
         ) do
      {:ok, tasks} ->
        {:ok,
         %{
           "tasks" => Enum.map(tasks, &Task.to_a2a_map(&1, history_length: history_length)),
           "totalSize" => length(tasks)
         }}

      {:error, _reason} ->
        {:error, :internal_error, "Could not list A2A tasks."}
    end
  end

  defp parse_send_params(%{"message" => %{"parts" => [_ | _]} = message} = params) do
    with {:ok, config} <- parse_optional_map(params["configuration"], "configuration"),
         {:ok, metadata} <- parse_optional_map(params["metadata"], "metadata"),
         {:ok, context_id} <- parse_context_id(message, params) do
      {:ok,
       %{
         message: message,
         context_id: context_id,
         metadata: metadata,
         blocking?: Map.get(config, "blocking") != false,
         history_length: parse_non_neg_int(Map.get(config, "historyLength"))
       }}
    end
  end

  defp parse_send_params(_other),
    do: {:error, :invalid_params, "Expected `message` object with a non-empty `parts` array."}

  defp parse_optional_map(nil, _field), do: {:ok, %{}}
  defp parse_optional_map(map, _field) when is_map(map), do: {:ok, map}

  defp parse_optional_map(_other, field),
    do: {:error, :invalid_params, "#{field} must be a JSON object."}

  defp parse_context_id(message, params) do
    case raw_context_id(message, params) do
      nil -> {:ok, "ctx-" <> Ash.UUIDv7.generate()}
      value -> validate_context_id(value)
    end
  end

  defp raw_context_id(message, params) do
    cond do
      not is_nil(Map.get(message, "contextId")) -> Map.get(message, "contextId")
      not is_nil(Map.get(params, "contextId")) -> Map.get(params, "contextId")
      true -> nil
    end
  end

  defp parse_optional_context_id(nil), do: {:ok, nil}
  defp parse_optional_context_id(""), do: {:ok, nil}
  defp parse_optional_context_id(value), do: validate_context_id(value)

  defp validate_context_id(value) when is_binary(value) do
    if String.length(value) in 1..@max_context_id_length and
         byte_size(value) <= @max_context_id_length do
      {:ok, value}
    else
      {:error, :invalid_params,
       "contextId must be a non-empty string of at most #{@max_context_id_length} characters."}
    end
  end

  defp validate_context_id(_other),
    do: {:error, :invalid_params, "contextId must be a string."}

  defp resolve_valid_skill(message, metadata) do
    case explicit_skill_id(message, metadata) do
      {:error, :invalid_params, _message} = error ->
        error

      :ok ->
        message |> Executor.resolve_skill(metadata) |> validate_skill_id()
    end
  end

  defp explicit_skill_id(message, metadata) do
    message_meta = Map.get(message, "metadata")

    candidates = [
      Map.get(metadata, "skillId"),
      if(is_map(message_meta), do: Map.get(message_meta, "skillId"))
    ]

    if Enum.any?(candidates, &(not is_nil(&1) and not is_binary(&1))) do
      {:error, :invalid_params, "skillId must be a string."}
    else
      :ok
    end
  end

  defp validate_skill_id(skill_id) when is_binary(skill_id) do
    if String.length(skill_id) in 1..@max_skill_id_length and
         byte_size(skill_id) <= @max_skill_id_length do
      {:ok, skill_id}
    else
      {:error, :invalid_params,
       "skillId must be a non-empty string of at most #{@max_skill_id_length} characters."}
    end
  end

  defp normalize_user_message(message, context_id) do
    message_id =
      case message["messageId"] do
        id when is_binary(id) and id != "" -> id
        _other -> Ash.UUIDv7.generate()
      end

    role =
      case message["role"] do
        r when is_binary(r) and r != "" -> r
        _other -> "ROLE_USER"
      end

    %{
      "messageId" => message_id,
      "contextId" => context_id,
      "role" => role,
      "parts" => Map.get(message, "parts", [])
    }
  end

  defp agent_text_message(text) do
    %{
      "messageId" => Ash.UUIDv7.generate(),
      "role" => "ROLE_AGENT",
      "parts" => [%{"text" => text}]
    }
  end

  defp build_artifact(%{artifact_name: name, summary: summary, data: data}) do
    %{
      "artifactId" => Ash.UUIDv7.generate(),
      "name" => name,
      "parts" => [
        %{"text" => summary},
        %{"data" => data}
      ]
    }
  end

  defp status_event(task, state, message, final?) do
    status =
      %{
        "state" => Task.state_string(state),
        "timestamp" => DateTime.utc_now() |> DateTime.to_iso8601()
      }
      |> then(fn map -> if message, do: Map.put(map, "message", message), else: map end)

    %{
      "statusUpdate" => %{
        "taskId" => task.id,
        "contextId" => task.context_id,
        "status" => status,
        "final" => final?
      }
    }
  end

  defp artifact_event(task, artifact) do
    %{
      "artifactUpdate" => %{
        "taskId" => task.id,
        "contextId" => task.context_id,
        "artifact" => artifact,
        "append" => false,
        "lastChunk" => true
      }
    }
  end

  defp parse_non_neg_int(n) when is_integer(n) and n >= 0, do: n

  defp parse_non_neg_int(s) when is_binary(s) do
    case Integer.parse(s) do
      {n, ""} when n >= 0 -> n
      _other -> nil
    end
  end

  defp parse_non_neg_int(_other), do: nil

  defp parse_limit(value) do
    case parse_non_neg_int(value) do
      n when is_integer(n) and n in 1..100 -> n
      _other -> 25
    end
  end
end
