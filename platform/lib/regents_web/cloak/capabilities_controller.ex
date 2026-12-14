defmodule RegentsWeb.Cloak.CapabilitiesController do
  @moduledoc """
  Serves the machine-readable, release-specific Regents Cloak Capability Manifest
  at `GET /cloak/capabilities.json` for coding agents and external reviewers.
  """
  use RegentsWeb, :controller

  alias Regents.Cloak.Manifest
  alias RegentsWeb.PublicDocuments

  def show(conn, _params) do
    canonical = PublicDocuments.url("/cloak/capabilities.json")

    conn
    |> put_resp_content_type("application/json", "utf-8")
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("link", ~s(<#{canonical}>; rel="canonical"))
    |> send_resp(200, Manifest.raw_json())
  end
end
