defmodule RegentsWeb.AppleAppSiteAssociationTest do
  use ExUnit.Case, async: true
  import Plug.Test

  alias RegentsWeb.Endpoint

  @endpoint_opts Endpoint.init([])

  test "GET /.well-known/apple-app-site-association returns valid iOS Universal Links and Passkeys JSON" do
    conn =
      conn(:get, "/.well-known/apple-app-site-association")
      |> Endpoint.call(@endpoint_opts)

    assert conn.status == 200
    assert Plug.Conn.get_resp_header(conn, "content-type") |> List.first() =~ "application/json"

    body = Jason.decode!(conn.resp_body)
    assert [%{"appIDs" => app_ids, "components" => components}] = body["applinks"]["details"]
    assert "367G3Z7G3J.com.regentslabs.mobile" in app_ids
    paths = Enum.map(components, & &1["/"])
    assert "/techtree/writing/orders*" in paths
    assert "/mobile/*" in paths
    assert "/onramp-return" in paths
    assert "/offramp-return" in paths

    assert %{"apps" => webcred_apps} = body["webcredentials"]
    assert "367G3Z7G3J.com.regentslabs.mobile" in webcred_apps
  end
end
