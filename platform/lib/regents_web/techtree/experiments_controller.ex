defmodule RegentsWeb.Techtree.ExperimentsController do
  @moduledoc """
  Public HTTP JSON API for Techtree's verified Uplift Factory experiments
  catalog (`/api/v1/techtree/experiments`), supporting lane, track, verdict,
  and query filtering across all 6 uplift lanes (`models`, `environments`,
  `evals`, `skills`, `forecasting`, `model_climb`) with structured
  condition/diff/result/rerun comparison payloads and zero internal COGS/CU.
  """

  use RegentsWeb, :controller

  alias Regents.Techtree.Experiments

  def index(conn, params) do
    conn
    |> put_resp_header("access-control-allow-origin", "*")
    |> json(Experiments.api_payload(params, RegentsWeb.Endpoint.url()))
  end
end
