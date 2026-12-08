defmodule Regents.Keyfleet.Flight.GraphSync do
  @moduledoc """
  Bi-directional ActiveGraph mirror for Keyfleet Flight Control.

  Promotes durable shipped `WorkUnit`s (as ActiveGraph `task` items) or ruled-out
  `dead_end` units (as native ActiveGraph `dead_end` items) into the fleet's
  permanent ActiveGraph ledger, storing the returned `graph_item_id` on the
  `WorkUnit`. Degrades gracefully to `{:ok, :graph_offline}` if the fleet's
  ActiveGraph daemon is not configured or unreachable, so live Flight Control
  never stalls.
  """

  alias Regents.Keyfleet.{Flight, Graph, Keys}
  alias Regents.Keyfleet.Flight.WorkUnit

  @doc """
  Mirrors `unit` into the fleet's ActiveGraph workspace if it does not yet carry
  a `graph_item_id`. Returns `{:ok, updated_unit}` or `{:ok, :graph_offline}`.
  """
  @spec sync(WorkUnit.t(), term()) :: {:ok, WorkUnit.t() | :graph_offline} | {:error, term()}
  def sync(%WorkUnit{graph_item_id: existing} = unit, _actor)
      when is_binary(existing) and existing != "",
      do: {:ok, unit}

  def sync(%WorkUnit{} = unit, actor) do
    case resolve_key(actor, unit.fleet_id) do
      nil ->
        {:ok, :graph_offline}

      key ->
        command_id = "flight-sync-#{unit.id}"
        authority = Graph.Authority.workspace_command(actor, key, command_id)
        payload = build_graph_payload(unit, command_id)

        case Graph.Client.command(unit.fleet_id, "object.create", payload, authority) do
          {:ok, %{"id" => item_id}} when is_binary(item_id) and item_id != "" ->
            Flight.link_work_unit_graph_item(unit, %{graph_item_id: item_id}, actor: actor)

          {:error, :unavailable} ->
            {:ok, :graph_offline}

          {:error, _reason} ->
            {:ok, :graph_offline}

          _other ->
            {:ok, :graph_offline}
        end
    end
  end

  defp resolve_key(actor, fleet_id) do
    case Keys.identity(actor, fleet_id) do
      %{token_id: key} when is_integer(key) -> key
      _other -> nil
    end
  end

  defp build_graph_payload(%WorkUnit{stage: :dead_end} = unit, command_id) do
    %{
      "command_id" => command_id,
      "project" => unit.project || "general",
      "type" => "dead_end",
      "data" => %{
        "title" => String.slice(unit.title, 0, 120),
        "what_was_tried" => unit.summary || unit.title,
        "why_it_failed" => unit.dead_end_reason || "Marked as dead end in Flight Control."
      }
    }
  end

  defp build_graph_payload(%WorkUnit{} = unit, command_id) do
    progress =
      case unit.stage do
        :shipped -> "done"
        :review -> "done"
        :approve -> "done"
        :execute -> "doing"
        _other -> "todo"
      end

    %{
      "command_id" => command_id,
      "project" => unit.project || "general",
      "type" => "task",
      "data" => %{
        "title" => String.slice(unit.title, 0, 120),
        "progress" => progress,
        "deliverable" => unit.summary || "Synced from Flight Control unit #{unit.id}"
      }
    }
  end
end
