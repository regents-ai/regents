defmodule RegentsWeb.Techtree.PilotTraceController do
  @moduledoc "Downloads the run trace that Sean released to this order’s owner."
  use RegentsWeb, :controller

  alias Regents.Account.Actors.Human
  alias Regents.Techtree.Factory
  alias RegentsWeb.Techtree.{ExactResponse, Outage}

  def show(%{assigns: %{current_human_account: nil}} = conn, %{"id" => id}),
    do: redirect(conn, to: ~p"/techtree/account/orders/#{id}")

  def show(conn, %{"id" => id}),
    do: download(conn, id, Human.for_account(conn.assigns.current_human_account), :browser)

  def paired(conn, %{"id" => id}), do: download(conn, id, conn.assigns.actor, :api)

  defp download(conn, id, actor, mode) do
    conn =
      conn
      |> put_resp_header("cache-control", "private, no-store")
      |> maybe_put_api_headers(mode)

    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, {:ok, bytes}} when is_binary(bytes) <-
           Outage.read(fn -> Factory.get_released_trace(uuid, actor: actor) end) do
      conn
      |> put_resp_header("x-content-type-options", "nosniff")
      |> send_download({:binary, bytes},
        filename: "run-trace-#{uuid}.json",
        content_type: "application/json"
      )
    else
      :database_down -> send_unavailable(conn, mode)
      _ -> send_not_found(conn, mode)
    end
  end

  defp maybe_put_api_headers(conn, :api), do: ExactResponse.put_api_headers(conn)
  defp maybe_put_api_headers(conn, :browser), do: conn

  defp send_unavailable(conn, :api) do
    ExactResponse.send_error(
      conn,
      503,
      :unavailable,
      "Your order trace is temporarily unavailable.",
      "Retry in a few moments or check GET /api/v1/techtree/account/orders/:id."
    )
  end

  defp send_unavailable(conn, :browser),
    do: send_resp(conn, 503, "Your order is unavailable. Please try again.")

  defp send_not_found(conn, :api) do
    ExactResponse.send_error(
      conn,
      404,
      :trace_not_found,
      "No released run trace is available for this order.",
      "Inspect the order with techtree_orders_show first; trace_url is populated only after delivery when a run trace was released."
    )
  end

  defp send_not_found(conn, :browser), do: send_resp(conn, 404, "Trace unavailable.")
end
