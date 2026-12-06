defmodule Regents.Runtime do
  @moduledoc """
  Single runtime-availability boundary for optional boot processes (`Regents.Repo`,
  `Regents.PubSub`, `Regents.RateLimiter`, and named product caches/supervisors).

  Replaces scattered `Process.whereis/1` guards across domain and web modules so
  optional-boot behavior (such as `--no-start` Mix tasks, read-only venues, and
  offline test runs) is checked through one explicit adapter.
  """

  @doc "Returns true when `Regents.Repo` is started and registered."
  @spec repo_started?() :: boolean()
  def repo_started?, do: process_started?(Regents.Repo)

  @doc "Returns true when `Regents.PubSub` is started and registered."
  @spec pubsub_started?() :: boolean()
  def pubsub_started?, do: process_started?(Regents.PubSub)

  @doc "Returns true when `Regents.RateLimiter` is started and registered."
  @spec rate_limiter_started?() :: boolean()
  def rate_limiter_started?, do: process_started?(Regents.RateLimiter)

  @doc "Returns true when the named process is registered and alive."
  @spec process_started?(atom()) :: boolean()
  def process_started?(name) when is_atom(name), do: is_pid(Process.whereis(name))

  @doc "Returns the PID registered under `name`, or `nil` if not started."
  @spec whereis(atom()) :: pid() | nil
  def whereis(name) when is_atom(name), do: Process.whereis(name)

  @doc "Broadcasts `message` on `topic` via `Regents.PubSub` if PubSub is started."
  @spec broadcast(binary(), term()) :: :ok | {:error, term()}
  def broadcast(topic, message) when is_binary(topic) do
    if pubsub_started?() do
      Phoenix.PubSub.broadcast(Regents.PubSub, topic, message)
    else
      :ok
    end
  end

  @doc "Broadcasts `message` locally on `topic` via `Regents.PubSub` if PubSub is started."
  @spec local_broadcast(binary(), term()) :: :ok | {:error, term()}
  def local_broadcast(topic, message) when is_binary(topic) do
    if pubsub_started?() do
      Phoenix.PubSub.local_broadcast(Regents.PubSub, topic, message)
    else
      :ok
    end
  end

  @doc "Subscribes the caller to `topic` via `Regents.PubSub` if PubSub is started."
  @spec subscribe(binary()) :: :ok | {:error, term()}
  def subscribe(topic) when is_binary(topic) do
    if pubsub_started?() do
      Phoenix.PubSub.subscribe(Regents.PubSub, topic)
    else
      :ok
    end
  end
end
