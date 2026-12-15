defmodule RegentsWeb.Plugs.ScannerTarpitTest do
  use ExUnit.Case, async: false
  import Plug.Test
  import Plug.Conn

  alias RegentsWeb.Plugs.ScannerTarpit

  setup_all do
    unless Process.whereis(ScannerTarpit.Store) do
      start_supervised!(ScannerTarpit)
    end

    :ok
  end

  setup do
    ScannerTarpit.reset!()
    :ok
  end

  test "refuses malformed UTF-8 API requests with 401 and bans repeat scanners with 429" do
    opts = ScannerTarpit.init(enabled: true)

    for _ <- 1..5 do
      conn =
        conn(:post, "/api/agent/v1/patchbay/assists", "{}")
        |> Map.put(:remote_ip, {198, 51, 100, 42})
        |> put_req_header("x-siwa-receipt", <<192, 167>>)
        |> ScannerTarpit.call(opts)

      assert conn.halted
      assert conn.status == 401
    end

    banned =
      conn(:post, "/api/agent/v1/patchbay/assists", "{}")
      |> Map.put(:remote_ip, {198, 51, 100, 42})
      |> put_req_header("x-siwa-receipt", <<192, 167>>)
      |> ScannerTarpit.call(opts)

    assert banned.halted
    assert banned.status == 429
    assert get_resp_header(banned, "retry-after") != []

    # Ordinary request from banned scanner is shed before routing
    shed =
      conn(:get, "/docs")
      |> Map.put(:remote_ip, {198, 51, 100, 42})
      |> ScannerTarpit.call(opts)

    assert shed.halted
    assert shed.status == 429

    # Different IP is unaffected
    ok =
      conn(:get, "/docs")
      |> Map.put(:remote_ip, {198, 51, 100, 43})
      |> ScannerTarpit.call(opts)

    refute ok.halted
  end

  test "separate heavy and 401/404 buckets prevent monitor overlap bans while shedding bursts" do
    opts = ScannerTarpit.init(enabled: true)
    ip = {198, 51, 100, 77}

    # 30 ordinary 401/404 responses + 2 malformed UTF-8 probes must NOT trigger a ban
    for _ <- 1..30 do
      c =
        conn(:get, "/missing")
        |> Map.put(:remote_ip, ip)
        |> ScannerTarpit.call(opts)
        |> send_resp(404, "not found")

      assert c.status == 404
    end

    for _ <- 1..2 do
      c =
        conn(:post, "/api/agent/v1/patchbay/assists", "{}")
        |> Map.put(:remote_ip, ip)
        |> put_req_header("x-siwa-receipt", <<192, 167>>)
        |> ScannerTarpit.call(opts)

      assert c.halted
      assert c.status == 401
    end

    still_ok =
      conn(:get, "/sitemap.xml")
      |> Map.put(:remote_ip, ip)
      |> ScannerTarpit.call(opts)

    refute still_ok.halted

    # Reaching 90 ordinary 404 responses in 60s triggers the 429 tarpit ban
    for _ <- 31..90 do
      conn(:get, "/missing")
      |> Map.put(:remote_ip, ip)
      |> ScannerTarpit.call(opts)
      |> send_resp(404, "not found")
    end

    banned =
      conn(:get, "/sitemap.xml")
      |> Map.put(:remote_ip, ip)
      |> ScannerTarpit.call(opts)

    assert banned.halted
    assert banned.status == 429
  end

  test "refuses recon probes (/.env, /.git/config) and exempts /healthz and /status" do
    opts = ScannerTarpit.init(enabled: true)

    probe =
      conn(:get, "/.env")
      |> Map.put(:remote_ip, {198, 51, 100, 99})
      |> ScannerTarpit.call(opts)

    assert probe.halted
    assert probe.status == 404

    for path <- ["/healthz", "/status"] do
      c =
        conn(:get, path)
        |> Map.put(:remote_ip, {198, 51, 100, 99})
        |> ScannerTarpit.call(opts)

      refute c.halted
    end
  end

  test "catches percent-encoded invalid UTF-8 and SQLi DAST probes and sheds repeat offenders with 429" do
    opts = ScannerTarpit.init(enabled: true)
    ip = {198, 51, 100, 123}

    c1 =
      conn(:get, "/patchbay/known-fixes%c0%a7%c0%a2")
      |> Map.put(:remote_ip, ip)
      |> ScannerTarpit.call(opts)

    assert c1.halted
    assert c1.status == 404

    for _ <- 2..5 do
      c =
        conn(:get, "/techtree/train/foo%20OR%20PG_SLEEP_15/report.json")
        |> Map.put(:remote_ip, ip)
        |> ScannerTarpit.call(opts)

      assert c.halted
      assert c.status == 404
    end

    banned =
      conn(:get, "/docs?q=1%20waitfor%20delay%20'0:0:5'")
      |> Map.put(:remote_ip, ip)
      |> ScannerTarpit.call(opts)

    assert banned.halted
    assert banned.status == 429
  end
end
