defmodule RegentsWeb.AgentContractController do
  @moduledoc """
  Serves the unified public Regents agent contract at `GET /api/v1/agent-contract`.
  """

  use RegentsWeb, :controller

  alias RegentsWeb.{AgentContract, PublicResponse}

  def show(conn, params) when map_size(params) == 0 do
    body = AgentContract.document() |> Jason.encode!()

    conn
    |> put_resp_header("access-control-allow-origin", "*")
    |> PublicResponse.send_cached("application/json", body, nil)
  end

  def show(conn, _params) do
    conn
    |> put_status(400)
    |> json(%{
      error: %{
        code: "invalid_query",
        message: "This read takes no query parameters.",
        hint: "Send GET /api/v1/agent-contract without a query string.",
        recovery: AgentContract.recovery_for("invalid_query")
      }
    })
  end
end
