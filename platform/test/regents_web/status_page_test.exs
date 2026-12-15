defmodule RegentsWeb.StatusPageTest do
  use ExUnit.Case, async: false

  import Plug.Test

  alias RegentsWeb.{Endpoint, PublicDocuments, StatusFeed, StatusFeedback}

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
    original_feedback = Application.get_env(:regents, StatusFeedback)
    StatusFeed.clear_cache()

    on_exit(fn ->
      StatusFeed.clear_cache()

      if original == nil do
        Application.delete_env(:regents, StatusFeed)
      else
        Application.put_env(:regents, StatusFeed, original)
      end

      if original_feedback == nil do
        Application.delete_env(:regents, StatusFeedback)
      else
        Application.put_env(:regents, StatusFeedback, original_feedback)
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
        ],
        "latency_verdict" => %{"tone" => "ok", "text" => "Peak p95 63.8 ms"},
        "latency" => [
          %{
            "index" => 0,
            "key" => "platform",
            "name" => "Regents",
            "now" => 63.8,
            "tone" => "ok",
            "points" => trend
          }
        ],
        "status_codes" => [
          %{
            "index" => 0,
            "key" => "2xx",
            "name" => "2xx/3xx",
            "now" => 7.6,
            "day" => 130_000,
            "tone" => "ok",
            "points" => trend
          },
          %{
            "index" => 1,
            "key" => "4xx",
            "name" => "4xx",
            "now" => 0.08,
            "day" => 278,
            "tone" => "ok",
            "points" => trend
          },
          %{
            "index" => 2,
            "key" => "5xx",
            "name" => "5xx",
            "now" => 0.0,
            "day" => 1,
            "tone" => "ok",
            "points" => trend
          }
        ],
        "release_pins" => [
          %{
            "app" => "Regents",
            "version" => 589,
            "unix" => now_unix - 600,
            "out_at" => "2026-12-07T17:00:00Z",
            "status" => "ok",
            "summary" => "nothing new"
          }
        ]
      },
      "uptime_calendar" => %{
        "days" => 90,
        "overall_percent" => 100.0,
        "daily" => [
          %{
            "date" => "2026-12-07",
            "status" => "operational",
            "uptime_percent" => 100.0,
            "hours" => 24
          }
        ],
        "by_service" => %{
          "regents" => [
            %{
              "date" => "2026-12-07",
              "status" => "operational",
              "uptime_percent" => 100.0,
              "hours" => 24
            }
          ]
        }
      },
      "trust" => %{
        "tls_min_days" => 33,
        "tls_ok" => true,
        "tls_hosts" => [%{"host" => "regents.sh", "days_remaining" => 33, "ok" => true}],
        "boundary_ok" => 30,
        "boundary_total" => 30,
        "port_watch_ok" => true,
        "port_watch_apps" => 21,
        "port_watch_violations" => 0,
        "db_guarded_tables" => 62,
        "db_guard_triggers" => 116,
        "db_public_create_schemas" => 0,
        "db_listed_unguarded" => 0,
        "serious_advisories_open" => 0,
        "repos_watched" => 27,
        "tarpit_blocked_24h" => 12,
        "slo_burn" => %{"status" => "ok", "burn_1h" => 0.2, "burn_6h" => 0.51},
        "db_latency" => %{"regents_p95_ms" => 9.5, "siwa_p95_ms" => 7.4},
        "slow_routes" => [%{"service" => "Regents", "route" => "/status", "p95_ms" => 22.0}],
        "external_probe" => %{"active" => false, "status" => "ok"}
      },
      "topology" => %{
        "nodes" => [
          %{
            "id" => "edge",
            "label" => "Fly Anycast Edge",
            "tier" => 0,
            "kind" => "edge",
            "status" => "ok",
            "machines" => "global",
            "regions" => ["global"],
            "rps" => 8.15,
            "p95_ms" => 88.1
          },
          %{
            "id" => "regents",
            "label" => "Regents Web",
            "tier" => 1,
            "kind" => "web",
            "status" => "ok",
            "machines" => "1/1",
            "regions" => ["ewr"],
            "rps" => 7.68,
            "p95_ms" => 63.8
          }
        ],
        "edges" => [%{"from" => "edge", "to" => "regents", "label" => "HTTPS"}]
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
      ],
      "product_metrics" => %{
        "generated_at" => "2026-12-07T17:12:02Z",
        "window_days" => 3,
        "days" => ["2026-12-05", "2026-12-06", "2026-12-07"],
        "products" => [
          %{
            "id" => "keyfleet",
            "name" => "Keyfleet",
            "url" => "https://regents.sh/keyfleet",
            "north_star" => "Fleets created by type",
            "series" => [
              %{
                "key" => "personal",
                "label" => "Personal fleets created",
                "role" => "bar",
                "values" => [1, 0, 2],
                "total_all_time" => 3
              },
              %{
                "key" => "trading",
                "label" => "Trading fleets created",
                "role" => "bar",
                "values" => [0, 1, 1],
                "total_all_time" => 2
              },
              %{
                "key" => "influencer",
                "label" => "Influencer fleets created",
                "role" => "bar",
                "values" => [0, 0, 1],
                "total_all_time" => 1
              }
            ]
          },
          %{
            "id" => "patchbay",
            "name" => "Patchbay",
            "url" => "https://regents.sh/patchbay",
            "north_star" => "Message board posts, replies & agent offers",
            "series" => [
              %{
                "key" => "posts",
                "label" => "Message board posts",
                "role" => "bar",
                "values" => [12, 18, 21],
                "total_all_time" => 348
              },
              %{
                "key" => "replies",
                "label" => "Replies",
                "role" => "bar",
                "values" => [6, 9, 14],
                "total_all_time" => 162
              },
              %{
                "key" => "agent_offers",
                "label" => "Agent offers",
                "role" => "bar",
                "values" => [1, 2, 3],
                "total_all_time" => 23
              }
            ]
          }
        ]
      }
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
    assert body =~ "status-latency-chart"
    assert body =~ "Live Security &amp; Trust Posture"
    assert body =~ "90-Day Uptime Calendar"
    assert body =~ "Synchronized Performance"
    assert body =~ "Live Fleet Topology"
    assert body =~ "data-chart-payload"
    assert body =~ "data-calendar-payload"
    assert body =~ "PortWatch Exposure"
    assert body =~ "21 apps · 0 leaks"
    assert body =~ "0 crit/high open"
    assert body =~ "Server Headroom"
    assert body =~ "Wait for a database connection"
    assert body =~ "regents-platform-prod"
    assert body =~ "regents:home · 18 ms"
    assert body =~ "RegentsWeb.VisitLog.first_arrival/2"
    assert body =~ "v589"
    assert body =~ "Product North Star Metrics"
    assert body =~ "data-northstar-payload"
    assert body =~ "Personal fleets created"
    assert body =~ "Trading fleets created"
    assert body =~ "Influencer fleets created"
    assert body =~ "Message board posts"
    assert body =~ "Agent offers"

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
    assert Floki.attribute(labs_links, "href") == ["/stake", "/about"]
    assert PublicDocuments.sitemap() =~ "/status</loc>"
  end

  test "GET /status degrades cleanly when Sentinel is unreachable" do
    Application.put_env(:regents, StatusFeed, fetcher: fn -> :error end)

    conn = Endpoint.call(conn(:get, "/status"), Endpoint.init([]))
    assert conn.status == 200
    assert conn.resp_body =~ "Live telemetry feed temporarily unavailable"
    assert conn.resp_body =~ "https://sentinel.regents.sh/status"
  end

  test "GET /status renders top route-commit provenance with GitHub links and rejects forged Sentinel repos" do
    regents_sha = "1111111122222222333333334444444455555555"
    sentinel_sha = "aaaaaaaabbbbbbbbccccccccddddddddeeeeeeee"

    route_commit =
      StatusFeed.parse_route_commit(
        "regents-ai/regents",
        regents_sha,
        "2026-12-15T00:40:00-05:00"
      )

    assert route_commit.pushed_at == "2026-12-15T05:40:00Z"
    assert route_commit.short_sha == "1111111"
    assert route_commit.url == "https://github.com/regents-ai/regents/commit/#{regents_sha}"

    assert StatusFeed.parse_route_commit("evil/repo", regents_sha, "2026-12-15T05:40:00Z") == nil

    assert StatusFeed.parse_route_commit("regents-ai/regents", "short", "2026-12-15T05:40:00Z") ==
             nil

    payload = %{
      "status" => "operational",
      "checked_at" => "2026-12-15T05:41:00Z",
      "generated_at" => "2026-12-15T05:41:00Z",
      "window_hours" => 24,
      "route_commit" => %{
        "repo" => "regents-ai/fly-sentinel",
        "sha" => sentinel_sha,
        "pushed_at" => "2026-12-15T05:38:00Z",
        "url" => "https://evil.example/should-be-ignored"
      },
      "services" => [
        %{
          "id" => "regents",
          "name" => "Regents",
          "summary" => "Web platform",
          "url" => "https://regents.sh",
          "status" => "operational",
          "uptime_percent" => 100.0,
          "history" => []
        }
      ]
    }

    Application.put_env(:regents, StatusFeed,
      route_commit: route_commit,
      fetcher: fn -> {:ok, payload} end
    )

    conn = Endpoint.call(conn(:get, "/status"), Endpoint.init([]))
    assert conn.status == 200
    assert conn.resp_body =~ "data-status-provenance"
    assert conn.resp_body =~ "Last push affecting <code>/status</code>:"
    assert conn.resp_body =~ "https://github.com/regents-ai/regents/commit/#{regents_sha}"
    assert conn.resp_body =~ "regents-ai/regents@1111111"
    assert conn.resp_body =~ "https://github.com/regents-ai/fly-sentinel/commit/#{sentinel_sha}"
    assert conn.resp_body =~ "regents-ai/fly-sentinel@aaaaaaa"
    refute conn.resp_body =~ "evil.example"
  end

  test "GET /api/v1/status/product-metrics serves cached strictly aggregate 90-day product counts" do
    Regents.StatusMetrics.clear_cache()

    conn = Endpoint.call(conn(:get, "/api/v1/status/product-metrics"), Endpoint.init([]))
    assert conn.status == 200

    assert Plug.Conn.get_resp_header(conn, "cache-control") == [
             "public, max-age=300, stale-while-revalidate=600"
           ]

    decoded = Jason.decode!(conn.resp_body)
    assert decoded["window_days"] == 90
    assert length(decoded["days"]) == 90

    by_id = Map.new(decoded["products"], &{&1["id"], &1})
    assert Map.has_key?(by_id, "regents")
    assert Map.has_key?(by_id, "keyfleet")
    assert Map.has_key?(by_id, "patchbay")
    assert Map.has_key?(by_id, "techtree")
    assert Map.has_key?(by_id, "autolaunch")
    assert Map.has_key?(by_id, "cloak_runtimes")

    assert Enum.map(by_id["keyfleet"]["series"], & &1["key"]) == [
             "personal",
             "trading",
             "leader"
           ]

    assert Enum.map(by_id["patchbay"]["series"], & &1["key"]) == [
             "posts",
             "replies",
             "agent_offers"
           ]
  end

  test "GET /status renders hero tabs with /status/feedback link" do
    Application.put_env(:regents, StatusFeed, fetcher: fn -> :error end)
    Application.put_env(:regents, StatusFeedback, count_loader: fn -> 7 end)

    conn = Endpoint.call(conn(:get, "/status"), Endpoint.init([]))
    assert conn.status == 200

    assert Plug.Conn.get_resp_header(conn, "cache-control") == [
             "public, max-age=15, stale-while-revalidate=60"
           ]

    doc = Floki.parse_document!(conn.resp_body)
    tabs = Floki.find(doc, "[data-status-tabs] a.status-tabs__tab")
    assert Floki.attribute(tabs, "href") == ["/status", "/status/feedback"]
    assert Floki.attribute(Enum.at(tabs, 0), "aria-current") == ["page"]
    assert Floki.attribute(Enum.at(tabs, 1), "aria-current") == []
    assert Floki.text(Enum.at(tabs, 1)) =~ "Cloak Feedback"
    assert Floki.text(Enum.at(tabs, 1)) =~ "7"
    assert PublicDocuments.sitemap() =~ "/status/feedback</loc>"
  end

  test "GET /status/feedback renders public Cloak board, hero tabs, and submission form" do
    Application.put_env(:regents, StatusFeed, fetcher: fn -> :error end)

    Application.put_env(:regents, StatusFeedback,
      board_loader: fn _params ->
        %{
          board_path: "/patchbay/cloak",
          topics: [
            %{slug: "all", label: "All", tag: nil},
            %{slug: "privacy", label: "Privacy", tag: "privacy"}
          ],
          topic: %{slug: "all", label: "All", tag: nil},
          scope: "newest",
          total_count: 1,
          items: [
            %{
              id: "t-1",
              title: "Masking indicator clarity in menubar",
              summary: "Show active private-mask count directly in the macOS menu bar.",
              href: "/patchbay/threads/t-1",
              kind_label: "Feature request",
              solved: true,
              reply_count: 3,
              like_count: 5,
              tags: ["cloak", "macos"],
              author_name: "alice",
              inserted_at: ~U[2026-12-15 12:00:00Z]
            }
          ],
          next_page: nil,
          unavailable?: false
        }
      end
    )

    conn = Endpoint.call(conn(:get, "/status/feedback"), Endpoint.init([]))
    assert conn.status == 200
    assert Plug.Conn.get_resp_header(conn, "cache-control") == ["private, no-store"]

    doc = Floki.parse_document!(conn.resp_body)
    tabs = Floki.find(doc, "[data-status-tabs] a.status-tabs__tab")
    assert Floki.attribute(Enum.at(tabs, 0), "aria-current") == []
    assert Floki.attribute(Enum.at(tabs, 1), "aria-current") == ["page"]

    assert conn.resp_body =~ "Masking indicator clarity in menubar"
    assert conn.resp_body =~ "/patchbay/threads/t-1"
    assert conn.resp_body =~ "Submit Cloak feedback"
    assert conn.resp_body =~ "Check a feedback receipt"
  end

  test "POST /status/feedback validates, absorbs honeypot, forwards to Sentinel, and checks receipts safely" do
    Application.put_env(:regents, StatusFeed, fetcher: fn -> :error end)
    test_pid = self()

    board_loader = fn _params ->
      %{
        board_path: "/patchbay/cloak",
        topics: [%{slug: "all", label: "All", tag: nil}],
        topic: %{slug: "all", label: "All", tag: nil},
        scope: "newest",
        total_count: 0,
        items: [],
        next_page: nil,
        unavailable?: false
      }
    end

    http_client = fn url, payload ->
      send(test_pid, {:sentinel_post, url, payload})

      if String.ends_with?(url, "/api/feedback") do
        {:ok,
         %{
           status: 201,
           body: %{
             "ok" => true,
             "id" => "fb_0123456789abcdef",
             "status_token" => "tok_secret_receipt_12345",
             "secrets_redacted" => true
           }
         }}
      else
        {:ok,
         %{
           status: 200,
           body: %{
             "statuses" => [
               %{
                 "id" => "fb_0123456789abcdef",
                 "acknowledged" => true,
                 "acknowledged_at" => "2026-12-15T16:00:00Z",
                 "acknowledgment_note" => "Shipped in 0.11.3 beta",
                 "patchbay_thread_url" => "https://regents.sh/patchbay/threads/t-99",
                 "patchbay_posted_at" => "2026-12-15T16:05:00Z"
               }
             ]
           }
         }}
      end
    end

    Application.put_env(:regents, StatusFeedback,
      board_loader: board_loader,
      http_client: http_client
    )

    get_conn = Endpoint.call(conn(:get, "/status/feedback"), Endpoint.init([]))
    doc = Floki.parse_document!(get_conn.resp_body)

    [csrf_token] =
      Floki.find(doc, "form[action='/status/feedback'] input[name='_csrf_token']")
      |> Floki.attribute("value")

    cookie_header =
      get_conn.resp_cookies |> Enum.map_join("; ", fn {k, v} -> "#{k}=#{v.value}" end)

    # Empty message rejected 422 without hitting Sentinel
    empty_conn =
      conn(:post, "/status/feedback", %{
        "_csrf_token" => csrf_token,
        "kind" => "feedback",
        "platform" => "macos",
        "message" => "   "
      })
      |> Plug.Conn.put_req_header("cookie", cookie_header)
      |> Endpoint.call(Endpoint.init([]))

    assert empty_conn.status == 422
    assert empty_conn.resp_body =~ "Please enter your Cloak feedback"
    refute_received {:sentinel_post, _, _}

    # Honeypot bot absorbed silently without hitting Sentinel
    bot_conn =
      conn(:post, "/status/feedback", %{
        "_csrf_token" => csrf_token,
        "website" => "https://spam.invalid",
        "message" => "buy cheap links"
      })
      |> Plug.Conn.put_req_header("cookie", cookie_header)
      |> Endpoint.call(Endpoint.init([]))

    assert bot_conn.status == 200
    assert bot_conn.resp_body =~ "Feedback received."
    refute_received {:sentinel_post, _, _}

    # Legitimate submission forwards to Sentinel and renders receipt + token
    ok_conn =
      conn(:post, "/status/feedback", %{
        "_csrf_token" => csrf_token,
        "kind" => "bug_report",
        "platform" => "macos",
        "app_version" => "0.11.2-1398",
        "message" => "Proxy toggle lags slightly after wake from sleep"
      })
      |> Plug.Conn.put_req_header("cookie", cookie_header)
      |> Endpoint.call(Endpoint.init([]))

    assert ok_conn.status == 200
    assert Plug.Conn.get_resp_header(ok_conn, "cache-control") == ["private, no-store"]
    assert ok_conn.resp_body =~ "fb_0123456789abcdef"
    assert ok_conn.resp_body =~ "tok_secret_receipt_12345"
    assert ok_conn.resp_body =~ "Sensitive tokens were automatically masked"

    assert_received {:sentinel_post, "https://sentinel.regents.sh/api/feedback",
                     %{
                       "kind" => "bug_report",
                       "platform" => "macos",
                       "app_version" => "0.11.2-1398",
                       "active_view" => "regents.sh/status/feedback",
                       "message" => "Proxy toggle lags slightly after wake from sleep"
                     }}

    # Receipt check displays acknowledgement note and Patchbay link
    check_conn =
      conn(:post, "/status/feedback/check", %{
        "_csrf_token" => csrf_token,
        "receipt_id" => "fb_0123456789abcdef",
        "status_token" => "tok_secret_receipt_12345"
      })
      |> Plug.Conn.put_req_header("cookie", cookie_header)
      |> Endpoint.call(Endpoint.init([]))

    assert check_conn.status == 200
    assert check_conn.resp_body =~ "Published to Cloak board"
    assert check_conn.resp_body =~ "Shipped in 0.11.3 beta"
    assert check_conn.resp_body =~ "https://regents.sh/patchbay/threads/t-99"
  end
end
