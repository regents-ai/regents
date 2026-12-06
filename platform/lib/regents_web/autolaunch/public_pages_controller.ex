defmodule RegentsWeb.Autolaunch.PublicPagesController do
  @moduledoc false
  use RegentsWeb, :controller
  alias RegentsWeb.Autolaunch.PublicDocuments
  alias RegentsWeb.Live.Session

  def show(conn, _params) do
    path = conn.request_path

    case PublicDocuments.document(path) do
      %{markdown: markdown} ->
        page = PublicDocuments.page(path)

        render(
          conn,
          :show,
          [
            document: PublicDocuments.html(markdown),
            current_path: path,
            account_control: conn |> get_session() |> Session.account_control()
          ] ++ page
        )

      nil ->
        raise RegentsWeb.NotFoundError
    end
  end
end
