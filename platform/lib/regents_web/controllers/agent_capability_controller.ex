defmodule RegentsWeb.AgentCapabilityController do
  @moduledoc "HTTP transport for the same Ash actions exposed on hosted MCP."
  use RegentsWeb, :controller

  alias RegentsWeb.{AgentContract, ClientAddress}
  alias RegentsWeb.AgentTools.{Account, Public}

  def action(conn, _options) do
    action = action_name(conn)
    resource = if action in [:stake_summary, :docs_search, :docs_read], do: Public, else: Account
    context = %{patchbay_limit_key: ClientAddress.tag(conn)}
    actor = conn.assigns[:actor]

    fields = Ash.Resource.Info.action(resource, action).arguments

    result =
      with {:ok, params} <- inputs(conn, action),
           true <- RegentsWeb.McpInputCheck.valid_fields?(params, fields) do
        resource
        |> Ash.ActionInput.for_action(action, params, actor: actor, context: context)
        |> Ash.run_action()
      else
        _ -> {:error, :invalid_fields}
      end

    answer(put_resp_header(conn, "cache-control", "no-store"), result)
  end

  defp inputs(%{method: method} = conn, action)
       when method in ["GET", "HEAD"] and action in [:docs_search, :docs_read],
       do: {:ok, fetch_query_params(conn).query_params}

  defp inputs(%{method: method} = conn, action)
       when method in ["GET", "HEAD"] and action in [:stake_summary, :redeem_summary] do
    {:ok,
     Map.merge(
       conn.path_params,
       if(is_struct(conn.body_params, Plug.Conn.Unfetched), do: %{}, else: conn.body_params)
     )}
  end

  defp inputs(%{query_string: "", params: params}, _action), do: {:ok, params}
  defp inputs(_conn, _action), do: :error

  defp answer(conn, {:ok, result}), do: json(conn, result)

  defp answer(conn, {:error, %Ash.Error.Forbidden{}}),
    do:
      refusal(
        conn,
        403,
        "agent_not_paired",
        "A current pairing is required.",
        "Pair your agent in /account/agents and try again."
      )

  defp answer(conn, {:error, %Ash.Error.Invalid{errors: errors}}) do
    case Enum.find(errors, &is_struct(&1, Public.Refused)) do
      %{status: status, body: body} when is_integer(status) ->
        conn |> put_status(status) |> json(body)

      %{body: %{error: %{code: code}} = body} ->
        conn |> put_status(status(code)) |> json(body)

      _ ->
        refusal(
          conn,
          422,
          "invalid_input",
          "The request is invalid.",
          "Check the fields in /openapi.json."
        )
    end
  end

  defp answer(conn, {:error, :invalid_fields}),
    do:
      refusal(
        conn,
        422,
        "invalid_input",
        "The request contains invalid fields.",
        "Use the names and types listed in /openapi.json."
      )

  defp answer(conn, {:error, _}),
    do:
      refusal(
        conn,
        503,
        "unavailable",
        "The requested reading is unavailable.",
        "Try again in a moment."
      )

  defp status("wallet_required"), do: 409
  defp status("profile_not_created"), do: 404
  defp status("page_not_found"), do: 404
  defp status("rate_limited"), do: 429
  defp status("read_only"), do: 403
  defp status(_code), do: 422

  defp refusal(conn, status, code, message, hint) do
    conn
    |> put_status(status)
    |> json(%{
      error: %{
        code: code,
        message: message,
        hint: hint,
        recovery: AgentContract.recovery_for(code)
      }
    })
  end
end
