defmodule Regents.Keyfleet.Flight.WaitBroker do
  @moduledoc """
  Event-driven zero-polling wakeup broker for Keyfleet Flight Control.

  Powers Vercel Board-style `kf wait <id>` / MCP `keyfleet_flight_wait` /
  decision-unblock listeners: callers register in a duplicate OTP `Registry`
  under `{fleet_id, topic}` and block cleanly until a matching state transition,
  decision answer, steer note, or lease release arrives (or `timeout_ms` elapses).
  """

  @registry __MODULE__
  @max_timeout_ms 25_000

  @doc "Child spec starting the duplicate Registry under `Regents.Keyfleet.Supervisor`."
  def child_spec(_opts) do
    Registry.child_spec(keys: :duplicate, name: @registry)
  end

  @doc "Maximum wait window per call in milliseconds."
  def max_timeout_ms, do: @max_timeout_ms

  @doc """
  Notifies every process waiting on `{fleet_id, topic}` (plus fleet-wide `:any`
  listeners) with `payload`. No-ops cleanly if the broker is not started.
  """
  @spec notify(String.t(), String.t() | atom(), map()) :: :ok
  def notify(fleet_id, topic, payload) when is_binary(fleet_id) and is_map(payload) do
    if Process.whereis(@registry) do
      topic_str = to_string(topic)
      msg = {:flight_wake, fleet_id, topic_str, payload}

      Enum.each([{fleet_id, topic_str}, {fleet_id, "any"}], &dispatch_key(&1, msg))
    end

    :ok
  end

  defp dispatch_key(key, msg) do
    Registry.dispatch(@registry, key, fn entries ->
      Enum.each(entries, fn {pid, _val} -> send(pid, msg) end)
    end)
  end

  @doc """
  Blocks the calling process for up to `timeout_ms` (clamped to `#{@max_timeout_ms}ms`)
  until `notify/3` fires on `{fleet_id, topic}`.
  """
  @spec wait(String.t(), String.t() | atom(), pos_integer()) ::
          {:ok, map()} | :timeout
  def wait(fleet_id, topic, timeout_ms \\ 15_000) when is_binary(fleet_id) do
    clamped = timeout_ms |> max(100) |> min(@max_timeout_ms)
    key = {fleet_id, to_string(topic)}

    if Process.whereis(@registry) do
      {:ok, _owner} = Registry.register(@registry, key, nil)

      try do
        receive do
          {:flight_wake, ^fleet_id, _matched_topic, payload} -> {:ok, payload}
        after
          clamped -> :timeout
        end
      after
        Registry.unregister(@registry, key)
      end
    else
      :timeout
    end
  end
end
