defmodule RegentsWeb.AndroidPlayStorePrepTest do
  use ExUnit.Case, async: false
  import Plug.Test

  alias RegentsWeb.Endpoint

  @endpoint_opts Endpoint.init([])
  @upload_sha256 "C0:80:D0:46:0C:B8:8D:3F:F6:5B:81:19:55:75:72:93:16:03:AE:ED:52:23:85:04:9C:F2:31:CC:C1:8C:08:5A"
  @play_sha256 "AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99"

  setup do
    previous = Application.get_env(:regents, :android_assetlinks_sha256)

    on_exit(fn ->
      if is_nil(previous) do
        Application.delete_env(:regents, :android_assetlinks_sha256)
      else
        Application.put_env(:regents, :android_assetlinks_sha256, previous)
      end
    end)

    :ok
  end

  test "GET /.well-known/assetlinks.json serves valid Android App Links and Credential Manager JSON with upload cert" do
    Application.delete_env(:regents, :android_assetlinks_sha256)

    conn =
      conn(:get, "/.well-known/assetlinks.json")
      |> Endpoint.call(@endpoint_opts)

    assert conn.status == 200
    assert Plug.Conn.get_resp_header(conn, "content-type") |> List.first() =~ "application/json"

    assert [
             %{
               "relation" => relations,
               "target" => %{
                 "namespace" => "android_app",
                 "package_name" => "com.regentslabs.mobile",
                 "sha256_cert_fingerprints" => fingerprints
               }
             }
           ] = Jason.decode!(conn.resp_body)

    assert "delegate_permission/common.handle_all_urls" in relations
    assert "delegate_permission/common.get_login_creds" in relations
    assert fingerprints == [@upload_sha256]
  end

  test "GET /.well-known/assetlinks.json merges Play App Signing SHA-256, deduplicates, and ignores malformed entries" do
    Application.put_env(:regents, :android_assetlinks_sha256, [
      String.downcase(@play_sha256),
      @upload_sha256,
      "not-a-valid-fingerprint"
    ])

    conn =
      conn(:get, "/.well-known/assetlinks.json")
      |> Endpoint.call(@endpoint_opts)

    assert conn.status == 200
    assert [%{"target" => %{"sha256_cert_fingerprints" => fingerprints}}] = Jason.decode!(conn.resp_body)
    assert fingerprints == [@play_sha256, @upload_sha256]
  end

  test "GET /privacy/delete-account renders Google Play compliant account deletion page and markdown twin" do
    html_conn =
      conn(:get, "/privacy/delete-account")
      |> Endpoint.call(@endpoint_opts)

    assert html_conn.status == 200
    assert html_conn.resp_body =~ "Account and Data Deletion"
    assert html_conn.resp_body =~ "Regents Mobile"
    assert html_conn.resp_body =~ "com.regentslabs.mobile"
    assert html_conn.resp_body =~ "privacy@regents.sh"

    md_conn =
      conn(:get, "/privacy/delete-account")
      |> Plug.Conn.put_req_header("accept", "text/markdown")
      |> Endpoint.call(@endpoint_opts)

    assert md_conn.status == 200
    assert Plug.Conn.get_resp_header(md_conn, "content-type") |> List.first() =~ "text/markdown"
    assert md_conn.resp_body =~ "Account Deletion Request"
  end

  test "GET /account/delete permanently redirects to /privacy/delete-account and /privacy links to it" do
    redirect_conn =
      conn(:get, "/account/delete")
      |> Endpoint.call(@endpoint_opts)

    assert redirect_conn.status == 301
    assert Plug.Conn.get_resp_header(redirect_conn, "location") == ["/privacy/delete-account"]

    privacy_conn =
      conn(:get, "/privacy")
      |> Endpoint.call(@endpoint_opts)

    assert privacy_conn.status == 200
    assert privacy_conn.resp_body =~ "/privacy/delete-account"
  end
end
