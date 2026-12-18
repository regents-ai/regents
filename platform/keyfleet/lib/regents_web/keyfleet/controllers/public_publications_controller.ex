defmodule RegentsWeb.Keyfleet.PublicPublicationsController do
  @moduledoc """
  Public, read-only publication index for an open Keyfleet fleet (`GET
  /api/v1/keyfleet/fleets/:fleet_id/publications`), backed by the exact same
  visibility rules as `?place=public`. Accepts optional `project` and `after`.
  """
  use RegentsWeb, :controller

  alias RegentsWeb.Keyfleet.AgentReply
  alias RegentsWeb.Keyfleet.AgentTools.Public.Answer

  def index(conn, _params) do
    conn = conn |> fetch_query_params() |> put_resp_header("cache-control", "no-store")
    params = Map.put(conn.query_params, "fleet_id", conn.path_params["fleet_id"])
    AgentReply.answer(conn, Answer.answer(:fleet_publications, params, nil, nil))
  end
end
