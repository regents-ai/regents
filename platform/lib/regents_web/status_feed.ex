defmodule RegentsWeb.StatusFeed do
  @moduledoc """
  Read-only live telemetry client for `regents.sh/status`, backed by the
  independent status mirror at `https://sentinel.regents.sh/status.json`.

  Caches responses in `:regents_public_read_cache` (20s fresh, 10m stale
  fallback with non-blocking refresh) and strictly validates/sanitizes every
  field so upstream anomalies never crash or leak unsafe content onto `regents.sh`.
  """

  require Logger

  @default_url "https://sentinel.regents.sh/status.json"
  @fallback_url "https://sentinel.regents.sh/status"
  @cache_name :regents_public_read_cache
  @cache_key :public_status_feed
  @refresh_key {__MODULE__, :last_refresh_attempt_ms}

  @fresh_ttl_ms 20_000
  @stale_ttl_ms 600_000
  @miss_ttl_ms 5_000
  @refresh_throttle_ms 8_000

  @allowed_statuses ~w(operational degraded outage checking)
  @allowed_bucket_statuses ~w(operational degraded outage no_data)
  @allowed_tones ~w(ok warning critical unknown idle)
  @allowed_service_ids ~w(regents siwa media mobile chainagent)
  @allowed_product_ids ~w(regents siwa keyfleet patchbay techtree autolaunch cloak chainagent)
  @allowed_series_roles ~w(bar line)
  @route_repo "regents-ai/regents"
  @sentinel_repo "regents-ai/fly-sentinel"
  @sha_re ~r/\A[0-9a-f]{40}\z/i
  @route_commit_key {__MODULE__, :route_commit}
  @status_route_paths [
    "platform/lib/regents_web/status_page.ex",
    "platform/lib/regents_web/status_feed.ex",
    "platform/lib/regents_web/status_feedback.ex",
    "platform/lib/regents_web/controllers/public_pages_controller.ex",
    "platform/lib/regents/status_metrics.ex",
    "platform/lib/regents/payment_stream.ex",
    "platform/assets/css/pages/status.css",
    "platform/assets/js/status_board.ts"
  ]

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
    :persistent_term.erase(@route_commit_key)

    if Process.whereis(@cache_name) do
      Cachex.del(@cache_name, @cache_key)
    end

    :ok
  end

  @doc """
  Returns metadata for the most recent commit affecting `regents.sh/status`
  (`%{repo, sha, short_sha, pushed_at, url}`), reading deploy-time
  `STATUS_ROUTE_COMMIT` / `STATUS_ROUTE_PUSHED_AT` environment variables and
  falling back to local `git log` in development.
  """
  @spec route_commit() :: map() | nil
  def route_commit do
    cfg = Application.get_env(:regents, __MODULE__, [])

    case Keyword.fetch(cfg, :route_commit) do
      {:ok, override} ->
        override

      :error ->
        case :persistent_term.get(@route_commit_key, :unset) do
          :unset ->
            value =
              parse_route_commit(
                @route_repo,
                System.get_env("STATUS_ROUTE_COMMIT"),
                System.get_env("STATUS_ROUTE_PUSHED_AT")
              ) || read_git_route_commit()

            :persistent_term.put(@route_commit_key, value)
            value

          cached ->
            cached
        end
    end
  end

  @doc "Validates a repo slug, 40-char commit SHA, and ISO-8601 timestamp into GitHub commit metadata."
  @spec parse_route_commit(String.t(), term(), term()) :: map() | nil
  def parse_route_commit(repo, sha, pushed_at)
      when repo in [@route_repo, @sentinel_repo] and is_binary(sha) and is_binary(pushed_at) do
    sha = sha |> String.trim() |> String.downcase()
    pushed_at = String.trim(pushed_at)

    with true <- Regex.match?(@sha_re, sha),
         {:ok, dt, _offset} <- DateTime.from_iso8601(pushed_at) do
      utc = DateTime.truncate(dt, :second)

      %{
        repo: repo,
        sha: sha,
        short_sha: String.slice(sha, 0, 7),
        pushed_at: DateTime.to_iso8601(utc),
        url: "https://github.com/#{repo}/commit/#{sha}"
      }
    else
      _ -> nil
    end
  end

  def parse_route_commit(_repo, _sha, _pushed_at), do: nil

  defp read_git_route_commit do
    with root when is_binary(root) <- find_git_root(),
         git when is_binary(git) <- System.find_executable("git"),
         {out, 0} <-
           System.cmd(
             "git",
             ["-C", root, "log", "-1", "--format=%H|%cI", "--" | @status_route_paths],
             stderr_to_stdout: true
           ),
         [sha, iso] <- String.split(String.trim(out), "|", parts: 2) do
      parse_route_commit(@route_repo, sha, iso)
    else
      _ -> nil
    end
  end

  defp find_git_root do
    Enum.find([".", ".."], fn dir -> File.exists?(Path.join(dir, ".git")) end)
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
         generated_at: parse_timestamp(payload["generated_at"]),
         window_hours: window_hours,
         services: sanitized_services,
         fleet: parse_fleet(payload["fleet"]),
         charts: parse_charts(payload["charts"]),
         telemetry_services: parse_telemetry_services(payload["telemetry_services"]),
         servers: parse_servers(payload["servers"]),
         databases: parse_databases(payload["databases"]),
         errors: parse_errors(payload["errors"]),
         alerts: parse_alerts(payload["alerts"]),
         releases: parse_releases(payload["releases"]),
         boundary_probes: parse_boundary_probes(payload["boundary_probes"]),
         uptime_calendar: parse_uptime_calendar(payload["uptime_calendar"]),
         trust: parse_trust(payload["trust"]),
         topology: parse_topology(payload["topology"]),
         product_metrics: parse_product_metrics(payload["product_metrics"]),
         route_commit: parse_sentinel_route_commit(payload["route_commit"])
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

  defp parse_fleet(%{} = f) do
    %{
      apps_running: parse_non_neg_int(f["apps_running"], 0),
      apps_total: parse_non_neg_int(f["apps_total"], 0),
      apps_attention: parse_non_neg_int(f["apps_attention"], 0),
      machines_started: parse_non_neg_int(f["machines_started"], 0),
      machines_total: parse_non_neg_int(f["machines_total"], 0),
      databases_ready: parse_non_neg_int(f["databases_ready"], 0),
      databases_total: parse_non_neg_int(f["databases_total"], 0),
      requests_per_second: parse_non_neg_float(f["requests_per_second"], 0.0, 2),
      requests_24h: parse_non_neg_int(f["requests_24h"], 0),
      server_errors_24h: parse_non_neg_int(f["server_errors_24h"], 0),
      not_found_24h: parse_non_neg_int(f["not_found_24h"], 0),
      error_rate_percent: parse_non_neg_float(f["error_rate_percent"], 0.0, 3),
      boundary_ok: parse_non_neg_int(f["boundary_ok"], 0),
      boundary_total: parse_non_neg_int(f["boundary_total"], 0),
      port_watch_ok: f["port_watch_ok"] == true,
      port_watch_apps: parse_non_neg_int(f["port_watch_apps"], 0),
      db_guarded_tables: parse_opt_int(f["db_guarded_tables"]),
      db_guard_triggers: parse_opt_int(f["db_guard_triggers"]),
      tls_min_days: parse_opt_int(f["tls_min_days"]),
      tarpit_blocked_24h: parse_non_neg_int(f["tarpit_blocked_24h"], 0),
      slo_burn_1h: parse_opt_float(f["slo_burn_1h"], 2),
      open_issues: parse_non_neg_int(f["open_issues"], 0),
      unresolved_crashes: parse_non_neg_int(f["unresolved_crashes"], 0)
    }
  end

  defp parse_fleet(_), do: nil

  defp parse_sentinel_route_commit(%{"repo" => @sentinel_repo, "sha" => sha, "pushed_at" => at}) do
    parse_route_commit(@sentinel_repo, sha, at)
  end

  defp parse_sentinel_route_commit(_), do: nil

  defp parse_charts(%{} = c) do
    %{
      until: parse_opt_int(c["until"]),
      cpu_verdict: parse_verdict(c["cpu_verdict"]),
      memory_verdict: parse_verdict(c["memory_verdict"]),
      traffic_verdict: parse_verdict(c["traffic_verdict"]),
      latency_verdict: parse_verdict(c["latency_verdict"]),
      cpu: parse_series_list(c["cpu"]),
      memory: parse_series_list(c["memory"]),
      traffic: parse_series_list(c["traffic"]),
      latency: parse_series_list(c["latency"]),
      status_codes: parse_series_list(c["status_codes"]),
      release_pins: parse_release_pins(c["release_pins"]),
      ranges_7d: parse_ranges_7d(c["ranges_7d"])
    }
  end

  defp parse_charts(_), do: nil

  defp parse_release_pins(list) when is_list(list) do
    list
    |> Enum.take(20)
    |> Enum.flat_map(fn
      %{"app" => app, "version" => ver, "unix" => unix} = pin
      when is_binary(app) and is_integer(ver) and is_integer(unix) ->
        [
          %{
            app: sanitize_text(app, 48),
            version: ver,
            unix: unix,
            out_at: parse_timestamp(pin["out_at"]),
            status: sanitize_text(pin["status"] || "ok", 20),
            summary: sanitize_text(pin["summary"] || "", 80)
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_release_pins(_), do: []

  defp parse_ranges_7d(%{} = r) do
    %{
      until: parse_opt_int(r["until"]),
      cpu: parse_series_list(r["cpu"]),
      memory: parse_series_list(r["memory"]),
      traffic: parse_series_list(r["traffic"]),
      latency: parse_series_list(r["latency"]),
      status_codes: parse_series_list(r["status_codes"])
    }
  end

  defp parse_ranges_7d(_), do: nil

  defp parse_verdict(%{"tone" => tone, "text" => text}) when is_binary(text) do
    %{tone: parse_tone(tone), text: sanitize_text(text, 80)}
  end

  defp parse_verdict(_), do: %{tone: "unknown", text: "Waiting for metrics"}

  defp parse_series_list(list) when is_list(list) do
    list
    |> Enum.take(12)
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%{"name" => name} = s, fallback_idx} when is_binary(name) ->
        [
          %{
            index: parse_non_neg_int(s["index"], fallback_idx),
            key: sanitize_text(s["key"] || name, 40),
            name: sanitize_text(name, 48),
            now: parse_opt_float(s["now"], 3),
            peak: parse_opt_float(s["peak"], 1),
            day: parse_opt_int(s["day"]),
            tone: parse_tone(s["tone"]),
            points: parse_points(s["points"])
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_series_list(_), do: []

  defp parse_points(points) when is_list(points) do
    points
    |> Enum.take(200)
    |> Enum.flat_map(fn
      [at, val] when is_number(at) and is_number(val) and at > 0 and val >= 0 ->
        [[trunc(at), Float.round(val * 1.0, 3)]]

      _ ->
        []
    end)
  end

  defp parse_points(_), do: []

  defp parse_telemetry_services(list) when is_list(list) do
    list
    |> Enum.take(12)
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%{"name" => name} = svc, fallback_idx} when is_binary(name) ->
        req = if is_map(svc["requests"]), do: svc["requests"], else: %{}
        resp = if is_map(svc["response"]), do: svc["response"], else: %{}
        cpu = if is_map(svc["cpu"]), do: svc["cpu"], else: %{}
        mem = if is_map(svc["memory"]), do: svc["memory"], else: %{}
        lim = if is_map(svc["limits"]), do: svc["limits"], else: %{}
        net = if is_map(svc["network"]), do: svc["network"], else: %{}

        [
          %{
            index: parse_non_neg_int(svc["index"], fallback_idx),
            key: sanitize_text(svc["key"] || name, 40),
            name: sanitize_text(name, 48),
            url: sanitize_url(svc["url"]),
            status: parse_tone(svc["status"]),
            regions:
              svc["regions"]
              |> List.wrap()
              |> Enum.take(8)
              |> Enum.map(&sanitize_text(&1, 12))
              |> Enum.reject(&(&1 == "")),
            machines_started: parse_non_neg_int(svc["machines_started"], 0),
            machines_total: parse_non_neg_int(svc["machines_total"], 0),
            machine_size: svc["machine_size"] && sanitize_text(svc["machine_size"], 80),
            requests: %{
              per_second: parse_opt_float(req["per_second"], 3),
              day: parse_non_neg_int(req["day"], 0),
              not_found: parse_non_neg_int(req["not_found"], 0),
              server_errors: parse_non_neg_int(req["server_errors"], 0),
              trend: parse_points(req["trend"])
            },
            response: %{
              p50_ms: parse_opt_float(resp["p50_ms"], 1),
              p95_ms: parse_opt_float(resp["p95_ms"], 1),
              p99_ms: parse_opt_float(resp["p99_ms"], 1),
              edge_p95_ms: parse_opt_float(resp["edge_p95_ms"], 1)
            },
            cpu: %{
              now_percent: parse_opt_float(cpu["now_percent"], 1),
              allowance_now: parse_opt_float(cpu["allowance_now"], 1),
              allowance_peak: parse_opt_float(cpu["allowance_peak"], 1),
              throttled_day: parse_non_neg_float(cpu["throttled_day"], 0.0, 1)
            },
            memory: %{
              used_mb: parse_opt_int(mem["used_mb"]),
              total_mb: parse_opt_int(mem["total_mb"]),
              percent: parse_opt_float(mem["percent"], 1),
              peak_percent: parse_opt_float(mem["peak_percent"], 1),
              change_mb: parse_opt_signed_int(mem["change_mb"])
            },
            limits: %{
              soft: parse_non_neg_int(lim["soft"], 0),
              hard: parse_non_neg_int(lim["hard"], 0)
            },
            network: %{
              in_bps: parse_opt_int(net["in_bps"]),
              out_bps: parse_opt_int(net["out_bps"])
            },
            engine: parse_engine(svc["engine"]),
            notes:
              svc["notes"]
              |> List.wrap()
              |> Enum.take(6)
              |> Enum.map(&sanitize_text(&1, 120))
              |> Enum.reject(&(&1 == "")),
            health_signals: parse_health_signals(svc["health_signals"])
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_telemetry_services(_), do: []

  defp parse_engine(%{} = e) do
    %{
      total_mb: parse_opt_int(e["total_mb"]),
      processes_mb: parse_opt_int(e["processes_mb"]),
      binary_mb: parse_opt_int(e["binary_mb"]),
      ets_mb: parse_opt_int(e["ets_mb"]),
      code_mb: parse_opt_int(e["code_mb"]),
      process_count: parse_opt_int(e["process_count"]),
      run_queue: parse_opt_int(e["run_queue"])
    }
  end

  defp parse_engine(_), do: nil

  defp parse_health_signals(list) when is_list(list) do
    list
    |> Enum.take(24)
    |> Enum.flat_map(fn
      %{"title" => title, "value" => value} = sig when is_binary(title) and is_binary(value) ->
        [
          %{
            title: sanitize_text(title, 80),
            value: sanitize_text(value, 60),
            status: parse_tone(sig["status"]),
            detail: sig["detail"] && sanitize_text(sig["detail"], 80)
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_health_signals(_), do: []

  defp parse_servers(%{"active" => active} = s) when is_list(active) do
    rows =
      active
      |> Enum.take(40)
      |> Enum.flat_map(fn
        %{"name" => name} = r when is_binary(name) ->
          [
            %{
              name: sanitize_text(name, 64),
              state: sanitize_text(r["state"] || "Running", 24),
              regions:
                r["regions"]
                |> List.wrap()
                |> Enum.take(6)
                |> Enum.map(&sanitize_text(&1, 12))
                |> Enum.reject(&(&1 == "")),
              size: sanitize_text(r["size"] || "", 80),
              now: parse_headroom_reading(r["now"]),
              day: parse_headroom_reading(r["day"])
            }
          ]

        _ ->
          []
      end)

    %{active: rows, stopped_count: parse_non_neg_int(s["stopped_count"], 0)}
  end

  defp parse_servers(_), do: %{active: [], stopped_count: 0}

  defp parse_headroom_reading(%{"measure" => measure, "percent" => pct} = r)
       when is_binary(measure) and is_number(pct) and pct >= 0 do
    %{
      measure: sanitize_text(measure, 24),
      percent: Float.round(pct * 1.0, 1),
      tone: parse_tone(r["tone"])
    }
  end

  defp parse_headroom_reading(_), do: nil

  defp parse_databases(list) when is_list(list) do
    list
    |> Enum.take(16)
    |> Enum.flat_map(fn
      %{"name" => name} = db when is_binary(name) ->
        [
          %{
            name: sanitize_text(name, 64),
            status: parse_tone(db["status"]),
            state: sanitize_text(db["state"] || "unknown", 24),
            region: db["region"] && sanitize_text(db["region"], 16),
            attached_count: parse_non_neg_int(db["attached_count"], 0)
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_databases(_), do: []

  defp parse_errors(%{} = e) do
    log_counts =
      e["log_counts_24h"]
      |> List.wrap()
      |> Enum.take(12)
      |> Enum.flat_map(fn
        %{"service" => svc, "count" => count}
        when is_binary(svc) and is_integer(count) and count > 0 ->
          [%{service: sanitize_text(svc, 64), count: count}]

        _ ->
          []
      end)

    open_items =
      e["open_items"]
      |> List.wrap()
      |> Enum.take(20)
      |> Enum.flat_map(fn
        %{"site" => site, "message" => msg} = item when is_binary(site) and is_binary(msg) ->
          [
            %{
              kind: sanitize_text(item["kind"] || "Error", 24),
              site: sanitize_text(site, 64),
              message: sanitize_text(msg, 140),
              since: parse_timestamp(item["since"])
            }
          ]

        _ ->
          []
      end)

    crashes =
      e["crashes"]
      |> List.wrap()
      |> Enum.take(15)
      |> Enum.flat_map(fn
        %{"site" => site, "kind" => kind} = c when is_binary(site) and is_binary(kind) ->
          [
            %{
              site: sanitize_text(site, 64),
              kind: sanitize_text(kind, 64),
              source_function: sanitize_text(c["source_function"] || "", 96),
              status: sanitize_text(c["status"] || "unresolved", 20),
              last_occurrence_at: parse_timestamp(c["last_occurrence_at"])
            }
          ]

        _ ->
          []
      end)

    %{log_counts_24h: log_counts, open_items: open_items, crashes: crashes}
  end

  defp parse_errors(_), do: %{log_counts_24h: [], open_items: [], crashes: []}

  defp parse_alerts(list) when is_list(list) do
    list
    |> Enum.take(25)
    |> Enum.flat_map(fn
      %{"title" => title} = a when is_binary(title) ->
        [
          %{
            at: parse_timestamp(a["at"]),
            severity: sanitize_text(a["severity"] || "warning", 20),
            source: sanitize_text(a["source"] || "Platform", 48),
            title: sanitize_text(title, 150)
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_alerts(_), do: []

  defp parse_releases(list) when is_list(list) do
    list
    |> Enum.take(20)
    |> Enum.flat_map(fn
      %{"app" => app, "version" => ver} = r when is_binary(app) and is_integer(ver) ->
        [
          %{
            app: sanitize_text(app, 64),
            version: ver,
            out_at: parse_timestamp(r["out_at"]),
            status: sanitize_text(r["status"] || "ok", 20),
            summary: sanitize_text(r["summary"] || "", 80)
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_releases(_), do: []

  defp parse_boundary_probes(list) when is_list(list) do
    list
    |> Enum.take(40)
    |> Enum.flat_map(fn
      %{"id" => id} = p when is_binary(id) ->
        [
          %{
            id: sanitize_text(id, 64),
            category: sanitize_text(p["category"] || "boundary", 24),
            service: sanitize_text(p["service"] || "", 48),
            ok: p["ok"] == true,
            status: parse_opt_int(p["status"]),
            latency_ms: parse_non_neg_int(p["latency_ms"], 0)
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_boundary_probes(_), do: []

  defp parse_uptime_calendar(%{"daily" => daily} = cal) when is_list(daily) do
    by_service =
      case cal["by_service"] do
        %{} = map ->
          for {id, cells} <- map, id in @allowed_service_ids and is_list(cells), into: %{} do
            {id, parse_calendar_cells(cells)}
          end

        _ ->
          %{}
      end

    %{
      days: parse_non_neg_int(cal["days"], 90),
      overall_percent: parse_opt_float(cal["overall_percent"], 2),
      daily: parse_calendar_cells(daily),
      by_service: by_service
    }
  end

  defp parse_uptime_calendar(_), do: nil

  defp parse_calendar_cells(cells) do
    cells
    |> Enum.take(90)
    |> Enum.flat_map(fn
      %{"date" => date, "status" => status} = c
      when is_binary(date) and status in @allowed_bucket_statuses ->
        [
          %{
            date: sanitize_text(date, 16),
            status: status,
            uptime_percent: parse_opt_float(c["uptime_percent"], 1),
            operational_hours: parse_non_neg_int(c["operational_hours"], 0),
            total_hours: parse_non_neg_int(c["total_hours"], 0)
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_trust(%{} = t) do
    slo = ensure_map(t["slo_burn"])
    dbl = ensure_map(t["db_latency"])

    %{
      tls_min_days: parse_opt_int(t["tls_min_days"]),
      tls_ok: t["tls_ok"] == true,
      tls_hosts: parse_tls_hosts(t["tls_hosts"]),
      boundary_ok: parse_non_neg_int(t["boundary_ok"], 0),
      boundary_total: parse_non_neg_int(t["boundary_total"], 0),
      port_watch_ok: t["port_watch_ok"] == true,
      port_watch_apps: parse_non_neg_int(t["port_watch_apps"], 0),
      port_watch_violations: parse_non_neg_int(t["port_watch_violations"], 0),
      db_guarded_tables: parse_opt_int(t["db_guarded_tables"]),
      db_guard_triggers: parse_opt_int(t["db_guard_triggers"]),
      db_public_create_schemas: parse_opt_int(t["db_public_create_schemas"]),
      db_listed_unguarded: parse_opt_int(t["db_listed_unguarded"]),
      serious_advisories_open: parse_non_neg_int(t["serious_advisories_open"], 0),
      repos_watched: parse_non_neg_int(t["repos_watched"], 0),
      tarpit_blocked_24h: parse_non_neg_int(t["tarpit_blocked_24h"], 0),
      tarpit_by_service: parse_tarpit_by_service(t["tarpit_by_service"]),
      slo_burn: %{
        status: parse_tone(slo["status"]),
        burn_5m: parse_opt_float(slo["burn_5m"], 2),
        burn_1h: parse_opt_float(slo["burn_1h"], 2),
        burn_6h: parse_opt_float(slo["burn_6h"], 2),
        error_rate_1h_percent: parse_opt_float(slo["error_rate_1h_percent"], 3),
        error_rate_6h_percent: parse_opt_float(slo["error_rate_6h_percent"], 3)
      },
      db_latency: %{
        regents_p95_ms: parse_opt_float(dbl["regents_p95_ms"], 1),
        regents_queue_p95_ms: parse_opt_float(dbl["regents_queue_p95_ms"], 1),
        siwa_p95_ms: parse_opt_float(dbl["siwa_p95_ms"], 1),
        pg_stat_top: parse_pg_stat_top(dbl["pg_stat_top"])
      },
      slow_routes: parse_slow_routes(t["slow_routes"]),
      external_probe: parse_external_probe(ensure_map(t["external_probe"]))
    }
  end

  defp parse_trust(_), do: nil

  defp ensure_map(val) when is_map(val), do: val
  defp ensure_map(_val), do: %{}

  defp parse_tls_hosts(raw) do
    raw
    |> List.wrap()
    |> Enum.take(16)
    |> Enum.flat_map(&parse_tls_host_entry/1)
  end

  defp parse_tls_host_entry(%{"host" => host} = h) when is_binary(host) do
    clean = sanitize_text(host, 64)

    if clean == "" or String.contains?(clean, ".fly.dev") or clean == "[internal-host]" do
      []
    else
      [%{host: clean, days_remaining: parse_opt_int(h["days_remaining"]), ok: h["ok"] == true}]
    end
  end

  defp parse_tls_host_entry(_other), do: []

  defp parse_slow_routes(raw) do
    raw
    |> List.wrap()
    |> Enum.take(8)
    |> Enum.flat_map(fn
      %{"service" => svc, "route" => route} = r when is_binary(svc) and is_binary(route) ->
        [
          %{
            service: sanitize_text(svc, 40),
            route: sanitize_text(route, 80),
            p95_ms: parse_opt_float(r["p95_ms"], 1)
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_pg_stat_top(raw) do
    raw
    |> List.wrap()
    |> Enum.take(8)
    |> Enum.flat_map(fn
      %{"calls" => calls} = q when is_integer(calls) and calls >= 0 ->
        [
          %{
            op: sanitize_text(q["op"] || "SQL", 16),
            tables:
              q["tables"]
              |> List.wrap()
              |> Enum.take(4)
              |> Enum.map(&sanitize_text(&1, 64))
              |> Enum.reject(&(&1 == "")),
            calls: calls,
            mean_ms: parse_opt_float(q["mean_ms"], 2),
            max_ms: parse_opt_float(q["max_ms"], 1),
            total_ms: parse_opt_float(q["total_ms"], 1)
          }
        ]

      _ ->
        []
    end)
  end

  defp parse_tarpit_by_service(raw) do
    raw
    |> List.wrap()
    |> Enum.take(8)
    |> Enum.flat_map(fn
      %{"service" => svc, "count" => count} when is_binary(svc) and is_integer(count) ->
        [%{service: sanitize_text(svc, 40), count: max(count, 0)}]

      _ ->
        []
    end)
  end

  defp parse_external_probe(ext) do
    %{
      active: ext["active"] == true,
      source: ext["source"] && sanitize_text(ext["source"], 40),
      colo: ext["colo"] && sanitize_text(ext["colo"], 16),
      status: sanitize_text(ext["status"] || "unconfigured", 20),
      latency_ms: parse_opt_int(ext["latency_ms"]),
      avg_latency_ms: parse_opt_float(ext["avg_latency_ms"], 1),
      p95_latency_ms: parse_opt_int(ext["p95_latency_ms"]),
      checked_at: parse_timestamp(ext["checked_at"]),
      samples_24h: parse_non_neg_int(ext["samples_24h"], 0),
      colos:
        ext["colos"]
        |> List.wrap()
        |> Enum.take(8)
        |> Enum.map(&sanitize_text(&1, 12))
        |> Enum.reject(&(&1 == ""))
    }
  end

  defp parse_topology(%{"nodes" => nodes, "edges" => edges})
       when is_list(nodes) and is_list(edges) do
    parsed_nodes =
      nodes
      |> Enum.take(16)
      |> Enum.flat_map(fn
        %{"id" => id, "label" => label} = n when is_binary(id) and is_binary(label) ->
          [
            %{
              id: sanitize_text(id, 32),
              label: sanitize_text(label, 48),
              tier: sanitize_text(n["tier"] || "core", 24),
              status: parse_tone(n["status"]),
              machines: sanitize_text(n["machines"] || "—", 32),
              regions:
                n["regions"]
                |> List.wrap()
                |> Enum.take(6)
                |> Enum.map(&sanitize_text(&1, 12))
                |> Enum.reject(&(&1 == "")),
              p95_ms: parse_opt_float(n["p95_ms"], 1),
              rps: parse_opt_float(n["rps"], 2)
            }
          ]

        _ ->
          []
      end)

    parsed_edges =
      edges
      |> Enum.take(24)
      |> Enum.flat_map(fn
        %{"from" => from_id, "to" => to_id} = e when is_binary(from_id) and is_binary(to_id) ->
          [
            %{
              from: sanitize_text(from_id, 32),
              to: sanitize_text(to_id, 32),
              label: sanitize_text(e["label"] || "", 24)
            }
          ]

        _ ->
          []
      end)

    %{nodes: parsed_nodes, edges: parsed_edges}
  end

  defp parse_topology(_), do: nil

  defp parse_product_metrics(%{"days" => days, "products" => products} = pm)
       when is_list(days) and is_list(products) do
    clean_days =
      days
      |> Enum.take(90)
      |> Enum.filter(&(is_binary(&1) and Regex.match?(~r/^\d{4}-\d{2}-\d{2}$/, &1)))

    day_count = length(clean_days)

    parsed_products =
      if day_count == 0 do
        []
      else
        products
        |> Enum.take(12)
        |> Enum.flat_map(&parse_product_metric(&1, day_count))
        |> Enum.uniq_by(& &1.id)
      end

    if parsed_products == [] do
      nil
    else
      %{
        generated_at: parse_timestamp(pm["generated_at"]),
        window_days: day_count,
        days: clean_days,
        products: parsed_products
      }
    end
  end

  defp parse_product_metrics(_), do: nil

  defp parse_product_metric(%{"id" => id, "name" => name, "series" => series} = item, day_count)
       when id in @allowed_product_ids and is_binary(name) and is_list(series) do
    parsed_series =
      series
      |> Enum.take(6)
      |> Enum.with_index()
      |> Enum.flat_map(fn
        {%{"key" => key, "label" => label, "values" => values} = s, idx}
        when is_binary(key) and is_binary(label) and is_list(values) ->
          clean_vals =
            values
            |> Enum.take(day_count)
            |> Enum.map(&parse_non_neg_int(&1, 0))

          padded =
            if length(clean_vals) < day_count do
              List.duplicate(0, day_count - length(clean_vals)) ++ clean_vals
            else
              clean_vals
            end

          role = if s["role"] in @allowed_series_roles, do: s["role"], else: "bar"
          total_90d = Enum.sum(padded)
          total_30d = padded |> Enum.take(-30) |> Enum.sum()

          [
            %{
              index: idx,
              key: sanitize_text(key, 40),
              label: sanitize_text(label, 64),
              role: role,
              values: padded,
              total_30d: total_30d,
              total_90d: total_90d,
              total_all_time: parse_non_neg_int(s["total_all_time"], total_90d)
            }
          ]

        _ ->
          []
      end)

    if parsed_series == [] do
      []
    else
      [
        %{
          id: id,
          name: sanitize_text(name, 48),
          url: sanitize_url(item["url"]),
          north_star: sanitize_text(item["north_star"] || "", 120),
          series: parsed_series
        }
      ]
    end
  end

  defp parse_product_metric(_, _day_count), do: []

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

  defp parse_tone(t) when t in @allowed_tones, do: t
  defp parse_tone(_), do: "unknown"

  defp parse_non_neg_int(v, _default) when is_integer(v) and v >= 0, do: v
  defp parse_non_neg_int(_v, default), do: default

  defp parse_opt_int(v) when is_integer(v) and v >= 0, do: v
  defp parse_opt_int(_), do: nil

  defp parse_opt_signed_int(v) when is_integer(v), do: v
  defp parse_opt_signed_int(_), do: nil

  defp parse_non_neg_float(v, _default, dec) when is_number(v) and v >= 0,
    do: Float.round(v * 1.0, dec)

  defp parse_non_neg_float(_v, default, _dec), do: default

  defp parse_opt_float(v, dec) when is_number(v) and v >= 0, do: Float.round(v * 1.0, dec)
  defp parse_opt_float(_, _dec), do: nil

  defp sanitize_text(value, max_len) when is_binary(value) do
    value
    |> String.replace(~r/\bfdaa:[0-9a-f:]{4,}\b/i, "[private-net]")
    |> String.replace(~r/(?:postgres|postgresql|rediss?):\/\/[^\s"'<>]+/i, "[redacted-uri]")
    |> String.replace(~r/\b[a-z0-9-]+\.fly\.dev\b/i, "[internal-host]")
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
      Task.start(fn -> refresh_remote_cache(opts) end)
    end

    :ok
  end

  defp refresh_remote_cache(opts) do
    case fetch_remote(opts) do
      {:ok, snapshot} ->
        cache_put({:ok, snapshot, System.monotonic_time(:millisecond)}, @stale_ttl_ms)

      :error ->
        :ok
    end
  end

  defp fetch_remote(opts) do
    config = Application.get_env(:regents, __MODULE__, [])
    fetcher = Keyword.get(opts, :fetcher) || Keyword.get(config, :fetcher)

    result =
      if is_function(fetcher, 0) do
        fetcher.()
      else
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
           receive_timeout: 3_000,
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
