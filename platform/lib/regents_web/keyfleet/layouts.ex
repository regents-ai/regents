defmodule RegentsWeb.Keyfleet.Layouts do
  @moduledoc """
  The layout of every Keyfleet page, inside the site's one root document, and
  Keyfleet's footer.

  `app/1` holds the page and the notes dock. Each page's title and
  description come from `RegentsWeb.Keyfleet.PublicDocuments.page/1`.
  """

  use RegentsWeb, :html

  @doc "Keeps the selected page in step with live navigation."
  def on_mount(:page, _params, _session, socket) do
    {:cont,
     Phoenix.LiveView.attach_hook(socket, :page, :handle_params, fn _params, uri, socket ->
       {:cont, assign(socket, :current_path, URI.parse(uri).path)}
     end)}
  end

  attr(:flash, :map, required: true)
  attr(:inner_content, :any, required: true)

  # The dock is the polite live region and is always on the page, so a note
  # that arrives in it is read out; one that arrived with its own region would
  # often go unread. An error note is also an alert, read out at once.
  def app(assigns) do
    ~H"""
    {@inner_content}
    <div
      id="flash-region"
      class="toast-dock"
      aria-live="polite"
      phx-hook="KeyfleetMotionList"
      data-variant={RegentsWeb.Motion.standard("toast")}
      data-layout-id="flash-region"
      data-children="[data-toast]"
    >
      <.toast :if={message = Phoenix.Flash.get(@flash, :info)} kind="info">
        {message}
      </.toast>
      <.toast :if={message = Phoenix.Flash.get(@flash, :error)} kind="error">
        {message}
      </.toast>
    </div>
    """
  end

  attr(:kind, :string, required: true, values: ~w(info error))
  slot(:inner_block, required: true)

  # One note in the corner, read out when it arrives: politely, through the
  # dock, or at once for an error. Either stays until it is dismissed or the
  # page moves on.
  defp toast(assigns) do
    ~H"""
    <div
      id={"flash-#{@kind}"}
      class="toast"
      role={@kind == "error" && "alert"}
      data-toast
      data-layout-id={"flash-#{@kind}"}
    >
      <Regent.Primitives.notice tone={@kind} class="toast__notice">
        {render_slot(@inner_block)}
      </Regent.Primitives.notice>
      <button
        type="button"
        class="toast__dismiss"
        aria-label="Dismiss"
        phx-click={JS.push("lv:clear-flash", value: %{key: @kind}) |> JS.hide(to: "#flash-#{@kind}")}
      >
        <Regent.Icons.icon name="x" />
      </button>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :current_path, :string, required: true
  attr :sidebar_section, :string, default: nil
  attr :account_control, Regents.Account.AccessContext.AccountControl, default: nil
  slot :inner_block, required: true

  @doc "The frame, account bar and footer for Keyfleet pages that scroll with the document."
  def page_frame(assigns) do
    ~H"""
    <Regent.Structure.frame id={@id} class="rl-root">
      <RegentsWeb.Components.Shell.site_bar
        product="keyfleet"
        account_control={@account_control}
        current_path={@current_path}
        sidebar_section={@sidebar_section}
      />
      {render_slot(@inner_block)}
      <Regent.Structure.row rail={false}><.product_links /></Regent.Structure.row>
    </Regent.Structure.frame>
    """
  end

  @doc "The site footer and this product's destinations."
  def product_links(assigns) do
    ~H"""
    <RegentsWeb.Components.SiteFooter.footer product="keyfleet">
      <a href={~p"/keyfleet/personal"}>Personal Fleets</a>
      <a href={~p"/keyfleet/influencer"}>Influencer Fleets</a>
      <a href={~p"/keyfleet/trading"}>Trading #1</a>
      <a href={~p"/keyfleet/automations"}>Automations</a>
      <a href="/docs/keyfleet">Docs</a>
    </RegentsWeb.Components.SiteFooter.footer>
    """
  end
end
