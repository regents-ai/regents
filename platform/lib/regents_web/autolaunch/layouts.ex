defmodule RegentsWeb.Autolaunch.Layouts do
  @moduledoc false
  use RegentsWeb, :html
  alias Regents.Account.AccessContext.AccountControl
  alias Regents.Account.Accounts
  alias RegentsWeb.Autolaunch.Components.LearnNavigation
  alias RegentsWeb.Components.Shell

  attr :current_path, :string, required: true
  attr :account_control, AccountControl, required: true
  attr :inner_content, :any, required: true

  def app(assigns) do
    ~H"""
    <a class="shell-skip" href="#shell-content">Skip to content</a>
    <Shell.site_bar
      product="autolaunch"
      account_control={@account_control}
      current_path={@current_path}
    />
    <Regent.Structure.frame class="shell">
      <Regent.Structure.row class="shell-body" rail={false}>
        <div class="shell-main">
          <main id="shell-content" class="shell-content" tabindex="-1">
            <LearnNavigation.navigation current_path={@current_path} />
            {@inner_content}
          </main>
          <.product_links id="shell-footer" />
        </div>
      </Regent.Structure.row>
    </Regent.Structure.frame>
    """
  end

  def on_mount(:account, _params, session, socket) do
    {:cont,
     socket
     |> assign(:client_key, session["client_tag"] || "anonymous")
     |> Phoenix.LiveView.attach_hook(:linked_identities, :handle_info, fn
       {:watch_linked_identities, module, id}, socket ->
         {:halt, watch_linked_identities(socket, module, id)}

       {:linked_identities_changed, _account_id, _provider}, socket ->
         case linked_identity_watchers(socket) do
           [] ->
             {:cont, socket}

           watchers ->
             for {module, id} <- watchers do
               Phoenix.LiveView.send_update(module, id: id, refresh_x: true)
             end

             {:halt, socket}
         end

       _other, socket ->
         {:cont, socket}
     end)}
  end

  defp watch_linked_identities(socket, module, id) do
    watchers = MapSet.put(socket.private[:linked_identity_watchers] || MapSet.new(), {module, id})

    socket =
      if socket.private[:linked_identities_subscribed?] do
        socket
      else
        case {Phoenix.LiveView.connected?(socket), socket.assigns[:access_context]} do
          {true, %{principal: {:human, %{id: account_id}}}} when is_integer(account_id) ->
            Accounts.subscribe_linked_identities(account_id)
            Phoenix.LiveView.put_private(socket, :linked_identities_subscribed?, true)

          _other ->
            socket
        end
      end

    Phoenix.LiveView.put_private(socket, :linked_identity_watchers, watchers)
  end

  defp linked_identity_watchers(socket) do
    case socket.private[:linked_identity_watchers] do
      %MapSet{} = watchers -> MapSet.to_list(watchers)
      _none -> []
    end
  end

  attr :rest, :global

  def product_links(assigns) do
    ~H"""
    <RegentsWeb.Components.SiteFooter.footer product="autolaunch" {@rest}>
      <a href={~p"/autolaunch/changelog"}>Changelog</a>
    </RegentsWeb.Components.SiteFooter.footer>
    """
  end
end

defmodule RegentsWeb.Autolaunch.Components.LearnNavigation do
  @moduledoc false
  use RegentsWeb, :html

  @pages [
    {"How it works", "/autolaunch/how-it-works"},
    {"REGENT", "/autolaunch/regent"},
    {"Fees", "/autolaunch/convert"},
    {"Docs", "/autolaunch/docs"},
    {"About", "/autolaunch/about"},
    {"Blog", "/autolaunch/blog"},
    {"Changelog", "/autolaunch/changelog"},
    {"Privacy", "/autolaunch/privacy"},
    {"Terms", "/autolaunch/terms"}
  ]

  def paths, do: Enum.map(@pages, &elem(&1, 1))

  attr :current_path, :string, required: true

  def navigation(assigns) do
    assigns = assign(assigns, :pages, @pages)

    ~H"""
    <header :if={learn?(@current_path)} class="learn-navigation">
      <p class="learn-navigation__title">Learn</p>
      <nav aria-label="Learn pages">
        <.link
          :for={{label, path} <- @pages}
          href={path}
          aria-current={if current?(@current_path, path), do: "page"}
        >
          {label}
        </.link>
      </nav>
    </header>
    """
  end

  defp learn?(path), do: Enum.any?(@pages, fn {_, page} -> current?(path, page) end)
  defp current?(path, page), do: path == page or String.starts_with?(path, page <> "/")
end
