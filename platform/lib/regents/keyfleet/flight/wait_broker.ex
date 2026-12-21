defmodule Regents.Keyfleet.Flight.WaitBroker do
  @moduledoc """
  Event-driven zero-polling wakeup broker for Keyfleet Flight Control.

  Powers Vercel Board-style `kf wait <id>` / MCP `keyfleet_flight_wait` /
  decision-unblock listeners across all HA machines: callers register in a
  bounded duplicate OTP `Registry` (`@max_waiters`) and subscribe to
  `Regents.PubSub` (`"keyfleet:flight_wake:<fleet_id>"`) so wakeups fire
  immediately whether the mutating write lands on this Fly machine or a peer.
  Falls back seamlessly to local `Registry.dispatch` when PubSub is not running.
  """

  @registry __MODULE__
  @max_timeout_ms 25_000
  @max_waiters 500

  @doc "Child spec starting the duplicate Registry under `Regents.Keyfleet.Supervisor`."
  def child_spec(_opts) do
    Registry.child_spec(keys: :duplicate, name: @registry)
  end

  @doc "Maximum wait window per call in milliseconds."
  def max_timeout_ms, do: @max_timeout_ms

  @doc "Maximum concurrent waiting callers allowed on one machine."
  def max_waiters, do: @max_waiters

  @doc "PubSub topic carrying cross-node Flight wakeup broadcasts for `fleet_id`."
  def pubsub_topic(fleet_id) when is_binary(fleet_id), do: "keyfleet:flight_wake:#{fleet_id}"

  @doc """
  Notifies every process waiting on `{fleet_id, topic}` (plus fleet-wide `:any`
  listeners) across the cluster with `payload`. No-ops cleanly if neither PubSub
  nor the local broker is started.
  """
  @spec notify(String.t(), String.t() | atom(), map()) :: :ok
  def notify(fleet_id, topic, payload) when is_binary(fleet_id) and is_map(payload) do
    topic_str = to_string(topic)
    msg = {:flight_wake, fleet_id, topic_str, payload}

    cond do
      Process.whereis(Regents.PubSub) != nil ->
        Phoenix.PubSub.broadcast(Regents.PubSub, pubsub_topic(fleet_id), msg)

      Process.whereis(@registry) != nil ->
        Enum.each([{fleet_id, topic_str}, {fleet_id, "any"}], &dispatch_key(&1, msg))

      true ->
        :ok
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
  until `notify/3` fires on `{fleet_id, topic}`. Returns `:timeout` immediately
  if the machine's `@max_waiters` concurrency cap is reached.
  """
  @spec wait(String.t(), String.t() | atom(), pos_integer()) ::
          {:ok, map()} | :timeout
  def wait(fleet_id, topic, timeout_ms \\ 15_000) when is_binary(fleet_id) do
    clamped = timeout_ms |> max(100) |> min(@max_timeout_ms)
    topic_str = to_string(topic)
    key = {fleet_id, topic_str}

    if Process.whereis(@registry) do
      {:ok, _owner} = Registry.register(@registry, key, nil)

      if Registry.count(@registry) > @max_waiters do
        Registry.unregister(@registry, key)
        :timeout
      else
        run_bounded_wait(fleet_id, topic_str, key, clamped)
      end
    else
      :timeout
    end
  end

  defp run_bounded_wait(fleet_id, topic_str, key, clamped) do
    pubsub_topic = pubsub_topic(fleet_id)
    subscribed? = subscribe_pubsub(pubsub_topic)

    try do
      await_matching_wake(fleet_id, topic_str, System.monotonic_time(:millisecond) + clamped)
    after
      if subscribed?, do: Phoenix.PubSub.unsubscribe(Regents.PubSub, pubsub_topic)
      Registry.unregister(@registry, key)
      flush_wakes(fleet_id)
    end
  end

  defp await_matching_wake(fleet_id, topic_str, deadline_ms) do
    remaining = max(deadline_ms - System.monotonic_time(:millisecond), 0)

    receive do
      {:flight_wake, ^fleet_id, matched_topic, payload}
      when topic_str == "any" or matched_topic == topic_str ->
        {:ok, payload}

      {:flight_wake, ^fleet_id, _other_topic, _payload} ->
        await_matching_wake(fleet_id, topic_str, deadline_ms)
    after
      remaining -> :timeout
    end
  end

  defp subscribe_pubsub(topic) do
    if Process.whereis(Regents.PubSub) do
      :ok == Phoenix.PubSub.subscribe(Regents.PubSub, topic)
    else
      false
    end
  end

  defp flush_wakes(fleet_id) do
    receive do
      {:flight_wake, ^fleet_id, _topic, _payload} -> flush_wakes(fleet_id)
    after
      0 -> :ok
    end
  end
end
