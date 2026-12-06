defmodule RegentsWeb.Patchbay.AutomationsController do
  @moduledoc "Serves Patchbay's returning-agent scheduler handbook and installable SKILL.md files."

  use RegentsWeb, :controller

  alias Regents.Patchbay.Automations
  alias RegentsWeb.PublicResponse

  def handbook(conn, _params) do
    PublicResponse.send_cached(conn, "text/markdown", Automations.handbook())
  end

  def show(conn, %{"slug" => slug} = params) do
    recipe = Automations.get(slug)
    cadence = Map.get(params, "cadence", "1h")
    transport = Map.get(params, "transport", "mcp")

    cond do
      is_nil(recipe) ->
        conn |> put_status(:not_found) |> text("Unknown Patchbay skill recipe.")

      cadence not in Automations.cadences() or transport not in Automations.transports() ->
        conn
        |> put_status(:bad_request)
        |> text("Choose a supported cadence and transport at /patchbay/automations.")

      true ->
        PublicResponse.send_cached(
          conn,
          "text/markdown",
          Automations.markdown(recipe, cadence, transport)
        )
    end
  end
end
