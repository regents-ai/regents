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
    all = Experiments.list()
    filtered = Experiments.search(all, params)
    origin = RegentsWeb.Endpoint.url()

    q =
      case Map.get(params, "q") do
        val when is_binary(val) ->
          case String.trim(val) do
            "" -> nil
            trimmed -> trimmed
          end

        _other ->
          nil
      end

    conn
    |> put_resp_header("access-control-allow-origin", "*")
    |> json(%{
      schema_version: "techtree.experiments.v1",
      filters: %{
        track: Experiments.normalize_track(Map.get(params, "track")),
        lane: Experiments.normalize_lane(Map.get(params, "lane")),
        verdict: Experiments.normalize_verdict(Map.get(params, "verdict")),
        q: q
      },
      summary: Experiments.summarize(filtered),
      lane_options:
        Enum.map(Experiments.lane_options(), fn {slug, label} ->
          %{slug: slug, label: label}
        end),
      experiments: Enum.map(filtered, &Experiments.to_api_map(&1, origin))
    })
  end
end
