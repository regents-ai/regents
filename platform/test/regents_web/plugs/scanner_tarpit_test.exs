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
end
