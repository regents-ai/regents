defmodule Regents.Keyfleet.Fleets.Cache do
  @moduledoc """
  Bounded, single-flight Cachex read cache for `Regents.Keyfleet.Fleets` records
  and the public catalog, so rendering pages that build hundreds of fleet/key
  links does not issue hundreds of identical database queries per request or
  stampede on expiry.

  Only persisted fleet records and non-empty public catalog lists are cached
  (never unknown ids), bounded by `Cachex.Limit.Scheduled` and periodic TTL
  expiration. Any fleet write clears the affected entry and catalog immediately
  on this node and broadcasts invalidation over `Regents.PubSub` for peer nodes.
  Set `config :regents, :fleets_cache_ttl_ms, 0` to bypass caching (used in
  sandboxed tests).
  """
  use GenServer

  @cache :keyfleet_fleets_cache
  @topic "keyfleet:fleets_cache"
  @default_ttl_ms 30_000

  @doc "Cachex cache name supervised by `Regents.Keyfleet.Supervisor`."
  def cache, do: @cache

  def start_link(_options), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Reads `fleet_id` from cache when fresh, otherwise runs `loader` once (coalesced) and caches persisted records."
  def fetch_fleet(fleet_id, loader) when is_binary(fleet_id) and is_function(loader, 0) do
    case ttl_ms() do
      ttl when ttl > 0 ->
        if cache_ready?() do
          read_or_load_fleet(fleet_id, loader, ttl)
        else
          loader.()
        end

      _disabled ->
        loader.()
    end
  end

  @doc "Reads the public fleet rows from cache when fresh, otherwise runs `loader` once (coalesced) and caches non-empty lists."
  def fetch_catalog(loader) when is_function(loader, 0) do
    case ttl_ms() do
      ttl when ttl > 0 ->
        if cache_ready?() do
          read_or_load_catalog(loader, ttl)
        else
          loader.()
        end

      _disabled ->
        loader.()
    end
  end

  @doc "Clears `fleet_id` and the public catalog immediately on this node and notifies peers."
  def invalidate(fleet_id) when is_binary(fleet_id) do
    delete_fleet(fleet_id)
    broadcast({:invalidate_fleet, fleet_id})
    :ok
  end

  @doc "Clears every cached fleet entry on this node and notifies peers."
  def invalidate_all do
    delete_all()
    broadcast(:invalidate_all)
    :ok
  end

  @impl GenServer
  def init(nil) do
    :ok = Phoenix.PubSub.subscribe(Regents.PubSub, @topic)
    {:ok, nil}
  end

  @impl GenServer
  def handle_info({:invalidate_fleet, fleet_id}, state) do
    delete_fleet(fleet_id)
    {:noreply, state}
  end

  def handle_info(
        %Phoenix.Socket.Broadcast{
          topic: @topic,
          event: "invalidate",
          payload: %Ash.Notifier.Notification{data: %{id: fleet_id}}
        },
        state
      )
      when is_binary(fleet_id) do
    delete_fleet(fleet_id)
    {:noreply, state}
  end

  def handle_info(:invalidate_all, state) do
    delete_all()
    {:noreply, state}
  end

  defp read_or_load_fleet(fleet_id, loader, ttl) do
    @cache
    |> Cachex.fetch({:fleet, fleet_id}, fn _key -> commit_fleet(fleet_id, loader.(), ttl) end)
    |> unwrap_fetch(loader)
  end

  defp read_or_load_catalog(loader, ttl) do
    @cache
    |> Cachex.fetch(:public_catalog, fn _key -> commit_catalog(loader.(), ttl) end)
    |> unwrap_fetch(loader)
  end

  defp commit_fleet(fleet_id, %{__struct__: _, id: fleet_id} = fleet, ttl),
    do: {:commit, fleet, expire: ttl}

  defp commit_fleet(_fleet_id, other, _ttl), do: {:ignore, other}

  defp commit_catalog([_ | _] = rows, ttl), do: {:commit, rows, expire: ttl}
  defp commit_catalog(other, _ttl), do: {:ignore, other}

  defp unwrap_fetch({:ok, value}, _loader), do: value
  defp unwrap_fetch({:commit, value, _opts}, _loader), do: value
  defp unwrap_fetch({:commit, value}, _loader), do: value
  defp unwrap_fetch({:ignore, value}, _loader), do: value
  defp unwrap_fetch({:error, _reason}, loader), do: loader.()

  defp delete_fleet(fleet_id) do
    if cache_ready?() do
      _ = Cachex.del(@cache, {:fleet, fleet_id})
      _ = Cachex.del(@cache, :public_catalog)
    end
  end

  defp delete_all do
    if cache_ready?(), do: _ = Cachex.clear(@cache)
  end

  defp broadcast(message) do
    if Process.whereis(Regents.PubSub) != nil do
      Phoenix.PubSub.broadcast(Regents.PubSub, @topic, message)
    end
  end

  defp cache_ready?, do: Process.whereis(@cache) != nil
  defp ttl_ms, do: Application.get_env(:regents, :fleets_cache_ttl_ms, @default_ttl_ms)
end
