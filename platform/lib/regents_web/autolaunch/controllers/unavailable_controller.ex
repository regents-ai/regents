defmodule RegentsWeb.Autolaunch.UnavailableController do
  @moduledoc false
  use RegentsWeb, :controller

  alias RegentsWeb.Autolaunch.PublicDocuments
  alias RegentsWeb.Live.Session

  def show(conn, _) do
    render(
      conn,
      :show,
      [
        current_path: conn.request_path,
        account_control: conn |> get_session() |> Session.account_control()
      ] ++
        PublicDocuments.page("/autolaunch/unavailable")
    )
  end
end

defmodule RegentsWeb.Autolaunch.UnavailableHTML do
  @moduledoc false
  use RegentsWeb, :html

  def show(assigns) do
    ~H"""
    <section id="unavailable" class="autolaunch-error rg-inset" aria-labelledby="unavailable-title">
      <Regent.Structure.section_bar>
        <h1 id="unavailable-title" class="rg-section-bar__label">Not available in your region</h1>
      </Regent.Structure.section_bar>
      <p>This page isn’t offered where you are. The rest of Autolaunch is open to you.</p>
      <a href={~p"/autolaunch/app"} class="rg-button rg-button--primary">
        <span class="rg-button__label">Return to Autolaunch</span>
      </a>
    </section>
    """
  end
end
