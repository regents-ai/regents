defmodule RegentsWeb.ValimRouterTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Phoenix.ConnTest

  @endpoint RegentsWeb.Endpoint

  alias RegentsWeb.Keyfleet.RouteCatalog
  alias RegentsWeb.NotFoundError

  setup do
    {:ok, conn: build_conn()}
  end

  describe "parameterized docs Markdown twins" do
    test "serves single-segment and nested docs .md with CORS and canonical headers", %{
      conn: conn
    } do
      for {path, canonical} <- [
            {"/docs/mcp.md", "/docs/mcp"},
            {"/docs/patchbay/tools.md", "/docs/patchbay/tools"}
          ] do
        conn = get(conn, path)
        assert conn.status == 200
        assert get_resp_header(conn, "content-type") |> hd() =~ "text/markdown"
        assert get_resp_header(conn, "access-control-allow-origin") == ["*"]
        assert get_resp_header(conn, "x-robots-tag") == ["noindex"]
        assert get_resp_header(conn, "link") |> hd() =~ ~s(#{canonical}>; rel="canonical")
      end
    end

    test "returns 404 for unknown docs .md path", %{conn: conn} do
      assert_raise NotFoundError, fn ->
        get(conn, "/docs/does-not-exist-xyz.md")
      end
    end
  end

  describe "parameterized Keyfleet routes" do
    test "resolves catalog fleet paths and rejects unknown fleets via RouteCatalog.fetch_path!/2" do
      {spec, params} = RouteCatalog.fetch_path!("/keyfleet/classic/1/workspace")
      assert spec.route_id == :workspace
      assert spec.fleet_id == "fleet_tech_classic"
      assert params == %{}

      {key_spec, key_params} = RouteCatalog.fetch_path!("/keyfleet/classic/1/keys/42")
      assert key_spec.route_id == :keys
      assert key_spec.fleet_id == "fleet_tech_classic"
      assert key_params == %{"token_id" => "42"}

      {club_spec, _} = RouteCatalog.fetch_path!("/keyfleet/app/fleets/regents_club")
      assert club_spec.route_id == :fleet
      assert club_spec.fleet_id == "regents_club"

      assert_raise NotFoundError, fn ->
        RouteCatalog.fetch_path!("/keyfleet/bogus/99")
      end
    end

    test "redirects /keys and /messages for valid fleets and 404s for unknown fleets", %{
      conn: conn
    } do
      resp1 = get(conn, "/keyfleet/classic/1/keys")
      assert redirected_to(resp1) == "/keyfleet/classic/1?view=members"

      resp2 = get(conn, "/keyfleet/classic/1/messages")
      assert redirected_to(resp2) == "/keyfleet/classic/1"

      resp3 = get(conn, "/keyfleet/app/fleets/regents_club/keys")
      assert redirected_to(resp3) == "/keyfleet/app/fleets/regents_club?view=members"

      assert_raise NotFoundError, fn ->
        get(conn, "/keyfleet/bogus/99/keys")
      end
    end

    test "does not shadow static Keyfleet routes", %{conn: conn} do
      llms = get(conn, "/keyfleet/llms.txt")
      assert llms.status == 200

      docs_redirect = get(conn, "/keyfleet/docs")
      assert docs_redirect.status in [301, 302]
    end
  end

  describe "parameterized Patchbay troubleshooting and incident routes" do
    test "serves troubleshooting .md for valid harness and 404s for unknown harness", %{
      conn: conn
    } do
      resp = get(conn, "/patchbay/claude-code/troubleshooting.md")
      assert resp.status == 200
      assert get_resp_header(resp, "content-type") |> hd() =~ "text/markdown"

      assert_raise NotFoundError, fn ->
        get(conn, "/patchbay/no-such-harness/troubleshooting")
      end

      assert_raise NotFoundError, fn ->
        get(conn, "/patchbay/no-such-harness/troubleshooting.md")
      end
    end

    test "returns 404 for unknown incident HTML and Markdown", %{conn: conn} do
      assert_raise NotFoundError, fn ->
        get(conn, "/patchbay/incidents/no-such-incident")
      end

      assert_raise NotFoundError, fn ->
        get(conn, "/patchbay/incidents/no-such-incident.md")
      end
    end
  end
end
