defmodule RegentsWeb.AdminPilotFilesController do
  @moduledoc "Downloads original materials and staged customer packages for the pilot founder."
  use RegentsWeb, :controller

  alias Regents.Techtree.Factory

  def materials(conn, %{"id" => id}), do: download(conn, id, :materials)
  def package(conn, %{"id" => id}), do: download(conn, id, :package)

  def signed_charge(conn, %{"id" => id}), do: download(conn, id, :signed_charge)
  def refund_request(conn, %{"id" => id}), do: download(conn, id, :refund_request)
  def trace(conn, %{"id" => id}), do: download(conn, id, :trace)

  defp download(conn, id, kind) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, bytes} when is_binary(bytes) <- archive(kind, id, conn.assigns.admin) do
      {name, type} = file(kind, id)

      conn
      |> put_resp_header("cache-control", "private, no-store")
      |> put_resp_header("x-content-type-options", "nosniff")
      |> send_download({:binary, bytes}, filename: name, content_type: type)
    else
      _ -> send_resp(conn, 404, "Archive unavailable")
    end
  end

  defp file(:trace, _id), do: {"skills-pilot-trace.json", "application/json"}

  defp file(kind, id) when kind in [:signed_charge, :refund_request],
    do: {"pilot-#{id}-#{kind}.json", "application/json"}

  defp file(kind, id), do: {"pilot-#{id}-#{kind}.tar.gz", "application/gzip"}

  defp archive(:signed_charge, id, admin) do
    with {:ok, %{authorization: %{}} = charge} <-
           Factory.pilot_charge_authorization(id, actor: admin),
         do: {:ok, Jason.encode!(charge)}
  end

  defp archive(:refund_request, id, admin) do
    with {:ok, %{refunded_at: nil} = order} <- Factory.get_admin_pilot(id, actor: admin),
         %{typed_data: %{} = _typed} = refund <- Factory.pilot_refund(order),
         do: {:ok, Jason.encode!(%{order_id: id, refund: refund})}
  end

  defp archive(:materials, id, admin), do: Factory.pilot_review_materials(id, actor: admin)
  defp archive(:trace, id, admin), do: Factory.pilot_review_trace(id, actor: admin)
  defp archive(:package, id, admin), do: Factory.pilot_review_package(id, actor: admin)
end
