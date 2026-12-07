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

  test "GET /status renders live read-only status from Sentinel feed and links Company nav" do
    now_hour = ~U[2026-12-07 17:00:00Z]

    history =
      for offset <- 23..0//-1 do
        %{
          "hour" => DateTime.add(now_hour, -offset * 3_600, :second) |> DateTime.to_iso8601(),
          "status" => "operational"
        }
      end

    calls = :counters.new(1, [:atomics])

    payload = %{
      "status" => "operational",
      "label" => "All systems operational",
      "checked_at" => "2026-12-07T17:12:00Z",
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
        },
        %{
          "id" => "shared_database",
          "name" => "fly-mpg-internal",
          "summary" => "must be stripped",
          "url" => "https://fly-mpg.fly.dev",
          "status" => "outage",
          "uptime_percent" => 0.0,
          "history" => []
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

    # Second request is served directly from :regents_public_read_cache.
    conn2 = Endpoint.call(conn(:get, "/status"), Endpoint.init([]))
    assert conn2.status == 200
    assert :counters.get(calls, 1) == 1

    assert body =~ ~s(data-brand="platform")
    assert body =~ "System Status"
    assert body =~ "All systems operational"
    assert body =~ "100.0% uptime"
    assert body =~ "https://sentinel.regents.sh/status"
    assert body =~ "https://sentinel.regents.sh/status.json"
    assert body =~ ~s(href="/status")

    assert Plug.Conn.get_resp_header(conn, "cache-control") == [
             "public, max-age=15, stale-while-revalidate=60"
           ]

    # Strict allowlist and sanitization: internal services and .fly.dev URLs never appear.
    refute body =~ "shared_database"
    refute body =~ "fly-mpg-internal"
    refute body =~ ".fly.dev"

    # Company header dropdown and mobile sheet both include System Status.
    doc = Floki.parse_document!(body)
    company_links = Floki.find(doc, "#menu-reading .menu__column--tint a.menu__link")
    assert "/status" in Floki.attribute(company_links, "href")

    sheet_links = Floki.find(doc, "#sheet a.sheet__link")
    assert "/status" in Floki.attribute(sheet_links, "href")

    assert PublicDocuments.sitemap() =~ "/status</loc>"
  end

  test "GET /status degrades cleanly to independent mirror notice when Sentinel is unreachable" do
    Application.put_env(:regents, StatusFeed, fetcher: fn -> :error end)

    conn = Endpoint.call(conn(:get, "/status"), Endpoint.init([]))
    assert conn.status == 200
    assert conn.resp_body =~ "Live status feed temporarily unavailable"
    assert conn.resp_body =~ "https://sentinel.regents.sh/status"
  end
end
