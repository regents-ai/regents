defmodule RegentsWeb.Keyfleet.SkillsController do
  @moduledoc "Serves Keyfleet's public skill catalog, handbook and installable Markdown."
  use RegentsWeb, :controller

  alias Regents.Keyfleet.SkillPacks
  alias RegentsWeb.PublicResponse

  def index(conn, _params), do: json(conn, SkillPacks.catalog())

  def handbook(conn, _params),
    do: PublicResponse.send_cached(conn, "text/markdown", SkillPacks.handbook())

  def show(conn, %{"slug" => slug} = params) do
    pack = SkillPacks.get(slug)
    cadence = Map.get(params, "cadence", "1h")
    transport = Map.get(params, "transport", "mcp")

    cond do
      is_nil(pack) ->
        conn |> put_status(:not_found) |> text("Unknown skill pack.")

      cadence not in SkillPacks.cadences() or transport not in SkillPacks.transports() ->
        conn
        |> put_status(:bad_request)
        |> text("Choose a supported cadence and transport at /keyfleet/automations.")

      true ->
        PublicResponse.send_cached(
          conn,
          "text/markdown",
          SkillPacks.markdown(pack, cadence, transport)
        )
    end
  end
end
