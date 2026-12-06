defmodule RegentsWeb.Autolaunch.PublicPagesController do
  @moduledoc false
  use RegentsWeb, :controller
  alias RegentsWeb.Autolaunch.PublicDocuments
  alias RegentsWeb.Live.Session

  def show(conn, _params) do
    path = conn.request_path

    case PublicDocuments.document(path) do
      %{markdown: markdown} ->
        render_page(conn, :show, path, document: PublicDocuments.html(markdown))

      nil ->
        raise RegentsWeb.NotFoundError
    end
  end

  def unavailable(conn, _params), do: render_page(conn, :unavailable, "/autolaunch/unavailable")

  defp render_page(conn, template, path, extra \\ []) do
    render(
      conn,
      template,
      extra ++
        [
          current_path: conn.request_path,
          account_control: conn |> get_session() |> Session.account_control()
        ] ++ PublicDocuments.page(path)
    )
  end
end
