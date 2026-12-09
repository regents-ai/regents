defmodule RegentsWeb.Plugs.CanonicalHostLegacyDomainsTest do
  use ExUnit.Case, async: true

  import Plug.Test
  import Plug.Conn

  alias RegentsWeb.Endpoint
  alias RegentsWeb.Plugs.CanonicalHost

  defp call_legacy(method, host, path) do
    conn(method, path)
    |> Map.put(:host, host)
    |> CanonicalHost.call(CanonicalHost.init([]))
  end

  describe "techtree.sh legacy redirector parity" do
    test "redirects root, discovery, scoped, api, and project paths with 301/308 and strict headers" do
      origin = Endpoint.url()

      cases = [
        {:get, "techtree.sh", "/", 301, origin <> "/techtree"},
        {:get, "www.techtree.sh", "/?tab=skills", 301, origin <> "/techtree?tab=skills"},
        {:get, "techtree.sh", "/capabilities.json", 301,
         origin <> "/api/v1/techtree/capabilities"},
        {:get, "techtree.sh", "/openapi.json", 301, origin <> "/openapi.json"},
        {:get, "techtree.sh", "/mcp/", 301, origin <> "/mcp"},
        {:post, "techtree.sh", "/mcp", 308, origin <> "/mcp"},
        {:get, "techtree.sh", "/techtree/runs/", 301, origin <> "/techtree/runs"},
        {:get, "techtree.sh", "/account/projects/123/", 301,
         origin <> "/techtree/account/projects/123"},
        {:get, "techtree.sh", "/api/v1/account/projects/123/", 301,
         origin <> "/api/v1/techtree/account/projects/123"},
        {:get, "techtree.sh", "/oauth/authorize?client_id=x", 301,
         origin <> "/oauth/authorize?client_id=x"},
        {:get, "techtree.sh", "/points/daily", 301, origin <> "/account/points"},
        {:get, "techtree.sh", "/api/v1/publications/", 301,
         origin <> "/api/v1/techtree/publications"},
        {:post, "techtree.sh", "/api/v1/jobs", 308, origin <> "/api/v1/techtree/jobs"},
        {:get, "techtree.sh", "/runs/", 301, origin <> "/techtree/runs"}
      ]

      for {method, host, path, status, location} <- cases do
        conn = call_legacy(method, host, path)
        assert conn.halted

        assert conn.status == status,
               "#{method} #{host}#{path}: expected #{status}, got #{conn.status}"

        assert get_resp_header(conn, "location") == [location]
        assert get_resp_header(conn, "strict-transport-security") == ["max-age=31536000"]
        assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
        assert get_resp_header(conn, "x-frame-options") == ["DENY"]
      end
    end

    test "returns 410 Gone with Link successor header on /api/model-climb/v1/* and 200 on /healthz" do
      gone = call_legacy(:post, "techtree.sh", "/api/model-climb/v1/reports")
      assert gone.halted
      assert gone.status == 410

      assert get_resp_header(gone, "link") == [
               "<https://regents.sh/api/v1/techtree/model-climb/reports>; rel=successor-version"
             ]

      assert gone.resp_body =~ "https://regents.sh/api/v1/techtree/model-climb/reports"

      hz = call_legacy(:get, "techtree.sh", "/healthz")
      assert hz.halted
      assert hz.status == 200
      assert hz.resp_body == "ok"
    end
  end

  describe "patchbay.help / open.patchbay.help legacy redirector parity" do
    test "preserves AEO doc routes, MCP/OAuth rewrites, API scoping, and 308 on POST" do
      origin = Endpoint.url()

      cases = [
        {:get, "patchbay.help", "/", 301, origin <> "/patchbay"},
        {:get, "open.patchbay.help", "/", 301, origin <> "/patchbay"},
        {:get, "patchbay.help", "/chatgpt/mcp/", 301, origin <> "/mcp"},
        {:post, "patchbay.help", "/chatgpt/mcp", 308, origin <> "/mcp"},
        {:get, "patchbay.help", "/.well-known/oauth-protected-resource/chatgpt/mcp", 301,
         origin <> "/.well-known/oauth-protected-resource/mcp"},
        {:get, "patchbay.help", "/capabilities.json", 301,
         origin <> "/api/v1/patchbay/capabilities"},
        {:get, "patchbay.help", "/skill.md", 301, origin <> "/patchbay/skill.md"},
        {:get, "patchbay.help", "/docs", 301, origin <> "/docs/patchbay"},
        {:get, "patchbay.help", "/api/v1/forum/search?q=x", 301,
         origin <> "/api/v1/patchbay/forum/search?q=x"},
        {:post, "patchbay.help", "/api/agent/v1/assists", 308,
         origin <> "/api/agent/v1/patchbay/assists"},
        {:get, "open.patchbay.help", "/known-fixes/", 301, origin <> "/patchbay/known-fixes"}
      ]

      for {method, host, path, status, location} <- cases do
        conn = call_legacy(method, host, path)
        assert conn.halted
        assert conn.status == status
        assert get_resp_header(conn, "location") == [location]
      end
    end
  end

  describe "autolaunch.sh legacy redirector parity" do
    test "preserves AEO routes, /auth/x, /points, /capabilities.json, and API scoping" do
      origin = Endpoint.url()

      cases = [
        {:get, "autolaunch.sh", "/", 301, origin <> "/autolaunch"},
        {:get, "www.autolaunch.sh", "/docs", 301, origin <> "/docs/autolaunch"},
        {:get, "autolaunch.sh", "/upcoming", 301, origin <> "/autolaunch/stocks"},
        {:get, "autolaunch.sh", "/capabilities.json", 301,
         origin <> "/api/v1/autolaunch/capabilities"},
        {:get, "autolaunch.sh", "/auth/x/callback", 301, origin <> "/account/connections"},
        {:get, "autolaunch.sh", "/points", 301, origin <> "/account/points"},
        {:get, "autolaunch.sh", "/api/v1/auctions/", 301,
         origin <> "/api/v1/autolaunch/auctions"},
        {:post, "autolaunch.sh", "/api/agent/v1/bids", 308,
         origin <> "/api/agent/v1/autolaunch/bids"},
        {:get, "autolaunch.sh", "/account/settings/", 301, origin <> "/account/settings"}
      ]

      for {method, host, path, status, location} <- cases do
        conn = call_legacy(method, host, path)
        assert conn.halted
        assert conn.status == status
        assert get_resp_header(conn, "location") == [location]
      end
    end
  end
end
