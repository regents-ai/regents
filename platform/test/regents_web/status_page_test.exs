defmodule RegentsWeb.StatusPageTest do
  use ExUnit.Case, async: false

  import Plug.Test

  alias RegentsWeb.{Endpoint, PublicDocuments, StatusFeed}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter),
      do: start_supervised!(Regents.RateLimiter)

    unless Process.whereis(:regents_public_read_cache),
      do: start_supervised!({Cachex, name: :regents_public_read_cache})

    unless Process.whereis(Endpoint),
      do: start_supervised!({Endpoint, server: false})

    :ok
  end

  setup do
    original = Application.get_env(:regents, StatusFeed)
    StatusFeed.clear_cache()

    on_exit(fn ->
      StatusFeed.clear_cache()

      if original == nil do
        Application.delete_env(:regents, StatusFeed)
      else
        Application.put_env(:regents, StatusFeed, original)
      end
    end)

    :ok
  end

  test "GET /status renders full live telemetry, 24h graphs, headroom, scrubbed errors, and Company nav" do
    now_hour = ~U[2026-12-07 17:00:00Z]
    now_unix = DateTime.to_unix(now_hour)

    history =
      for offset <- 23..0//-1 do
        %{
          "hour" => DateTime.add(now_hour, -offset * 3_600, :second) |> DateTime.to_iso8601(),
          "status" => "operational"
        }
      end

    trend = [[now_unix - 1200, 12.5], [now_unix - 600, 18.2], [now_unix, 15.0]]
    calls = :counters.new(1, [:atomics])

    payload = %{
      "status" => "operational",
      "label" => "All systems operational",
      "checked_at" => "2026-12-07T17:12:00Z",
      "generated_at" => "2026-12-07T17:12:02Z",
      "window_hours" => 24,
      "services" => [
        %{
          "id" => "regents",
          "name" => "Regents",
          "summary" => "Web platform, Keyfleet, Patchbay, Techtree, and Autolaunch",
          "url" => "https://regents.sh",
          "status" => "operational",
          "uptime_percent" => 100.0,
          "history" => history
        },
        %{
          "id" => "siwa",
          "name" => "SIWA",
          "summary" => "Sign-in and agent verification",
          "url" => "https://siwa.regents.sh",
          "status" => "operational",
          "uptime_percent" => 100.0,
          "history" => history
        },
        %{
          "id" => "media",
          "name" => "Media",
          "summary" => "Media and asset delivery",
          "url" => "https://media.regents.sh",
          "status" => "operational",
          "uptime_percent" => 100.0,
          "history" => history
        },
        %{
          "id" => "mobile",
          "name" => "Mobile API",
          "summary" => "Regents for iPhone API",
          "url" => "https://regents-mobile-server.fly.dev",
          "status" => "operational",
          "uptime_percent" => 100.0,
          "history" => history
        },
        %{
          "id" => "chainagent",
          "name" => "Chainagent",
          "summary" => "Chainagent web service",
          "url" => "https://chainagent.ai",
          "status" => "operational",
          "uptime_percent" => 100.0,
          "history" => history
        }
      ],
      "fleet" => %{
        "apps_running" => 20,
        "apps_total" => 27,
        "apps_attention" => 0,
        "machines_started" => 23,
        "machines_total" => 25,
        "databases_ready" => 5,
        "databases_total" => 5,
        "requests_per_second" => 8.15,
        "requests_24h" => 174_905,
        "server_errors_24h" => 1,
        "not_found_24h" => 410,
        "error_rate_percent" => 0.001,
        "boundary_ok" => 20,
        "boundary_total" => 20,
        "db_guarded_tables" => 62,
        "db_guard_triggers" => 116,
        "open_issues" => 1,
        "unresolved_crashes" => 0
      },
      "charts" => %{
        "until" => now_unix,
        "cpu_verdict" => %{"tone" => "ok", "text" => "All under 80%"},
        "memory_verdict" => %{"tone" => "ok", "text" => "All under 75%"},
        "traffic_verdict" => %{"tone" => "ok", "text" => "8.15 req/s live"},
        "cpu" => [
          %{
            "index" => 0,
            "key" => "platform",
            "name" => "Regents",
            "now" => 15.0,
            "tone" => "ok",
            "points" => trend
          }
        ],
        "memory" => [
          %{
            "index" => 0,
            "key" => "platform",
            "name" => "Regents",
            "now" => 42.0,
            "tone" => "ok",
            "points" => trend
          }
        ],
        "traffic" => [
          %{
            "index" => 0,
            "key" => "platform",
            "name" => "Regents",
            "now" => 7.68,
            "day" => 130_279,
            "tone" => "ok",
            "points" => trend
          }
        ]
      },
      "telemetry_services" => [
        %{
          "index" => 0,
          "key" => "platform",
          "name" => "Regents",
          "url" => "https://regents.sh",
          "status" => "ok",
          "regions" => ["ewr"],
          "machines_started" => 1,
          "machines_total" => 1,
          "machine_size" => "1 × performance 2 CPU · 4 GB",
          "requests" => %{
            "per_second" => 7.68,
            "day" => 130_279,
            "not_found" => 320,
            "server_errors" => 1,
            "trend" => trend
          },
          "response" => %{
            "p50_ms" => 4.4,
            "p95_ms" => 63.8,
            "p99_ms" => 140.2,
            "edge_p95_ms" => 88.1
          },
          "cpu" => %{
            "now_percent" => 14.0,
            "allowance_now" => 15.0,
            "allowance_peak" => 40.0,
            "throttled_day" => 0
          },
          "memory" => %{
            "used_mb" => 1680,
            "total_mb" => 4096,
            "percent" => 41.0,
            "peak_percent" => 45.0,
            "change_mb" => 12
          },
          "limits" => %{"soft" => 0, "hard" => 0},
          "network" => %{"in_bps" => 48_000, "out_bps" => 240_000},
          "engine" => %{
            "total_mb" => 280,
            "processes_mb" => 90,
            "binary_mb" => 24,
            "ets_mb" => 48,
            "code_mb" => 70,
            "process_count" => 1120,
            "run_queue" => 0
          },
          "notes" => [],
          "health_signals" => [
            %{"title" => "Wait for a database connection", "value" => "1.2 ms", "status" => "ok"}
          ]
        }
      ],
      "servers" => %{
        "active" => [
          %{
            "name" => "Regents",
            "state" => "Running",
            "regions" => ["ewr"],
            "size" => "1 × performance 2 CPU · 4 GB",
            "now" => %{"measure" => "Memory", "percent" => 41.0, "tone" => "ok"},
            "day" => %{"measure" => "Memory", "percent" => 45.0, "tone" => "ok"}
          }
        ],
        "stopped_count" => 7
      },
      "databases" => [
        %{
          "name" => "regents-platform-prod",
          "status" => "ok",
          "state" => "ready",
          "region" => "iad",
          "attached_count" => 6
        }
      ],
      "errors" => %{
        "log_counts_24h" => [%{"service" => "Regents", "count" => 24}],
        "open_items" => [
          %{
            "kind" => "Error",
            "site" => "Regents",
            "message" => "timeout on fdaa:4c:ea45::2 postgres://u:p@db/x",
            "since" => "2026-12-07T16:10:00Z"
          }
        ],
        "crashes" => [
          %{
            "site" => "regents.sh",
            "kind" => "RuntimeError",
            "source_function" => "RegentsWeb.VisitLog.first_arrival/2",
            "status" => "resolved",
            "last_occurrence_at" => "2026-12-05T21:55:40Z"
          }
        ]
      },
      "alerts" => [
        %{
          "at" => "2026-12-07T08:17:00Z",
          "severity" => "recovered",
          "source" => "Database",
          "title" => "Recovered after 26 min"
        }
      ],
      "releases" => [
        %{
          "app" => "Regents",
          "version" => 589,
          "out_at" => "2026-12-07T17:11:59Z",
          "status" => "ok",
          "summary" => "nothing new"
        }
      ],
      "boundary_probes" => [
        %{
          "id" => "regents:home",
          "service" => "Regents",
          "ok" => true,
          "status" => 200,
          "latency_ms" => 18
        }
      ]
    }

    Application.put_env(:regents, StatusFeed,
      fetcher: fn ->
        :counters.add(calls, 1, 1)
        {:ok, payload}
      end
    )

    conn = Endpoint.call(conn(:get, "/status"), Endpoint.init([]))
    assert conn.status == 200
    body = conn.resp_body

    conn2 = Endpoint.call(conn(:get, "/status"), Endpoint.init([]))
    assert conn2.status == 200
    assert :counters.get(calls, 1) == 1

    assert body =~ ~s(data-brand="platform")
    assert body =~ "All systems operational"
    assert body =~ "174,905"
    assert body =~ "status-cpu-chart"
    assert body =~ "status-memory-chart"
    assert body =~ "status-traffic-chart"
    assert body =~ "Server Headroom"
    assert body =~ "Wait for a database connection"
    assert body =~ "regents-platform-prod"
    assert body =~ "regents:home · 18ms"
    assert body =~ "RegentsWeb.VisitLog.first_arrival/2"
    assert body =~ "v589"

    # Sanitization: private IPs, connection URIs, and .fly.dev URLs never render.
    refute body =~ "fdaa:4c:ea45::2"
    refute body =~ "postgres://"
    refute body =~ ".fly.dev"

    doc = Floki.parse_document!(body)
    company_links = Floki.find(doc, "#menu-reading .menu__column--span a.menu__link")
    company_hrefs = Floki.attribute(company_links, "href")
    assert "/status" in company_hrefs
    assert "/changelog" in company_hrefs

    labs_links = Floki.find(doc, "#menu-reading .menu__column--tint a.menu__link")
    assert Floki.attribute(labs_links, "href") == ["/about"]
    assert PublicDocuments.sitemap() =~ "/status</loc>"
  end

  test "GET /status degrades cleanly when Sentinel is unreachable" do
    Application.put_env(:regents, StatusFeed, fetcher: fn -> :error end)

    conn = Endpoint.call(conn(:get, "/status"), Endpoint.init([]))
    assert conn.status == 200
    assert conn.resp_body =~ "Live telemetry feed temporarily unavailable"
    assert conn.resp_body =~ "https://sentinel.regents.sh/status"
  end
end
