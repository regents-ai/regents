defmodule Regents.Keyfleet.Flight.LeaseReaper do
  @moduledoc """
  OTP background sweeper for Keyfleet Flight Control.

  Every 30 seconds (when `Regents.Runtime.repo_started?/0` is true):
  1. Releases expired Board-style `WorkUnit` claim leases so crashed or sleeping
     agents never wedge a fleet queue, notifying `WaitBroker` so waiting workers
     can claim immediately.
  2. Auto-resolves open `DecisionRequest`s whose `auto_resolve_at` deadline has
     passed and that declared a safe `default_option_id`.
  """
  use GenServer

  require Logger

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Keyfleet.Flight
  alias Regents.Keyfleet.Flight.WaitBroker

  @interval_ms :timer.seconds(30)
  @sys %SystemActor{}

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Runs one deterministic sweep immediately (used by tests and diagnostics)."
  @spec sweep_now() :: %{
          reaped_leases: non_neg_integer(),
          auto_resolved_decisions: non_neg_integer()
        }
  def sweep_now do
    if Regents.Runtime.repo_started?() and not Regents.read_only?() do
      %{
        reaped_leases: reap_expired_leases(),
        auto_resolved_decisions: auto_resolve_due_decisions()
      }
    else
      %{reaped_leases: 0, auto_resolved_decisions: 0}
    end
  end

  @impl true
  def init(opts) do
    interval = Keyword.get(opts, :interval_ms, @interval_ms)
    schedule(interval)
    {:ok, %{interval_ms: interval}}
  end

  @impl true
  def handle_info(:sweep, state) do
    try do
      sweep_now()
    rescue
      error ->
        Logger.warning("Keyfleet Flight LeaseReaper sweep failed: #{Exception.message(error)}")
    end

    schedule(state.interval_ms)
    {:noreply, state}
  end

  def handle_info(_other, state), do: {:noreply, state}

  defp schedule(interval_ms), do: Process.send_after(self(), :sweep, interval_ms)

  defp reap_expired_leases do
    case Flight.list_expired_leases(actor: @sys) do
      {:ok, units} -> Enum.count(units, &reap_unit/1)
      {:error, _reason} -> 0
    end
  end

  defp reap_unit(unit) do
    case Flight.reap_expired_lease(unit, %{}, actor: @sys) do
      {:ok, released} ->
        WaitBroker.notify(released.fleet_id, released.id, %{
          event: "lease_expired",
          work_unit_id: released.id
        })

        true

      {:error, _reason} ->
        false
    end
  end

  defp auto_resolve_due_decisions do
    case Flight.list_due_decisions(actor: @sys) do
      {:ok, decisions} -> Enum.count(decisions, &resolve_decision/1)
      {:error, _reason} -> 0
    end
  end

  defp resolve_decision(decision) do
    case Flight.auto_resolve_decision(decision, %{}, actor: @sys) do
      {:ok, resolved} ->
        payload = %{
          event: "decision_auto_resolved",
          decision_id: resolved.id,
          chosen_option_id: resolved.chosen_option_id
        }

        WaitBroker.notify(resolved.fleet_id, resolved.id, payload)
        notify_linked_unit(resolved, payload)
        true

      {:error, _reason} ->
        false
    end
  end

  defp notify_linked_unit(%{work_unit_id: nil}, _payload), do: :ok

  defp notify_linked_unit(%{fleet_id: fleet_id, work_unit_id: unit_id}, payload),
    do: WaitBroker.notify(fleet_id, unit_id, payload)
end
