defmodule RegentsWeb.StatusFeed do
  @moduledoc """
  Read-only public status client for `regents.sh/status`, backed by the
  independent status mirror at `https://sentinel.regents.sh/status.json`.

  Caches responses in `:regents_public_read_cache` (30s fresh, 10m stale
  fallback with background refresh) and strictly allowlists/sanitizes every
  field so upstream anomalies never crash or leak raw markup onto `regents.sh`.
  """

  require Logger

  @default_url "https://sentinel.regents.sh/status.json"
  @fallback_url "https://sentinel.regents.sh/status"
  @cache_name :regents_public_read_cache
  @cache_key :public_status_feed
  @refresh_key {__MODULE__, :last_refresh_attempt_ms}

  @fresh_ttl_ms 30_000
  @stale_ttl_ms 600_000
  @miss_ttl_ms 5_000
  @refresh_throttle_ms 10_000

  @allowed_statuses ~w(operational degraded outage checking)
  @allowed_bucket_statuses ~w(operational degraded outage no_data)
  @allowed_service_ids ~w(regents siwa media mobile chainagent)

  @doc "Independent fallback status page URL hosted outside `regents.sh`."
  @spec fallback_url() :: String.t()
  def fallback_url, do: @fallback_url

  @doc "Machine-readable public status JSON URL hosted outside `regents.sh`."
  @spec json_url() :: String.t()
  def json_url, do: @default_url

  @doc """
  Reads the sanitized public status snapshot, serving from cache when fresh or
  revalidating asynchronously while serving a recent snapshot when stale.
  """
  @spec read(keyword()) :: {:ok, map()} | {:error, :unavailable}
  def read(opts \\ []) do
    now = System.monotonic_time(:millisecond)

    if Keyword.get(opts, :fresh, false) do
      fetch_and_store(now, opts)
    else
      case cache_get() do
        {:ok, {:ok, snapshot, fetched_at}} when now - fetched_at < @fresh_ttl_ms ->
          {:ok, snapshot}

        {:ok, {:ok, snapshot, fetched_at}} when now - fetched_at < @stale_ttl_ms ->
          maybe_refresh_async(opts)
          {:ok, snapshot}

        {:ok, {:error, failed_at}} when now - failed_at < @miss_ttl_ms ->
          {:error, :unavailable}

        _miss_or_expired ->
          fetch_and_store(now, opts)
      end
    end
  end

  @doc "Clears the cached public status snapshot."
  @spec clear_cache() :: :ok
  def clear_cache do
    :persistent_term.erase(@refresh_key)

    if Process.whereis(@cache_name) do
      Cachex.del(@cache_name, @cache_key)
    end

    :ok
  end

  @doc """
  Validates and sanitizes a decoded JSON payload from Sentinel's `/status.json`.
  Returns `{:ok, snapshot}` or `:error`.
  """
  @spec parse(term()) :: {:ok, map()} | :error
  def parse(%{"status" => status, "services" => services} = payload)
      when status in @allowed_statuses and is_list(services) do
    window_hours =
      case payload["window_hours"] do
        n when is_integer(n) and n in 1..168 -> n
        _ -> 24
      end

    sanitized_services =
      services
      |> Enum.flat_map(&parse_service(&1, window_hours))
      |> Enum.uniq_by(& &1.id)

    if sanitized_services == [] do
      :error
    else
      {:ok,
       %{
         status: status,
         label: overall_label(status),
         checked_at: parse_timestamp(payload["checked_at"]),
         window_hours: window_hours,
         services: sanitized_services
       }}
    end
  end

  def parse(_other), do: :error

  defp parse_service(%{"id" => id, "name" => name, "status" => status} = item, window_hours)
       when id in @allowed_service_ids and is_binary(name) and status in @allowed_statuses do
    history =
      item["history"]
      |> List.wrap()
      |> Enum.take(window_hours)
      |> Enum.flat_map(&parse_bucket/1)

    [
      %{
        id: id,
        name: sanitize_text(name, 64),
        summary: sanitize_text(item["summary"], 140),
        url: sanitize_url(item["url"]),
        status: status,
        label: service_label(status),
        checked_at: parse_timestamp(item["checked_at"]),
        uptime_percent: parse_percent(item["uptime_percent"]),
        history: history
      }
    ]
  end

  defp parse_service(_other, _window_hours), do: []

  defp parse_bucket(%{"hour" => hour, "status" => status})
       when is_binary(hour) and status in @allowed_bucket_statuses do
    case DateTime.from_iso8601(hour) do
      {:ok, dt, 0} -> [%{hour: DateTime.to_iso8601(dt), status: status}]
      _ -> []
    end
  end

  defp parse_bucket(_other), do: []

  defp parse_timestamp(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, 0} -> DateTime.to_iso8601(dt)
      _ -> nil
    end
  end

  defp parse_timestamp(_other), do: nil

  defp parse_percent(value) when is_number(value) and value >= 0 and value <= 100 do
    Float.round(value * 1.0, 1)
  end

  defp parse_percent(_other), do: nil

  defp sanitize_text(value, max_len) when is_binary(value) do
    value
    |> String.replace(~r/[\x00-\x1F\x7F]/u, " ")
    |> String.trim()
    |> String.slice(0, max_len)
  end

  defp sanitize_text(_other, _max_len), do: ""

  defp sanitize_url("https://" <> _rest = url) when byte_size(url) <= 200 do
    case URI.new(url) do
      {:ok, %URI{scheme: "https", host: host}} when is_binary(host) and host != "" ->
        if String.ends_with?(host, ".fly.dev"), do: nil, else: url

      _ ->
        nil
    end
  end

  defp sanitize_url(_other), do: nil

  defp fetch_and_store(now, opts) do
    case fetch_remote(opts) do
      {:ok, snapshot} ->
        cache_put({:ok, snapshot, now}, @stale_ttl_ms)
        {:ok, snapshot}

      :error ->
        cache_put({:error, now}, @miss_ttl_ms)
        {:error, :unavailable}
    end
  end

  defp maybe_refresh_async(opts) do
    now = System.monotonic_time(:millisecond)
    last_attempt = :persistent_term.get(@refresh_key, nil)

    if is_nil(last_attempt) or now - last_attempt >= @refresh_throttle_ms do
      :persistent_term.put(@refresh_key, now)

      Task.start(fn ->
        case fetch_remote(opts) do
          {:ok, snapshot} ->
            cache_put({:ok, snapshot, System.monotonic_time(:millisecond)}, @stale_ttl_ms)

          :error ->
            :ok
        end
      end)
    end

    :ok
  end

  defp fetch_remote(opts) do
    config = Application.get_env(:regents, __MODULE__, [])
    fetcher = Keyword.get(opts, :fetcher) || Keyword.get(config, :fetcher)

    result =
      cond do
        is_function(fetcher, 0) ->
          fetcher.()

        true ->
          url = Keyword.get(opts, :url, Keyword.get(config, :url, @default_url))
          http_get(url)
      end

    case result do
      {:ok, payload} -> parse(payload)
      _other -> :error
    end
  rescue
    error ->
      Logger.warning("public status feed fetch failed: #{Exception.message(error)}")
      :error
  catch
    :exit, _reason -> :error
  end

  defp http_get(nil), do: :error

  defp http_get(url) when is_binary(url) do
    case Req.get(url,
           headers: [
             {"user-agent", "regents-sh-status"},
             {"accept", "application/json"}
           ],
           connect_options: [timeout: 1_500],
           receive_timeout: 2_500,
           retry: false
         ) do
      {:ok, %{status: 200, body: body}} when is_map(body) ->
        {:ok, body}

      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        Jason.decode(body)

      _other ->
        :error
    end
  end

  defp cache_get do
    if Process.whereis(@cache_name) do
      case Cachex.get(@cache_name, @cache_key) do
        {:ok, nil} -> :miss
        {:ok, entry} -> {:ok, entry}
        _ -> :miss
      end
    else
      :miss
    end
  end

  defp cache_put(entry, ttl_ms) do
    if Process.whereis(@cache_name) do
      Cachex.put(@cache_name, @cache_key, entry, ttl: ttl_ms)
    end

    :ok
  end

  defp overall_label("operational"), do: "All systems operational"
  defp overall_label("degraded"), do: "Partial degradation"
  defp overall_label("outage"), do: "Service disruption"
  defp overall_label(_other), do: "Checking systems"

  defp service_label("operational"), do: "Operational"
  defp service_label("degraded"), do: "Degraded"
  defp service_label("outage"), do: "Outage"
  defp service_label(_other), do: "Checking"
end
