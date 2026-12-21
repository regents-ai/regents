defmodule Regents.Autolaunch.ReadCache do
  @moduledoc false
  import Cachex.Spec, only: [expiration: 1, hook: 1]

  @cache :autolaunch_read_cache
  @max_entries 3_000
  @sweep_interval :timer.seconds(30)

  def name, do: @cache
  def max_entries, do: @max_entries
  def started?(cache \\ @cache), do: not is_nil(Process.whereis(cache))

  def child_spec(opts \\ []) do
    cache = Keyword.get(opts, :name, @cache)
    limit = Keyword.get(opts, :max_entries, @max_entries)
    interval = Keyword.get(opts, :interval, @sweep_interval)

    Supervisor.child_spec(
      {Cachex,
       name: cache,
       expiration: expiration(interval: interval),
       hooks: [hook(module: Cachex.Limit.Scheduled, args: {limit, [], []})]},
      id: cache
    )
  end

  def fetch(key, ttl_ms, opts \\ [], loader)
      when is_integer(ttl_ms) and ttl_ms > 0 and is_list(opts) and is_function(loader, 0) do
    cache = Keyword.get(opts, :cache, @cache)
    fresh? = Keyword.get(opts, :fresh, false)

    cond do
      not started?(cache) -> unwrap_loader(loader.())
      fresh? -> fetch_fresh(cache, key, ttl_ms, loader)
      true -> fetch_coalesced(cache, key, ttl_ms, loader)
    end
  end

  def get(key, cache \\ @cache) do
    if started?(cache) do
      case Cachex.get(cache, key) do
        {:ok, nil} -> :miss
        {:ok, value} -> {:ok, value}
        _ -> :miss
      end
    else
      :miss
    end
  end

  def put(key, value, ttl_ms, cache \\ @cache) when is_integer(ttl_ms) and ttl_ms > 0 do
    if started?(cache), do: _ = Cachex.put(cache, key, value, expire: ttl_ms)
    :ok
  end

  def delete(key, cache \\ @cache) do
    if started?(cache), do: _ = Cachex.del(cache, key)
    :ok
  end

  def clear!(cache \\ @cache) do
    if started?(cache), do: Cachex.clear!(cache)
    :ok
  end

  defp fetch_fresh(cache, key, ttl_ms, loader) do
    case loader.() do
      {:ok, value} ->
        _ = Cachex.put(cache, key, value, expire: ttl_ms)
        {:ok, value}

      {:ok, value, :no_cache} ->
        {:ok, value}

      {:error, _reason} = error ->
        error
    end
  end

  defp fetch_coalesced(cache, key, ttl_ms, loader) do
    fallback = fn ->
      case loader.() do
        {:ok, value} -> {:commit, value, expire: ttl_ms}
        {:ok, value, :no_cache} -> {:ignore, {:ok, value}}
        {:error, _reason} = error -> {:ignore, error}
      end
    end

    case Cachex.fetch(cache, key, fallback) do
      {:ok, value} -> {:ok, value}
      {:commit, value} -> {:ok, value}
      {:commit, value, _opts} -> {:ok, value}
      {:ignore, result} -> result
      {:error, _reason} -> unwrap_loader(loader.())
    end
  rescue
    _ -> unwrap_loader(loader.())
  catch
    :exit, _ -> unwrap_loader(loader.())
  end

  defp unwrap_loader({:ok, value, :no_cache}), do: {:ok, value}
  defp unwrap_loader(result), do: result
end
